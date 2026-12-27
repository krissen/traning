// Prestation: efficiency factor, heart rate efficiency, decoupling, heart rate
// zones and recovery heart rate.
import {
  chartCard, dataTable, draw, drawInTurn, element, swedish,
} from './chart.js';
import {
  at, deviceLines, records, smooth, spanDays,
} from './charts-common.js';
import { inRange, panels } from './training.js';

// The rows the Shiny tables show when no range is set.
const OPEN_ROWS = 28;
const OPEN_MONTHS = 12;

// As report_*(): the day `to` is not part of a session window.
const sessions = (columns, { from, to }) => records(
  columns,
  (d) => (!from || d >= from) && (!to || d < to),
);

const dots = (data, colour, days) => ({
  name: 'Pass', type: 'scatter', data, symbolSize: days <= 30 ? 7 : 4,
  itemStyle: { color: colour, opacity: days <= 30 ? 0.7 : 0.4 },
});

// Loess from 8 sessions over more than 60 days, the 28-day mean over more
// than 35, as in the Shiny charts.
function trends(rows, field, rolling, days, palette) {
  const red = palette.status.red;
  return [
    ...(days > 60 ? smooth(
      rows.map((r) => [r.date, r.capped ? null : r[field]]),
      0.75,
      palette.primary,
      { min: 8 },
    ) : []),
    ...(days > 35 ? [{
      name: '28-dagars medel',
      type: 'line',
      showSymbol: false,
      data: rows.map((r) => [r.date, r[rolling]]).reverse(),
      lineStyle: { color: red, width: 2 },
      itemStyle: { color: red },
    }] : []),
  ];
}

const tooltip = (decimals) => ({
  trigger: 'axis', valueFormatter: (v) => (v == null ? '—' : swedish(v, decimals)),
});

// Thresholds as background bands with a dotted line at each limit.
const bands = (limits, colour) => ({
  markArea: {
    silent: true,
    data: limits.map(([low, high, name]) => [
      { yAxis: low, itemStyle: { color: colour[name], opacity: 0.08 } }, { yAxis: high },
    ]),
  },
});

function fill(name, rows, range, cells, open = OPEN_ROWS) {
  const shown = range.from || range.to ? rows : rows.slice(0, open);
  document.getElementById(`perf-${name}-data`).fill(shown.map(cells));
}

// A session panel over the weekly km of the same days.
function withVolume(name, data, rows, range, title, series, decimals, palette) {
  const dates = rows.map((r) => r.date).sort();
  const weekly = records(data.weekly, (d) => d >= dates[0] && d <= dates.at(-1));
  const lines = deviceLines(data.devices, range, dates, palette.secondary);
  series[0] = { ...series[0], markLine: lines };
  const option = panels([title, 'Veckokilometer'], [
    ...series.map((s) => ({ ...s, panel: 0 })),
    {
      name: 'Veckokilometer',
      type: 'bar',
      panel: 1,
      data: weekly.map((r) => [r.date, r.km]),
      itemStyle: { color: palette.accent, opacity: 0.7 },
    },
  ], { tooltip: tooltip(decimals), axisPointer: { link: [{ xAxisIndex: 'all' }] } });
  option.yAxis[0] = { ...option.yAxis[0], scale: true };
  draw(`perf-${name}`, rows, option);
}

function drawEf(data, range, palette) {
  const days = spanDays(range);
  const rows = sessions(data.ef, range);
  withVolume('ef', data, rows, range, 'EF (m/min per slag)', [
    dots(rows.map((r) => [r.date, r.ef]), '#666', days),
    ...trends(rows, 'ef', 'ef28', days, palette),
  ], 2, palette);
  fill('ef', rows, range, (r) => [r.date, r.km, r.ef, r.ef28]);
}

