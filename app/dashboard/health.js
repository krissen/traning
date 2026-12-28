// Hälsa: today's form, readiness, resting heart rate, HRV, sleep and VO2max.
import {
  chartCard, dataTable, draw, drawInTurn, element, swedish,
} from './chart.js';
import {
  at, deviceLines, records, smooth, spanDays,
} from './charts-common.js';
import { inRange, panels } from './training.js';

// The table shows the latest 14 days of readiness when no range is set.
const OPEN_ROWS = 14;
const STAGES = [['awake', 'Vaken'], ['core', 'Kärnsömn'], ['rem', 'REM'], ['deep', 'Djupsömn']];
const STATUS = { Grön: 'green', Gul: 'yellow', Röd: 'red' };

const loessSpan = (days, long) => {
  if (days <= 30) return 0.75;
  return days <= 90 ? 0.3 : long;
};
const dots = (name, data, colour, days, more = {}) => ({
  name, type: 'scatter', data, symbolSize: days <= 30 ? 6 : 3,
  itemStyle: { color: colour, opacity: days <= 30 ? 0.6 : 0.3 }, ...more,
});

// Runs of nights without a judgement, shaded and named where there is room.
function unjudged(rows, colour) {
  const runs = [];
  let open = null;
  for (const row of rows) {
    if (row.z != null) open = null;
    else if (open) open[1] = row.date;
    else runs.push(open = [row.date, row.date]);
  }
  const whole = rows.length ? at(rows.at(-1).date) - at(rows[0].date) : 0;
  return {
    silent: true,
    itemStyle: { color: colour, opacity: 0.12 },
    data: runs.map(([from, to]) => [{
      xAxis: at(from) - 43200000,
      name: 'bedöms inte',
      label: {
        show: at(to) - at(from) >= whole * 0.08, position: 'insideBottom', fontSize: 10, color: colour,
      },
    }, { xAxis: at(to) + 43200000 }]),
  };
}

// SDNN and RMSSD are two measures: each has its own colour, zone and line, and
// nothing joins them.
function hrvSeries(rows, zone, palette, days, more = {}) {
  const colours = { SDNN: palette.accent, RMSSD: palette.status.blue };
  const series = [];
  for (const [measure, colour] of Object.entries(colours)) {
    const mine = rows.filter((r) => r.measure === measure);
    if (!mine.length) continue;
    const line = (name, values, style) => ({
      name, type: 'line', showSymbol: false, data: mine.map((r, i) => [r.date, values[i]]), ...style,
    });
    const band = { lineStyle: { opacity: 0 }, stack: `${measure}-zon`, stackStrategy: 'all', silent: true };
    series.push(
      dots(`${measure} per natt`, mine.map((r) => [r.date, r.ms]), colour, days, more),
      line(`${measure} zongolv`, mine.map((r) => r.low), { ...band, ...more, tooltip: { show: false } }),
      line(`${measure} normalzon`, mine.map((r) => (r.low == null ? null : r.high - r.low)), {
        ...band, ...more, areaStyle: { color: colour, opacity: 0.18 }, itemStyle: { color: colour }, tooltip: { show: false },
      }),
      line(`${measure} 7d-snitt`, mine.map((r) => r.week), {
        lineStyle: { color: colour, width: 2 }, itemStyle: { color: colour }, ...more,
      }),
    );
    const low = mine.filter((r) => r.z != null && r.z < -zone);
    series.push({
      name: `${measure} under normalzon`, type: 'scatter', symbol: 'triangle', symbolSize: 7,
      data: low.map((r) => [r.date, r.week]), itemStyle: { color: palette.traffic_bg.red }, ...more,
    });
  }
  if (series.length) {
    series[0] = { ...series[0], markArea: unjudged(rows, palette.text_dark) };
  }
  return series;
}

// What the note under an HRV chart has to explain about these rows.
function hrvNotes(id, rows) {
  const parts = [];
  if (new Set(rows.map((r) => r.measure)).size > 1) {
    parts.push('SDNN och RMSSD är två olika mått och jämförs inte med varandra.');
  }
  if (rows.some((r) => r.z == null)) {
    parts.push('Gråmarkerade nätter bedöms inte: underlaget räcker inte till en egen normalzon för måttet.');
  }
  document.querySelector(`#${id} ~ .hrv-note`).textContent = parts.join(' ');
}

const judgement = (z, zone) => {
  if (z == null) return 'bedöms inte';
  if (z < -zone) return 'under normalzonen';
  return z > zone ? 'över normalzonen' : 'inom normalzonen';
};
const axisTooltip = (decimals) => ({
  trigger: 'axis', valueFormatter: (v) => (v == null ? '—' : swedish(v, decimals)),
});

