// Träning: PMC, ACWR, monotony and strain, and change in median pace per week.
import { chartCard, dataTable, draw, element, swedish } from './chart.js';

// The Shiny app shows the latest 28 days in a table when no range is set.
const OPEN_ROWS = 28;

const inRange = (day, { from, to }) => (!from || day >= from) && (!to || day <= to);

// Indices of the days within the range, both ends included.
const daily = (dates, range) => [...dates.keys()].filter((i) => inRange(dates[i], range));

// Table rows, newest first.
function rows(series, fields, range) {
  let shown = daily(series.date, range);
  if (!range.from && !range.to) shown = shown.slice(-OPEN_ROWS);
  return shown.reverse().map((i) => [series.date[i], ...fields.map((f) => series[f][i])]);
}

// Stacked panels with one shared time axis and zoom.
function panels(titles, series, extra = {}) {
  const height = 100 / titles.length;
  return {
    title: titles.map((text, i) => ({
      text, left: 4, top: `${i * height * 0.88}%`, textStyle: { fontSize: 12 },
    })),
    grid: titles.map((_, i) => ({
      left: 48, right: 16, top: `${i * height * 0.88 + 6}%`, height: `${height * 0.88 - 12}%`,
    })),
    xAxis: titles.map((_, i) => ({
      type: 'time', gridIndex: i, axisLabel: { show: i === titles.length - 1, hideOverlap: true },
    })),
    yAxis: titles.map((_, i) => ({ type: 'value', gridIndex: i, scale: false })),
    dataZoom: ['inside', 'slider'].map((type) => ({
      type, xAxisIndex: titles.map((_, i) => i), ...(type === 'slider' && { height: 18, bottom: 6 }),
    })),
    series: series.map((s) => ({ showSymbol: false, ...s, xAxisIndex: s.panel, yAxisIndex: s.panel })),
    ...extra,
  };
}

function drawPmc(pmc, range, palette) {
  const shown = daily(pmc.date, range);
  const points = (values) => shown.map((i) => [pmc.date[i], values[i]]);
  const colour = { neutral: palette.zones.Z1, ...palette.traffic_bg };
  const line = (name, values, color) => ({
    name, type: 'line', panel: 0, data: points(values), lineStyle: { color, width: 2 }, itemStyle: { color },
  });
  draw('training-pmc', shown, panels(['Fitness / Trötthet', 'Form (TSB)', 'Daglig TRIMP'], [
    line('Fitness (CTL)', pmc.ctl, palette.zones.Z1),
    line('Trötthet (ATL)', pmc.atl, palette.traffic_bg.red),
    ...pmc.bands.map((band) => ({
      name: band.short,
      type: 'bar',
      panel: 1,
      stack: 'tsb',
      data: shown.map((i) => [pmc.date[i], pmc.band[i] === band.id ? pmc.tsb[i] : null]),
      itemStyle: { color: colour[band.status] },
    })),
    { name: 'TRIMP', type: 'bar', panel: 2, data: points(pmc.trimp), itemStyle: { color: palette.accent } },
  ], {
    legend: { bottom: 30, data: ['Fitness (CTL)', 'Trötthet (ATL)', ...pmc.bands.map((b) => b.short)] },
    tooltip: { trigger: 'axis', valueFormatter: (v) => (v == null ? '—' : swedish(v, 1)) },
    axisPointer: { link: [{ xAxisIndex: 'all' }] },
  }));
}

function drawAcwr(acwr, range, palette) {
  // As in the Shiny chart, days without a ratio are left out of both panels.
  const shown = daily(acwr.date, range).filter((i) => acwr.acwr[i] != null);
  const points = (values) => shown.map((i) => [acwr.date[i], values[i]]);
  const load = acwr.mode === 'trimp' ? 'Veckobelastning (TRIMP)' : 'Veckokilometer';
  const shade = ['orange', 'green', 'yellow', 'red'];
  draw('training-acwr', shown, panels(['ACWR', load], [
    {
      name: 'ACWR',
      type: 'line',
      panel: 0,
      data: points(acwr.acwr),
      showSymbol: shown.length <= 60,
      lineStyle: { color: palette.primary, width: 2 },
      itemStyle: { color: palette.primary },
      markArea: {
        silent: true,
        label: { position: 'insideTopLeft', fontSize: 10, color: palette.text_dark },
        data: acwr.bands.map(({ low, high, label }, i) => [
          { yAxis: low, name: label, itemStyle: { color: palette.traffic_bg[shade[i]], opacity: 0.1 } },
          { yAxis: high },
        ]),
      },
    },
    {
      name: 'Okopplad ACWR',
      type: 'line',
      panel: 0,
      data: points(acwr.uncoupled),
      lineStyle: { color: '#999', type: 'dashed', width: 1 },
      itemStyle: { color: '#999' },
    },
    { name: load, type: 'bar', panel: 1, data: points(acwr.week), itemStyle: { color: palette.accent } },
  ], {
    legend: { bottom: 30, data: ['ACWR', 'Okopplad ACWR'] },
    tooltip: { trigger: 'axis', valueFormatter: (v) => (v == null ? '—' : swedish(v, 2)) },
  }));
}

function drawMonotony(mono, range, palette) {
  const shown = daily(mono.date, range);
  const points = (values) => shown.map((i) => [mono.date[i], values[i]]);
  const line = (name, panel, values, more) => ({
    name,
    type: 'line',
    panel,
    data: points(values),
    showSymbol: shown.length <= 60,
    lineStyle: { color: palette.primary, width: 2 },
    itemStyle: { color: palette.primary },
    ...more,
  });
  draw('training-monotony', shown, panels(['Monotoni', 'Belastning'], [
    line('Monotoni', 0, mono.monotony, {
      markLine: {
        silent: true,
        symbol: 'none',
        label: { show: false },
        lineStyle: { color: palette.traffic_bg.red, type: 'dashed' },
        data: [{ yAxis: 2 }],
      },
    }),
    line('Belastning', 1, mono.strain),
  ], { tooltip: { trigger: 'axis', valueFormatter: (v) => (v == null ? '—' : swedish(v, 2)) } }));
}