function drawHre(data, range, palette) {
  const days = spanDays(range);
  const rows = sessions(data.hre, range);
  const { green, yellow, red } = palette.traffic_bg;
  const base = dots(rows.map((r) => [r.date, r.hre]), '#666', days);
  draw('perf-hre', rows, {
    yAxis: { type: 'value', scale: true, name: 'slag/km', nameGap: 6 },
    grid: { left: 44, right: 16, top: 28, bottom: 56 },
    tooltip: tooltip(0),
    series: [
      {
        ...base,
        ...bands([[0, 700, 'green'], [700, 750, 'yellow'], [800, 1e6, 'red']], { green, yellow, red }),
        markLine: {
          silent: true,
          symbol: 'none',
          label: { show: false },
          lineStyle: { color: '#bbb', type: 'dotted' },
          data: [700, 750, 800].map((yAxis) => ({ yAxis })),
        },
      },
      ...trends(rows, 'hre', 'hre28', days, palette),
    ],
  });
  fill('hre', rows, range, (r) => [r.date, r.km, r.hre, r.hre28]);
}

function drawDecoupling(data, range, palette) {
  const days = spanDays(range);
  const rows = sessions(data.decoupling, range);
  const cap = data.cap_pct;
  const capped = rows.filter((r) => r.capped);
  const clamp = (v) => (v == null ? cap : Math.sign(v) * Math.min(Math.abs(v), cap));
  const base = dots(rows.filter((r) => !r.capped).map((r) => [r.date, r.pct]), '#666', days);
  withVolume('decoupling', data, rows, range, 'Decoupling (%)', [
    {
      ...base,
      ...bands([[-100, 3, 'green'], [3, 5, 'yellow'], [5, 8, 'orange'], [8, 100, 'red']], palette.traffic_bg),
    },
    ...(capped.length ? [{
      name: 'Utanför skalan',
      type: 'scatter',
      symbol: 'triangle',
      symbolSize: 9,
      data: capped.map((r) => [r.date, clamp(r.pct)]),
      itemStyle: { color: palette.traffic_bg.red },
    }] : []),
    ...trends(rows, 'pct', 'pct28', days, palette),
  ], 1, palette);
  fill('decoupling', rows, range, (r) => [r.date, r.km, r.pace, r.hr, r.pct, r.pct28, r.temp]);
}

// lubridate::floor_date(date, "week") is the Sunday before.
function sunday(date) {
  const day = new Date(`${date}T00:00:00Z`);
  day.setUTCDate(day.getUTCDate() - day.getUTCDay());
  return day.toISOString().slice(0, 10);
}

// Weekly shares under a year, monthly from a year.
function zoneShares(data, range) {
  if (spanDays(range) >= 365) {
    return records(data.zone_months, (d) => inRange(d, range)).reverse()
      .map((r) => [r.date, r.z1, r.z2, r.z3]);
  }
  const weeks = new Map();
  for (const r of sessions(data.zones, range)) {
    const sums = weeks.get(sunday(r.date)) ?? [0, 0, 0];
    weeks.set(sunday(r.date), [sums[0] + r.z1, sums[1] + r.z2, sums[2] + r.z3]);
  }
  return [...weeks].map(([week, sums]) => {
    const total = sums[0] + sums[1] + sums[2];
    return [week, ...sums.map((s) => (100 * s) / total)];
  });
}

function drawZones(data, range, palette) {
  const shares = data.zones ? zoneShares(data, range) : [];
  const { green, yellow, red } = palette.traffic_bg;
  draw('perf-zones', shares, {
    yAxis: { type: 'value', min: 0, max: 100, name: '%', nameGap: 6 },
    grid: { left: 40, right: 16, top: 28, bottom: 80 },
    legend: { bottom: 30 },
    tooltip: tooltip(1),
    series: [['Lågintensiv (Z1)', green], ['Tröskel (Z2)', yellow], ['Högintensiv (Z3)', red]]
      .map(([name, colour], i) => ({
        name,
        type: 'bar',
        stack: 'zoner',
        data: shares.map((s) => [s[0], s[i + 1]]),
        itemStyle: { color: colour },
        ...(i === 0 && {
          markLine: {
            silent: true,
            symbol: 'none',
            lineStyle: { color: '#555', type: 'dashed' },
            label: { position: 'insideStartTop', formatter: () => '80 % mål' },
            data: [{ yAxis: 80 }],
          },
        }),
      })),
  });
  const rows = data.zones ? records(data.zone_months, (d) => inRange(d, range)) : [];
  fill('zones', rows, range, (r) => [r.date, r.z1, r.z2, r.z3, r.pi, r.runs, r.minutes], OPEN_MONTHS);
}