function drawForm(form) {
  const body = document.getElementById('health-form');
  if (!form) {
    body.replaceChildren(element('p', { className: 'note', textContent: 'Ingen dagsform ännu.' }));
    return;
  }
  document.querySelector('#health-form-card h2').textContent = `Dagsform ${form.date}`;
  body.replaceChildren(
    element('p', { className: `form-title ${STATUS[form.status] ?? ''}`, textContent: form.title }),
    ...form.lines.map((textContent) => element('p', { textContent })),
    element('p', {
      className: 'note',
      textContent: 'Träningsbalans (TSB) jämför den senaste veckan med de senaste sex veckorna. '
        + 'Belastningskvoten (ACWR) jämför med fyra veckor och kan säga något annat.',
    }),
  );
}

function drawReadiness(data, range, palette) {
  const days = spanDays(range);
  const rows = records(data.readiness, (d) => inRange(d, range));
  const colour = palette.traffic_bg;
  const points = (field) => rows.map((r) => [r.date, r[field]]);
  const scored = rows.filter((r) => r.score != null);
  const band = (low, high, status) => [{ yAxis: low, itemStyle: { color: colour[status], opacity: 0.12 } }, { yAxis: high }];
  const line = (name, panel, field, color, more = {}) => ({
    name, type: 'line', panel, data: points(field), lineStyle: { color, width: 1.5 }, itemStyle: { color }, ...more,
  });
  const hrv = records(data.hrv, (d) => inRange(d, range));
  const series = [
    line('Beredskap', 0, 'score', '#888', {
      data: scored.map((r) => ({ value: [r.date, r.score], itemStyle: { color: colour[STATUS[r.status]] } })),
      showSymbol: true,
      symbolSize: days <= 30 ? 8 : 4,
      markArea: { silent: true, data: [band(0, 40, 'red'), band(40, 70, 'yellow'), band(70, 100, 'green')] },
    }),
    ...hrvSeries(hrv, data.hrv.zone, palette, days, { panel: 1 }),
    {
      name: 'Sömn',
      type: 'bar',
      panel: 2,
      data: rows.filter((r) => r.sleep != null).map((r) => ({
        value: [r.date, r.sleep], itemStyle: { color: r.sleep_flag ? colour.red : palette.status.blue },
      })),
      markLine: {
        silent: true, symbol: 'none', label: { show: false }, lineStyle: { color: colour.green }, data: [{ yAxis: 7 }],
      },
    },
    { name: 'TRIMP', type: 'bar', panel: 3, data: points('trimp'), itemStyle: { color: '#bbb' } },
    line('ATL', 3, 'atl', colour.red),
    line('CTL', 3, 'ctl', palette.zones.Z1),
  ];
  const option = panels(['Beredskap (poäng)', 'HRV (ms)', 'Sömn (timmar)', 'Träningsbelastning (TRIMP)'], series, {
    tooltip: axisTooltip(1),
    axisPointer: { link: [{ xAxisIndex: 'all' }] },
    legend: { bottom: 30, data: ['SDNN 7d-snitt', 'RMSSD 7d-snitt', 'ATL', 'CTL'] },
  });
  option.yAxis[0] = { ...option.yAxis[0], min: 0, max: 100 };
  option.yAxis[1] = { ...option.yAxis[1], scale: true };
  draw('health-readiness', rows, option);
  hrvNotes('health-readiness', hrv);

  const table = [...rows].reverse();
  document.getElementById('health-readiness-data').fill(
    (range.from || range.to ? table : table.slice(0, OPEN_ROWS)).map((r) => [
      r.date, r.score, r.status, r.hrv, r.hrv_7d,
      r.hrv != null && r.hrv_z == null ? 'bedöms inte' : r.hrv_z,
      r.rhr, r.rhr_dev, r.sleep, r.trimp, r.tsb, r.temp_dev, r.quality,
    ]),
  );
}

