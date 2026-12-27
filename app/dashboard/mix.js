// Sport-mix: distance, time or TRIMP per period and sport, CTL per sport and
// the activity calendar. The window excludes its end, as the R functions do.
import {
  chartCard, dataTable, draw, drawInTurn, element, swedish,
} from './chart.js';
import { isoWeek } from './progress.js';

const PERIODS = {
  month: ['Månad', 'År-mån', 'månad', (day) => day.slice(0, 7)],
  week: ['Vecka', 'ISO-vecka', 'vecka', (day) => isoWeek(day).replace('V', 'W')],
  year: ['År', 'År', 'år', (day) => day.slice(0, 4)],
};
const METRICS = {
  trimp: ['TRIMP', 'TRIMP (Banister)', 'ansträngning', 'TRIMP-data i fönstret (kräver pulsdata)'],
  distance: ['Distans (km)', 'Kilometer', 'distans', 'distansdata i fönstret'],
  duration: ['Tid (min)', 'Minuter (aktiv tid)', 'tid', 'tidsdata i fönstret'],
};
const WEEKDAYS = ['mån', 'tis', 'ons', 'tor', 'fre', 'lör', 'sön'];
const DAY = 86400000;
const TOTAL = 'Totalt';
const REST = 'Vila';

// The choices of the cards outlive a change of tab or period. The ticked sports
// start over when the bucket changes, as in Shiny.
const chosen = {
  period: 'month', metric: 'trimp', sports: null, bucket: null,
};
let shown;

const iso = (time) => new Date(time).toISOString().slice(0, 10);
const inWindow = (day, { from, to }) => (!from || day >= from) && (!to || day < to);

// One hue per sport, the same in the three charts.
function colours(data) {
  const names = [...new Set([...data.sports, ...data.ctl.map((c) => c.label)])]
    .filter((name) => name !== TOTAL).sort((a, b) => a.localeCompare(b, 'sv'));
  return new Map([
    ...names.map((name, i) => [name, `hsl(${Math.round((i * 360) / names.length)} 55% 48%)`]),
    [TOTAL, '#2c2013'], [REST, '#e6e0d6'],
  ]);
}

// plot_sport_mix(): sum per period and sport, then drop what is below 0.1.
export function periodSums(data, metric, period, range) {
  const { date, sport, value } = data.daily[metric];
  const sums = new Map();
  for (let i = 0; i < date.length; i += 1) {
    if (inWindow(date[i], range)) {
      const key = `${PERIODS[period][3](date[i])}|${data.sports[sport[i]]}`;
      sums.set(key, (sums.get(key) ?? 0) + value[i]);
    }
  }
  return [...sums].filter(([, sum]) => sum >= 0.1)
    .map(([key, sum]) => [...key.split('|'), sum])
    .sort((a, b) => (a[0] === b[0] ? a[1].localeCompare(b[1], 'sv') : a[0].localeCompare(b[0])));
}

// plot_sport_calendar(): every day of the window with the sport of most km.
// Days are sorted by sport in the file, so the first of equal values wins.
export function calendarDays(data, range) {
  const { date, sport, value } = data.daily.distance;
  const from = range.from ?? data.first;
  // A bucket without sessions has no first day, and "Allt" no start.
  if (!from) return [];
  // With no end of the window the calendar runs through today, the local one.
  const now = new Date();
  const today = iso(now - now.getTimezoneOffset() * 60000);
  const last = range.to ? iso(Date.parse(range.to) - DAY) : today;
  const best = new Map();
  for (let i = 0; i < date.length; i += 1) {
    const held = best.get(date[i]);
    if (!held || value[i] > held[0] || (value[i] === held[0] && sport[i] < held[1])) {
      best.set(date[i], [value[i], sport[i]]);
    }
  }
  const days = [];
  let trained = false;
  for (let time = Date.parse(from); iso(time) <= last; time += DAY) {
    const day = iso(time);
    const found = best.get(day);
    trained ||= Boolean(found);
    days.push([day, found ? data.sports[found[1]] : REST]);
  }
  return trained ? days : [];
}

