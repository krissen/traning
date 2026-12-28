// Översikt: KPI cards, readiness, weekly volume, latest runs and trivia.
import { later, painted } from './app.js';
import { chartCard, draw, element, swedish } from './chart.js';
import { inRange } from './training.js';

const RUN_COLUMNS = ['Datum', 'Km', 'Tempo', 'HR', 'Tid'];
const TRAINING_CARDS = ['ctl', 'tsb', 'acwr'];
// The tab each card opens, as kpi_targets in app/tRanat/app.R.
const TARGETS = {
  readiness: ['health', 'Hälsa'],
  weekly_km: ['progress', 'Utveckling'],
  ctl: ['training&sport=all', 'Träning'],
  tsb: ['training&sport=all', 'Träning'],
  acwr: ['training&sport=all', 'Träning'],
};

// Built once; later calls only redraw what depends on the date range.
function layout(view, data) {
  const cards = data.kpi.map((card) => element('a', {
    className: `kpi ${card.status}`,
    id: `overview-vb_${card.id}`,
    href: `#tab=${TARGETS[card.id][0]}`,
    title: `Öppna ${TARGETS[card.id][1]}`,
  }, [element('span', {
    // These three cover all sports; the training tab has them per sport too.
    textContent: TRAINING_CARDS.includes(card.id) ? `${card.title}, alla sporter` : card.title,
  }), element('strong', { textContent: card.value })]));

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
      chartCard('overview-mini_readiness', 'Beredskap'),
      chartCard('overview-mini_volume', 'Veckovolym'),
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
    .filter(([day]) => inRange(day, { from, to }));
}

function weeklyVolume({ date, km }, { from, to }) {
  const weeks = new Map();
  date.forEach((day, i) => {
    if (!inRange(day, { from, to })) return;
    const monday = new Date(`${day}T00:00:00Z`);
    monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
    const week = monday.toISOString().slice(0, 10);
    weeks.set(week, (weeks.get(week) ?? 0) + (km[i] ?? 0));
  });
  return [...weeks];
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
  later(() => {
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
  });
}