function drawRhr(data, range, palette) {
  const days = spanDays(range);
  const rows = records(data.rhr, (d) => inRange(d, range));
  const red = palette.status.red;
  const years = new Map();
  for (const r of rows) {
    const year = r.date.slice(0, 4);
    years.set(year, [...(years.get(year) ?? []), r]);
  }
  const mean = (values) => values.reduce((a, b) => a + b, 0) / values.length;
  draw('health-rhr', rows, {
    yAxis: { type: 'value', scale: true, name: 'bpm', nameGap: 6 },
    grid: { left: 40, right: 16, top: 28, bottom: 56 },
    tooltip: axisTooltip(0),
    series: [
      dots('Vilopuls', rows.map((r) => [r.date, r.value]), '#888', days, {
        markLine: deviceLines(data.devices, range, rows.map((r) => r.date), palette.secondary),
      }),
      ...smooth(rows.map((r) => [r.date, r.value]), loessSpan(days, 0.1), red),
      ...(days > 90 ? [{
        name: 'Årsmedel',
        type: 'scatter',
        symbol: 'diamond',
        symbolSize: 9,
        itemStyle: { color: red },
        data: [...years.values()].map((list) => [mean(list.map((r) => at(r.date))), mean(list.map((r) => r.value))]),
        label: { show: true, position: 'top', fontSize: 10, color: red, formatter: (p) => swedish(p.value[1], 0) },
      }] : []),
    ],
  });
  document.getElementById('health-rhr-data').fill([...rows].reverse().map((r) => [r.date, r.value, r.source]));
}

function drawHrv(data, range, palette) {
  const days = spanDays(range);
  const rows = records(data.hrv, (d) => inRange(d, range));
  const series = hrvSeries(rows, data.hrv.zone, palette, days);
  if (series.length) {
    const lines = deviceLines(data.devices, range, rows.map((r) => r.date), palette.secondary);
    const change = rows.find((r) => r.measure === 'RMSSD');
    const data_ = [...(lines?.data ?? [])];
    if (change && rows[0].measure === 'SDNN') {
      data_.push({
        xAxis: at(change.date),
        lineStyle: { color: palette.text_dark, type: 'solid' },
        label: { position: 'insideEndTop', fontSize: 10, formatter: () => 'SDNN → RMSSD' },
      });
    }
    series[series.length - 1].markLine = { silent: true, symbol: 'none', data: data_ };
  }
  hrvNotes('health-hrv', rows);
  draw('health-hrv', rows, {
    yAxis: { type: 'value', scale: true, name: 'ms', nameGap: 6 },
    grid: { left: 40, right: 16, top: 28, bottom: 80 },
    legend: { bottom: 30, data: ['SDNN 7d-snitt', 'RMSSD 7d-snitt'] },
    tooltip: axisTooltip(0),
    series,
  });
  document.getElementById('health-hrv-data').fill([...rows].reverse().map((r) => [
    r.date, r.ms, r.measure, r.week,
    r.low == null ? '—' : `${swedish(r.low, 0)}–${swedish(r.high, 0)}`,
    judgement(r.z, data.hrv.zone),
  ]));
}

// lubridate::floor_date(date, "week") is the Sunday before.
function period(date, days) {
  if (days < 60) return date;
  if (days >= 365) return `${date.slice(0, 7)}-01`;
  const day = new Date(`${date}T00:00:00Z`);
  day.setUTCDate(day.getUTCDate() - day.getUTCDay());
  return day.toISOString().slice(0, 10);
}

function drawSleep(data, range, palette) {
  const days = spanDays(range);
  const rows = records(data.sleep, (d) => inRange(d, range));
  const colours = palette.sleep_stages;
  // Bars stack by position, not by date: every stage gets every period,
  // with null where it has no value.
  const periods = [...new Set(rows.map((r) => period(r.date, days)))];
  const stages = STAGES.map(([field, name]) => {
    const sums = new Map();
    for (const r of rows) {
      if (!(r[field] > 0)) continue;
      const key = period(r.date, days);
      const [sum, n] = sums.get(key) ?? [0, 0];
      sums.set(key, [sum + r[field], n + 1]);
    }
    return {
      name,
      type: 'bar',
      stack: 'faser',
      data: periods.map((key) => [key, sums.has(key) ? sums.get(key)[0] / sums.get(key)[1] : null]),
      itemStyle: { color: colours[field], opacity: 0.75 },
    };
  });
  const dates = rows.map((r) => r.date);
  draw('health-sleep', rows, {
    yAxis: { type: 'value', name: 'timmar', nameGap: 6 },
    grid: { left: 40, right: 16, top: 28, bottom: 100 },
    legend: { bottom: 30 },
    tooltip: axisTooltip(2),
    series: [
      ...stages,
      ...smooth(rows.map((r) => [r.date, r.totalSleep]), loessSpan(days, 0.15), '#444', {
        name: 'Total sömn',
        markLine: {
          silent: true,
          symbol: 'none',
          data: [
            {
              yAxis: 7,
              lineStyle: { color: palette.traffic_bg.green, type: 'dashed' },
              label: { position: 'insideStartTop', formatter: () => '7h mål' },
            },
            ...(deviceLines(data.devices, range, dates, palette.secondary, true)?.data ?? []),
          ],
        },
      }),
    ],
  });
  document.getElementById('health-sleep-data').fill([...rows].reverse().map(
    (r) => [r.date, r.totalSleep, r.deep, r.rem, r.core, r.awake],
  ));
}