function fill(id, columns, rows) {
  const previous = document.getElementById(id);
  const node = dataTable(id, columns);
  node.open = previous.open;
  previous.replaceWith(node);
  node.fill(rows);
}

function drawMix() {
  const { data, range, colour } = shown;
  const { period, metric } = chosen;
  const [, axis, unit, missing] = METRICS[metric];
  const [, periodName, per] = PERIODS[period];
  const rows = periodSums(data, metric, period, range);
  const periods = [...new Set(rows.map((r) => r[0]))];
  const sports = [...new Set(rows.map((r) => r[1]))].sort((a, b) => a.localeCompare(b, 'sv'));
  document.getElementById('mix-bar').parentElement.querySelector('h2').textContent = `Sport-mix (${unit}) per ${per}`;
  draw('mix-bar', rows, {
    xAxis: { type: 'category', data: periods, name: periodName, nameLocation: 'middle', nameGap: 24 },
    yAxis: { type: 'value', name: axis, nameTextStyle: { align: 'left' } },
    grid: { left: 52, right: 16, top: 56, bottom: 64 },
    legend: { type: 'scroll', top: 4 },
    tooltip: { trigger: 'item', formatter: (p) => `${p.name}, ${p.seriesName}: ${swedish(p.value, 1)}` },
    series: sports.map((name) => {
      const sums = new Map(rows.filter((r) => r[1] === name).map((r) => [r[0], r[2]]));
      return {
        name, type: 'bar', stack: 'sport', data: periods.map((p) => sums.get(p) ?? null),
        itemStyle: { color: colour.get(name) },
      };
    }),
  }, `Sport-mix: ingen ${missing}`);
  fill('mix-bar-data', [['Period'], ['Sport'], [METRICS[metric][0], 1]], rows.toReversed());
}

function drawCtl() {
  const { data, range, colour } = shown;
  const lines = data.ctl.filter((c) => chosen.sports.has(c.value) && c.start).map((c) => ({
    label: c.label,
    points: c.ctl.map((v, i) => [iso(Date.parse(c.start) + i * DAY), v])
      .filter(([day]) => inWindow(day, range)),
  })).filter((line) => line.points.length);
  draw('mix-ctl', lines, {
    yAxis: { type: 'value', name: 'CTL (TRIMP/dag, 42d EWMA)', nameTextStyle: { align: 'left' } },
    grid: { left: 40, right: 16, top: 56, bottom: 56 },
    legend: { type: 'scroll', top: 4 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => swedish(v, 1) },
    series: lines.map((line) => ({
      name: line.label, type: 'line', showSymbol: false, data: line.points,
      lineStyle: { color: colour.get(line.label), width: 1.5 }, itemStyle: { color: colour.get(line.label) },
    })),
  }, chosen.sports.size ? 'CTL-overlay: ingen TRIMP-data i fönstret' : 'Välj minst en sport.');
  const rows = lines.flatMap((line) => line.points.map(([day, v]) => [day, line.label, v]))
    .sort((a, b) => b[0].localeCompare(a[0]));
  fill('mix-ctl-data', [['Datum'], ['Sport'], ['CTL', 1]], rows);
}

function cell(params, api) {
  const [x, y] = api.coord([api.value(0), api.value(1)]);
  const [width, height] = api.size([1, 1]);
  const { x: left, width: span } = params.coordSys;
  if (x < left - width / 2 || x > left + span + width / 2) return null;
  return {
    type: 'rect',
    shape: {
      x: x - width / 2, y: y - height / 2, width: Math.max(width - 0.5, 1), height: height - 1,
    },
    style: api.visual('color') ? { fill: api.visual('color') } : {},
  };
}