function drawRecovery(data, range, palette) {
  const days = spanDays(range);
  const rows = data.recovery ? sessions(data.recovery, range) : [];
  const average = days > 60
    ? smooth(rows.map((r) => [r.date, r.avg_hr ?? null]), 0.75, '#e08a00', {
      min: 8, name: 'Medelpuls (höger)', yAxisIndex: 1, lineStyle: { color: '#e08a00', type: 'dashed' },
    }) : [];
  draw('perf-recovery', rows, {
    yAxis: [
      { type: 'value', scale: true, name: 'bpm', nameGap: 6 },
      { type: 'value', scale: true, splitLine: { show: false }, show: average.length > 0 },
    ],
    // Room for a legend that wraps on a phone.
    grid: { left: 40, right: 40, top: 28, bottom: 100 },
    legend: { bottom: 30 },
    tooltip: tooltip(0),
    series: [
      dots(rows.map((r) => [r.date, r.hr]), '#666', days),
      ...trends(rows, 'hr', 'hr28', days, palette),
      ...average,
    ],
  });
  fill('recovery', rows, range, (r) => [r.date, r.km, r.hr, r.hr28]);
}

function layout(view) {
  const note = (textContent) => element('p', { className: 'note', textContent });
  const lines = 'Mörk linje: trend (loess). Röd linje: 28-dagars medel.';
  const card = (name, title, columns, ...notes) => chartCard(`perf-${name}`, title, [
    ...notes, dataTable(`perf-${name}-data`, columns),
  ]);
  const pair = (...cards) => element('div', { className: 'charts' }, cards);
  view.replaceChildren(
    pair(
      card('ef', 'Efficiency Factor (EF)', [['Datum'], ['Km', 1], ['EF', 2], ['EF 28d', 2]], note(`Högre EF är bättre. ${lines}`)),
      card('hre', 'Heart Rate Efficiency (HRE)', [['Datum'], ['Km', 1], ['HRE', 0], ['HRE 28d', 0]], note(`Lägre HRE är bättre. ${lines}`)),
    ),
    card('decoupling', 'Aerob decoupling', [
      ['Datum'], ['Km', 1], ['Tempo'], ['HR', 0], ['Dekopp %', 1], ['Dekopp 28d', 1], ['Temp', 0],
    ], note(`Lägre decoupling är bättre. ${lines} Trianglar: pass utanför skalan.`)),
    pair(
      card('zones', 'Pulszoner (Seiler)', [
        ['Datum'], ['Z1 %', 1], ['Z2 %', 1], ['Z3 %', 1], ['PI', 2], ['Turer', 0], ['Tot min', 0],
      ]),
      card('recovery', 'Recovery HR', [['Datum'], ['Km', 1], ['Recovery HR', 0], ['RHR 28d', 0]]),
    ),
  );
  for (const name of ['ef', 'decoupling']) document.getElementById(`perf-${name}`).classList.add('tall');
  for (const name of ['hre', 'zones', 'recovery']) document.getElementById(`perf-${name}`).classList.add('mid');
}

export function renderPerformance(view, data, { range, palette }) {
  if (!document.getElementById('perf-ef')) layout(view);
  drawInTurn([
    () => drawEf(data, range, palette),
    () => drawHre(data, range, palette),
    () => drawDecoupling(data, range, palette),
    () => drawZones(data, range, palette),
    () => drawRecovery(data, range, palette),
  ]);
}
