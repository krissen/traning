// Utveckling: months and years side by side, pace per year and a date period.
import {
  chartCard, dataTable, draw, drawInTurn, element, MONTHS, swedish,
} from './chart.js';
import { inRange } from './training.js';

// "Km/dag" on Träning is that day's distance, and "med" reads as median.
const HEADINGS = { 'Km/dag': 'Km/dag, snitt', 'Km, med': 'Km, medel' };
const DECIMALS = { 'Km/dag': 2, 'Km, tot': 1, 'Km, max': 1, 'Km, med': 1, Km: 1 };
// The six buttons of the Shiny card "Datumperiod"; Infinity is the whole history.
const PERIODS = [
  ['1v', 7], ['1 mån', 30], ['3 mån', 90], ['6 mån', 180], ['1 år', 365], ['Allt', Infinity],
];

// The section under a chart, filled from a table of the sport file.
function fillTable(id, { head, rows }) {
  const previous = document.getElementById(id);
  const node = dataTable(id, head.map((title) => [HEADINGS[title] ?? title, DECIMALS[title]]));
  node.open = previous.open;
  previous.replaceWith(node);
  node.fill(rows);
}

const column = ({ head, rows }, name) => rows.map((row) => row[head.indexOf(name)]);

export const paceText = (pace) => {
  const seconds = Math.trunc(pace * 60);
  // As dec_to_mmss(): a broken row gives an absurd pace.
  if (!(Math.abs(seconds) <= 2147483647)) return '—';
  return `${Math.trunc(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
};

// "Km, tot" of every year in a report, oldest first.
function drawYears(id, table, palette) {
  const km = column(table, 'Km, tot');
  const points = column(table, 'År').map((year, i) => [String(year), km[i]]).reverse();
  draw(id, points, {
    xAxis: { type: 'category' },
    yAxis: { type: 'value' },
    grid: { left: 52, right: 16, top: 12, bottom: 56 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => `${swedish(v, 1)} km` },
    series: [{ name: 'Km', type: 'bar', data: points, itemStyle: { color: palette.accent } }],
  });
}

function drawCumulative(years, palette) {
  draw('progress-yearstatus', years, {
    xAxis: { type: 'value', min: 1, max: 52, axisLabel: { formatter: (v) => `V${Math.round(v)}`, showMaxLabel: false } },
    yAxis: { type: 'value' },
    grid: { left: 52, right: 72, top: 12, bottom: 56 },
    tooltip: {
      trigger: 'item',
      formatter: (p) => `${p.seriesName}, vecka ${p.value[0]}: ${swedish(p.value[1], 0)} km`,
    },
    series: years.map(({ year, current, km }) => ({
      name: String(year),
      type: 'line',
      z: current ? 3 : 2,
      data: km.map((total, i) => [i + 1, total]),
      showSymbol: false,
      triggerLineEvent: true,
      lineStyle: {
        color: current ? palette.run_profile.current : '#bbb', width: current ? 3 : 1,
      },
      itemStyle: { color: current ? palette.run_profile.current : '#bbb' },
      endLabel: {
        show: current, color: palette.run_profile.current,
        formatter: (p) => `${year}: ${swedish(p.value[1], 0)} km`,
      },
    })),
  });
}

function drawMonth(table, palette) {
  const tempo = column(table, 'Tempo');
  const km = column(table, 'Km');
  const points = column(table, 'Datum').map((date, i) => {
    const [minutes, seconds] = (tempo[i] ?? '').split(':').map(Number);
    return [Number(date.slice(8)), km[i], minutes + seconds / 60];
  });
  const paces = points.map((p) => p[2]).filter(Number.isFinite);
  const [fastest, slowest] = [Math.min(...paces), Math.max(...paces)];
  const note = document.getElementById('progress-month_this-note');
  note.hidden = !paces.length;
  note.textContent = `Färg = passets tempo: grönt = snabbast (${paceText(fastest)} min/km), `
    + `rött = långsammast (${paceText(slowest)} min/km).`;
  draw('progress-month_this', points, {
    xAxis: { type: 'value', name: 'Dag', min: 1, max: 31, minInterval: 1 },
    yAxis: { type: 'value', name: 'km', nameGap: 6 },
    grid: { left: 40, right: 90, top: 24, bottom: 56 },
    tooltip: {
      trigger: 'item',
      formatter: (p) => `Dag ${p.value[0]}: ${swedish(p.value[1], 1)} km, ${paceText(p.value[2])} min/km`,
    },
    visualMap: {
      seriesIndex: 1, dimension: 2, min: fastest, max: slowest,
      right: 0, top: 'middle', inRange: { color: [palette.traffic.calm, palette.traffic.fast] },
      formatter: (v) => paceText(v),
    },
    series: [
      { type: 'bar', barWidth: 2, silent: true, data: points, itemStyle: { color: '#999' } },
      { type: 'line', data: points, lineStyle: { opacity: 0 }, symbol: 'circle', symbolSize: 10 },
    ],
  }, 'Inga pass registrerade den här månaden.');
}

function drawPaceYear(data, palette) {
  const years = data?.year ?? [];
  const colour = palette.run_profile.history;
  const series = (values) => years.map((year, i) => [year, values[i]]);
  // Room around the milestones that sit on the edge of the range.
  const [low, high] = data?.range ?? [];
  const pad = (high - low) * 0.05;
  draw('progress-pace', years, {
    xAxis: { type: 'value', min: 'dataMin', max: 'dataMax', minInterval: 1, axisLabel: { formatter: (v) => String(Math.round(v)) } },
    yAxis: {
      type: 'value', inverse: true, min: low - pad, max: high + pad,
      axisLabel: { formatter: paceText, showMinLabel: false, showMaxLabel: false },
    },
    grid: { left: 52, right: 70, top: 16, bottom: 56 },
    tooltip: { trigger: 'item', formatter: (p) => p.data.text ?? `${p.value[0]}: ${paceText(p.value[1])} min/km` },
    series: years.length ? [
      // The band is the 75th percentile stacked on top of the 25th.
      {
        type: 'line', stack: 'band', stackStrategy: 'all', data: series(data.p25),
        symbol: 'none', lineStyle: { opacity: 0 }, silent: true,
      },
      {
        type: 'line', stack: 'band', stackStrategy: 'all', silent: true, symbol: 'none',
        data: series(data.p75.map((v, i) => v - data.p25[i])),
        lineStyle: { opacity: 0 }, areaStyle: { color: colour, opacity: 0.18 },
      },
      {
        name: 'Median', type: 'line', data: series(data.median), symbolSize: 6,
        lineStyle: { color: colour }, itemStyle: { color: colour },
      },
      {
        name: 'Milstolpar', type: 'line', lineStyle: { opacity: 0 }, symbol: 'circle', symbolSize: 10,
        itemStyle: { color: palette.run_profile.fill.light, borderColor: palette.run_profile.fill.dark, borderWidth: 1 },
        data: data.milestones.map((m) => ({
          value: [m.year, m.y],
          text: m.label.replace('\n', ': '),
          // A mark on the fast edge has no room above it.
          label: { position: m.y <= data.range[0] ? 'bottom' : 'top' },
        })),
        label: {
          show: true, position: 'top', fontSize: 10, color: palette.run_profile.fill.darker,
          backgroundColor: palette.run_profile.fill.bg, padding: 3,
          formatter: (p) => data.milestones[p.dataIndex].label,
        },
        labelLayout: { moveOverlap: 'shiftY' },
      },
    ] : [],
  });
}

export const isoWeek = (day) => {
  const thursday = new Date(`${day}T00:00:00Z`);
  thursday.setUTCDate(thursday.getUTCDate() + 3 - ((thursday.getUTCDay() + 6) % 7));
  const year = thursday.getUTCFullYear();
  const week = 1 + Math.floor((thursday - Date.UTC(year, 0, 1)) / 604800000);
  return `${year}-V${String(week).padStart(2, '0')}`;
};

// report_datesum() and plot_datesum().
export function datesum({ date, km, pace, hr }, from, to) {
  const shown = [...date.keys()].filter((i) => inRange(date[i], { from, to }));
  const days = (Date.parse(to) - Date.parse(from)) / 86400000;
  let period = (day) => day.slice(0, 7);
  if (days < 60) period = (day) => day;
  else if (days / 30.44 < 18) period = isoWeek;
  const bars = new Map();
  for (const i of shown) bars.set(period(date[i]), (bars.get(period(date[i])) ?? 0) + (km[i] ?? 0));
  const known = (values) => shown.map((i) => values[i]).filter((v) => v != null);
  const of = (values, f) => (values.length ? f(values) : null);
  const sum = (values) => values.reduce((a, b) => a + b, 0);
  const mean = (values) => sum(values) / values.length;
  const max = (values) => values.reduce((a, b) => Math.max(a, b));
  const min = (values) => values.reduce((a, b) => Math.min(a, b));
  const text = (value) => (value == null ? '—' : paceText(value));
  const total = of(known(km), sum);
  const round = (value) => (value == null ? null : Number(value.toFixed(1)));
  return {
    bars: [...bars].sort(([a], [b]) => (a < b ? -1 : 1)),
    table: {
      head: ['Km, tot', 'Km, max', 'Km, med', 'Tempo, medel', 'Tempo, max', 'Puls, medel', 'Turer'],
      // As the report: rounded, and one row even without sessions.
      rows: [[
        round(total), round(of(known(km), max)), round(of(known(km), mean)),
        text(of(known(pace), mean)), text(of(known(pace), min)),
        of(known(hr), (v) => Math.round(mean(v))), shown.length,
      ]],
    },
  };
}

const isoDate = (d) => new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
const daysAgo = (n) => {
  const d = new Date();
  d.setDate(d.getDate() - n);
  return isoDate(d);
};

// The card has its own range; it outlives a change of sport.
const period = { from: daysAgo(179), to: daysAgo(0) };
let sessions;
let accent;

function drawPeriod() {
  const { bars, table } = datesum(sessions, period.from, period.to);
  draw('progress-datesum', bars, {
    xAxis: { type: 'category' },
    yAxis: { type: 'value', name: 'km', nameGap: 6 },
    grid: { left: 48, right: 16, top: 24, bottom: 56 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => `${swedish(v, 1)} km` },
    series: [{ name: 'Distans', type: 'bar', data: bars, itemStyle: { color: accent } }],
  });
  fillTable('progress-datesum-data', table);
  document.getElementById('datesum-from').value = period.from;
  document.getElementById('datesum-to').value = period.to;
  for (const button of document.querySelectorAll('#datesum-buttons button')) {
    const days = Number(button.dataset.days);
    const from = Number.isFinite(days) ? daysAgo(days - 1) : sessions.date[0];
    button.ariaPressed = String(period.from === from && period.to === daysAgo(0));
  }
}

function periodCard() {
  const buttons = PERIODS.map(([text, days]) => {
    const button = element('button', { type: 'button', textContent: text });
    button.dataset.days = days;
    button.onclick = () => {
      period.to = daysAgo(0);
      period.from = Number.isFinite(days) ? daysAgo(days - 1) : sessions.date[0] ?? daysAgo(179);
      drawPeriod();
    };
    return button;
  });
  const input = (key, text) => {
    const node = element('input', { type: 'date', id: `datesum-${key}` });
    node.onchange = () => {
      if (node.value) period[key] = node.value;
      drawPeriod();
    };
    return element('label', {}, [`${text} `, node]);
  };
  const card = chartCard('progress-datesum', 'Datumperiod', [element('details', { id: 'progress-datesum-data' })]);
  card.insertBefore(element('div', { className: 'tools', id: 'datesum-buttons' }, [
    ...buttons, input('from', 'Från'), input('to', 'Till'),
  ]), card.children[1]);
  return card;
}

function layout(view) {
  const card = (name, title) => chartCard(`progress-${name}`, title, [
    element('details', { id: `progress-${name}-data` }),
  ]);
  const pair = (...cards) => element('div', { className: 'charts' }, cards);
  view.replaceChildren(
    pair(card('monthstatus', 'Löpande månad'), card('monthlast', 'Förra månaden')),
    pair(card('yearstatus', 'Löpande år'), card('yearstop', 'Hela år')),
    chartCard('progress-month_this', 'Denna månad', [
      element('p', { id: 'progress-month_this-note', className: 'note' }),
      element('details', { id: 'progress-month_this-data' }),
    ]),
    card('pace', 'Tempo'),
    periodCard(),
  );
  document.getElementById('progress-pace').classList.add('tall');
}

export function renderProgress(view, data, { palette }) {
  if (!document.getElementById('progress-pace')) layout(view);
  const { tables } = data;
  sessions = data.sessions;
  accent = palette.accent;
  const today = new Date();
  const titles = {
    monthstatus: `Löpande månad: ${MONTHS[today.getMonth()]}, till och med dag ${today.getDate()}`,
    monthlast: `Förra månaden: ${MONTHS[(today.getMonth() + 11) % 12]}`,
  };
  for (const [name, text] of Object.entries(titles)) {
    document.getElementById(`progress-${name}`).parentElement.querySelector('h2').textContent = text;
  }
  const years = (name) => () => {
    drawYears(`progress-${name}`, tables[name], palette);
    fillTable(`progress-${name}-data`, tables[name]);
  };
  drawInTurn([
    years('monthstatus'),
    years('monthlast'),
    () => {
      drawCumulative(data.cumulative, palette);
      fillTable('progress-yearstatus-data', tables.yearstatus);
    },
    years('yearstop'),
    () => {
      drawMonth(tables.month_this, palette);
      fillTable('progress-month_this-data', tables.month_this);
    },
    () => {
      drawPaceYear(data.pace_year, palette);
      fillTable('progress-pace-data', tables.yearstop);
    },
    drawPeriod,
  ]);
}