function drawCalendar() {
  const { data, range, colour } = shown;
  const days = calendarDays(data, range);
  const week = PERIODS.week[3];
  const weeks = [...new Set(days.map(([day]) => week(day)))];
  const names = [...new Set(days.map((d) => d[1]))]
    .sort((a, b) => (a === REST) - (b === REST) || a.localeCompare(b, 'sv'));
  draw('mix-calendar', days, {
    xAxis: { type: 'category', data: weeks },
    yAxis: { type: 'category', data: WEEKDAYS, inverse: true },
    grid: { left: 36, right: 16, top: 56, bottom: 56 },
    legend: { type: 'scroll', top: 4 },
    tooltip: { trigger: 'item', formatter: (p) => `${p.data.day}: ${p.seriesName}` },
    series: names.map((name) => ({
      name,
      type: 'custom',
      renderItem: cell,
      encode: { x: 0, y: 1 },
      itemStyle: { color: colour.get(name) },
      data: days.filter((d) => d[1] === name).map(([day]) => ({
        day, value: [week(day), WEEKDAYS[(new Date(day).getUTCDay() + 6) % 7]],
      })),
    })),
  }, 'Aktivitetskalender: ingen data i fönstret');
  fill('mix-calendar-data', [['Datum'], ['Sport']], days.filter((d) => d[1] !== REST).toReversed());
}

function select(id, label, choices, key) {
  const node = element('select', { id }, Object.entries(choices).map(
    ([value, [text]]) => new Option(text, value),
  ));
  node.value = chosen[key];
  node.onchange = () => {
    chosen[key] = node.value;
    drawMix();
  };
  return element('label', {}, [`${label} `, node]);
}

function ticks() {
  const boxes = shown.data.ctl.map((c) => {
    const box = element('input', { type: 'checkbox', value: c.value, checked: chosen.sports.has(c.value) });
    box.onchange = () => {
      chosen.sports[box.checked ? 'add' : 'delete'](c.value);
      drawCtl();
    };
    return element('label', {}, [box, ` ${c.label}`]);
  });
  document.getElementById('mix-sports').replaceChildren('Sporter att överlagra', ...boxes);
}

function layout(view) {
  const card = (name, title, tools = []) => {
    const node = chartCard(`mix-${name}`, title, [element('details', { id: `mix-${name}-data` })]);
    node.children[0].after(...tools);
    return node;
  };
  view.replaceChildren(
    element('p', { id: 'mix-note', className: 'note' }),
    card('bar', 'Sport-mix per period', [element('div', { className: 'tools' }, [
      select('mix-period', 'Period', PERIODS, 'period'),
      select('mix-metric', 'Mätare', METRICS, 'metric'),
    ])]),
    card('ctl', 'Kronisk belastning per sport', [element('div', { className: 'tools', id: 'mix-sports' })]),
    card('calendar', 'Aktivitetskalender'),
  );
  document.getElementById('mix-bar').classList.add('tall');
  document.getElementById('mix-ctl').classList.add('mid');
  document.getElementById('mix-calendar').classList.add('mid');
}

export function renderMix(view, data, { range, sport, buckets }) {
  if (!document.getElementById('mix-bar')) layout(view);
  const bucket = buckets.includes(sport) ? sport : 'all';
  if (chosen.bucket !== bucket) {
    chosen.bucket = bucket;
    chosen.sports = new Set(data.ctl.filter((c) => c.selected).map((c) => c.value));
  }
  shown = { data, range, colour: colours(data) };
  const note = document.getElementById('mix-note');
  note.textContent = (buckets.includes(sport) ? '' : 'Visar alla sporter; välj en sammansatt grupp för att begränsa. ')
    + 'Gång och Totalt räknar här bara loggade pass. På Träning ingår även vardagsrörelsen '
    + 'i Gång och Alla sporter, så de talen är högre.';
  ticks();
  drawInTurn([drawMix, drawCtl, drawCalendar]);
}