const median = (values) => {
  const sorted = [...values].sort((a, b) => a - b);
  const half = sorted.length >> 1;
  return sorted.length % 2 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2;
};

// Median pace of each week minus that of the previous week with sessions.
// Sessions exclude the end of the range (docs/dev/filter-consistency.md).
function weeklyDelta({ date, pace }, { from, to }) {
  const shown = [...date.keys()].filter((i) => (!from || date[i] >= from) && (!to || date[i] < to));
  if (shown.length < 4) return { points: [], empty: 'För få pass för Δ-vecka.' };
  const weeks = new Map();
  for (const i of shown) {
    const monday = new Date(`${date[i]}T00:00:00Z`);
    monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
    const week = monday.toISOString().slice(0, 10);
    if (!weeks.has(week)) weeks.set(week, []);
    if (pace[i] != null) weeks.get(week).push(pace[i]);
  }
  const medians = [...weeks].filter(([, v]) => v.length).map(([week, v]) => [week, median(v)]);
  const points = medians.slice(1).map(([week, value], i) => [week, value - medians[i][1]]);
  return { points, empty: 'För få veckor för Δ.' };
}

function drawPace(runs, range, palette) {
  const { points, empty } = weeklyDelta(runs, range);
  draw('training-pace_week_delta', points, {
    yAxis: { type: 'value', name: 'min/km', nameGap: 6 },
    grid: { left: 48, right: 16, top: 28, bottom: 56 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => `${v < 0 ? '' : '+'}${swedish(v, 2)} min/km` },
    series: [{
      name: 'Δ mediantempo',
      type: 'bar',
      barMaxWidth: 40,
      data: points.map((point) => ({
        value: point,
        itemStyle: { color: palette.traffic_bg[point[1] < 0 ? 'green' : 'red'] },
      })),
    }],
  }, empty);
}

function layout(view) {
  const note = (textContent) => element('p', { className: 'note', textContent });
  view.replaceChildren(
    chartCard('training-pmc', 'PMC (Fitness / Trötthet / Form)', [
      element('p', { id: 'training-scope', className: 'note' }),
      note('TSB-trösklar är coaching-heuristik, ej validerade för motionslöpning.'),
      dataTable('training-pmc-data', [['Datum'], ['TRIMP', 1], ['CTL', 1], ['ATL', 1], ['TSB', 1]]),
    ]),
    chartCard('training-acwr', 'ACWR (Belastningskvot)', [
      note('ACWR-gränserna är coaching-heuristik, ej validerade för motionslöpning.'),
      element('details', { id: 'training-acwr-data' }),
    ]),
    chartCard('training-monotony', 'Monotoni & Strain', [
      dataTable('training-monotony-data',
        [['Datum'], ['Km/dag', 1], ['Km/vecka', 1], ['Monotoni', 2], ['Belastning', 1]]),
    ]),
    chartCard('training-pace_week_delta', 'Δ Mediantempo per vecka', [
      note('Stapel under noll = snabbare än föregående vecka.'),
    ]),
  );
  for (const id of ['training-pmc', 'training-acwr', 'training-monotony']) {
    document.getElementById(id).classList.add('tall');
  }
}

let latest = 0;

export function renderTraining(view, data, { range, palette }) {
  if (!document.getElementById('training-pmc')) layout(view);
  const { pmc, acwr, monotony, runs } = data;
  // The ACWR columns are TRIMP for composite sports, kilometres otherwise.
  const unit = acwr.mode === 'trimp' ? 'TRIMP' : 'Km';
  const acwrData = dataTable('training-acwr-data',
    [['Datum'], [`${unit}/dag`, 1], [`${unit}/vecka`, 1], ['ACWR', 2]]);
  const previous = document.getElementById('training-acwr-data');
  acwrData.open = previous.open;
  previous.replaceWith(acwrData);
  document.getElementById('training-scope').textContent = pmc.scope;
  // The same name can stand for two numbers, so the titles say which sport.
  const sport = document.getElementById('sport').selectedOptions[0].text;
  const title = (id, text) => {
    document.getElementById(id).parentElement.querySelector('h2').textContent = `${text}: ${sport}`;
  };
  title('training-pmc', 'PMC (Fitness / Trötthet / Form)');
  title('training-acwr', `ACWR (Belastningskvot, ${unit})`);

  // One card per frame, so the first is visible before the last is drawn.
  const turn = ++latest;
  const steps = [
    () => {
      drawPmc(pmc, range, palette);
      document.getElementById('training-pmc-data')
        .fill(rows(pmc, ['trimp', 'ctl', 'atl', 'tsb'], range));
    },
    () => {
      drawAcwr(acwr, range, palette);
      acwrData.fill(rows(acwr, ['day', 'week', 'acwr'], range));
    },
    () => {
      drawMonotony(monotony, range, palette);
      document.getElementById('training-monotony-data')
        .fill(rows(monotony, ['km_day', 'km_week', 'monotony', 'strain'], range));
    },
    () => drawPace(runs, range, palette),
  ];
  const next = () => {
    if (turn !== latest) return;
    steps.shift()?.();
    if (steps.length) requestAnimationFrame(() => setTimeout(next));
  };
  next();
}
