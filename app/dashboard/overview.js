// Översikt: KPI cards, readiness, weekly volume, latest runs and trivia.
import { painted } from './app.js';

const EMPTY = 'Ingen data i valt datumintervall.';
const RUN_COLUMNS = ['Datum', 'Km', 'Tempo', 'HR', 'Tid'];
const MONTHS = ['januari', 'februari', 'mars', 'april', 'maj', 'juni', 'juli',
  'augusti', 'september', 'oktober', 'november', 'december'];
const DAYS = ['söndag', 'måndag', 'tisdag', 'onsdag', 'torsdag', 'fredag', 'lördag'];

let localeRegistered = false;

function element(tag, props = {}, children = []) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
}

// Built once; later calls only redraw what depends on the date range.
function layout(view, data) {
  const cards = data.kpi.map((card) => element('a', {
    className: `kpi ${card.status}`,
    id: `overview-vb_${card.id}`,
    href: '/',
    title: `Öppna detaljvy för ${card.title} i den gamla appen`,
  }, [element('span', { textContent: card.title }), element('strong', { textContent: card.value })]));

  const chart = (id, title) => element('section', { className: 'card' }, [
    element('h2', { textContent: title }),
    element('div', { id, className: 'chart' }),
    element('p', { className: 'empty', textContent: EMPTY, hidden: true }),
  ]);

  const rows = data.runs.map((run) => element('tr', {}, RUN_COLUMNS.map(
    (column) => element('td', { textContent: run[column] ?? '—' }),
  )));
  const table = element('table', { id: 'overview-recent_runs' }, [
    element('thead', {}, [element('tr', {}, RUN_COLUMNS.map(
      (column) => element('th', { textContent: column }),
    ))]),
    element('tbody', {}, rows),
  ]);

  const facts = data.facts.length
    ? element('ul', { id: 'overview-fun_facts' },
      data.facts.map((fact) => element('li', { textContent: fact })))
    : element('p', { id: 'overview-fun_facts', textContent: 'Ingen data.' });

  view.replaceChildren(
    element('div', { className: 'kpis' }, cards),
    element('div', { className: 'charts' }, [
      chart('overview-mini_readiness', 'Beredskap'),
      chart('overview-mini_volume', 'Veckovolym'),
    ]),
    element('details', {}, [element('summary', { textContent: 'Senaste löppass' }), table]),
    element('details', {}, [element('summary', { textContent: 'Trivia' }), facts]),
  );
  for (const card of data.kpi) painted(`overview-vb_${card.id}`);
  painted('overview-recent_runs');
  painted('overview-fun_facts');
}

// The end of the range is included for daily values and excluded for sessions
// (docs/dev/filter-consistency.md).
function readinessPoints({ date, score }, { from, to }) {
  return date
    .map((day, i) => [day, score[i]])
    .filter(([day]) => (!from || day >= from) && (!to || day <= to));
}

function weeklyVolume({ date, km }, { from, to }) {
  const weeks = new Map();
  date.forEach((day, i) => {
    if ((from && day < from) || (to && day >= to)) return;
    const monday = new Date(`${day}T00:00:00Z`);
    monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
    const week = monday.toISOString().slice(0, 10);
    weeks.set(week, (weeks.get(week) ?? 0) + (km[i] ?? 0));
  });
  return [...weeks];
}

const swedish = (value, decimals) => value.toFixed(decimals).replace('.', ',');

function draw(id, points, option) {
  const node = document.getElementById(id);
  node.hidden = points.length === 0;
  node.nextElementSibling.hidden = points.length > 0;
  if (points.length) {
    if (!localeRegistered) {
      echarts.registerLocale('SV', {
        time: {
          month: MONTHS,
          monthAbbr: MONTHS.map((m) => m.slice(0, 3)),
          dayOfWeek: DAYS,
          dayOfWeekAbbr: DAYS.map((d) => d.slice(0, 3)),
        },
      });
      localeRegistered = true;
      window.addEventListener('resize', () => {
        for (const chart of document.querySelectorAll('.chart')) {
          echarts.getInstanceByDom(chart)?.resize();
        }
      });
    }
    const chart = echarts.getInstanceByDom(node) ?? echarts.init(node, null, { locale: 'SV' });
    chart.setOption({
      animation: false,
      grid: { left: 40, right: 16, top: 12, bottom: 56 },
      xAxis: { type: 'time', axisLabel: { hideOverlap: true } },
      // Wheel and pinch zoom, drag pans; the slider shows the window.
      dataZoom: [{ type: 'inside' }, { type: 'slider', height: 18, bottom: 6 }],
      ...option,
    }, true);
    chart.resize();
  }
  painted(id);
}

export function renderOverview(view, data, { range, palette }) {
  if (!view.querySelector('.kpis')) layout(view, data);

  const readiness = readinessPoints(data.readiness, range);
  const bands = [[0, 40, 'low'], [40, 70, 'medium'], [70, 100, 'high']];
  draw('overview-mini_readiness', readiness, {
    yAxis: { type: 'value', min: 0, max: 100 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => swedish(v, 0) },
    series: [{
      name: 'Beredskap',
      type: 'line',
      data: readiness,
      showSymbol: readiness.length < 200,
      symbolSize: 6,
      lineStyle: { color: palette.primary, width: 2 },
      itemStyle: { color: palette.primary },
      markArea: {
        silent: true,
        data: bands.map(([low, high, level]) => [
          { yAxis: low, itemStyle: { color: palette.readiness_bg[level] } },
          { yAxis: high },
        ]),
      },
    }],
  });

  // The second chart is drawn after the first has painted.
  requestAnimationFrame(() => setTimeout(() => {
    const volume = weeklyVolume(data.running, range);
    draw('overview-mini_volume', volume, {
      yAxis: { type: 'value', name: 'km', nameGap: 4 },
      grid: { left: 40, right: 16, top: 24, bottom: 56 },
      tooltip: { trigger: 'axis', valueFormatter: (v) => `${swedish(v, 1)} km` },
      series: [{
        name: 'Vecka',
        type: 'bar',
        data: volume,
        barMaxWidth: 40,
        itemStyle: { color: palette.accent },
      }],
    });
  }));
}