function drawVo2(data, range, palette) {
  const days = spanDays(range);
  const watch = records(data.vo2, (d) => inRange(d, range));
  const garmin = records(data.garmin_vo2, (d) => inRange(d, range));
  // Orange and sky blue: told apart by colour-blind eyes.
  const [orange, blue] = ['#E69F00', '#56B4E9'];
  const all = [...watch, ...garmin];
  const pairs = (rows) => rows.map((r) => [r.date, r.value]);
  draw('health-vo2', all, {
    yAxis: { type: 'value', scale: true, name: 'ml/(kg·min)', nameGap: 6 },
    grid: { left: 40, right: 16, top: 28, bottom: 80 },
    legend: { bottom: 30, data: ['Apple Watch', 'Garmin'] },
    tooltip: axisTooltip(1),
    series: [
      dots('Apple Watch', pairs(watch), orange, days, {
        markLine: deviceLines(data.devices, range, all.map((r) => r.date), palette.secondary, true),
      }),
      ...smooth(pairs(watch), loessSpan(days, 0.15), orange, { name: 'Apple Watch' }),
      dots('Garmin', pairs(garmin), blue, days, { symbol: 'triangle' }),
      ...smooth(pairs(garmin), loessSpan(days, 0.15), blue, { name: 'Garmin' }),
    ],
  });
  document.getElementById('health-vo2-data').fill(
    [...all].sort((a, b) => b.date.localeCompare(a.date))
      .map((r) => [r.date, r.value, watch.includes(r) ? 'Apple Watch' : 'Garmin']),
  );
}

function layout(view) {
  const note = (textContent) => element('p', { className: 'note', textContent });
  const hrvNote = () => element('p', { className: 'note hrv-note' });
  const card = (name, title, columns, ...notes) => chartCard(`health-${name}`, title, [
    ...notes, dataTable(`health-${name}-data`, columns),
  ]);
  const pair = (...cards) => element('div', { className: 'charts' }, cards);
  view.replaceChildren(
    element('section', { className: 'card', id: 'health-form-card' }, [
      element('h2', { textContent: 'Dagsform' }),
      element('div', { id: 'health-form', className: 'form' }),
    ]),
    card('readiness', 'Beredskap', [
      ['Datum'], ['Beredskap', 0], ['Status'], ['HRV', 0], ['HRV 7d', 0], ['HRV z', 1], ['Vilopuls', 0],
      ['VP avvik', 1], ['Sömn', 1], ['TRIMP', 0], ['TSB', 1], ['Temp avvik', 2], ['Kvalitet'],
    ], hrvNote(), note('Röda sömnstaplar: nätter då sömnen drog ner dagsformen.')),
    pair(
      card('rhr', 'Vilopuls', [['Datum'], ['Vilopuls', 0], ['Källa']]),
      card('hrv', 'HRV', [['Datum'], ['Värde', 1], ['Mått'], ['7d-snitt', 0], ['Normalzon'], ['Bedömning']], hrvNote()),
    ),
    pair(
      card('sleep', 'Sömn', [['Datum'], ['Totalt', 2], ['Djup', 2], ['REM', 2], ['Kärnsömn', 2], ['Vaken', 2]],
        note('Total sömn och sömnfaser kan komma från olika källor och behöver därför inte gå jämnt ut.')),
      card('vo2', 'VO2max', [['Datum'], ['VO2max', 1], ['Källa']]),
    ),
  );
  document.getElementById('health-readiness').classList.add('full');
  for (const name of ['rhr', 'hrv', 'sleep', 'vo2']) {
    document.getElementById(`health-${name}`).classList.add('mid');
  }
}

export function renderHealth(view, data, { range, palette }) {
  if (!document.getElementById('health-form')) layout(view);
  drawForm(data.form);
  drawInTurn([
    () => drawReadiness(data, range, palette),
    () => drawRhr(data, range, palette),
    () => drawHrv(data, range, palette),
    () => drawSleep(data, range, palette),
    () => drawVo2(data, range, palette),
  ]);
}
