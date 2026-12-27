// Chart, card and table helpers shared by the tabs.
import { later, painted } from './app.js';

const EMPTY = 'Ingen data i valt datumintervall.';
export const MONTHS = ['januari', 'februari', 'mars', 'april', 'maj', 'juni', 'juli',
  'augusti', 'september', 'oktober', 'november', 'december'];
const DAYS = ['söndag', 'måndag', 'tisdag', 'onsdag', 'torsdag', 'fredag', 'lördag'];
const PAGE = 15;

export function element(tag, props = {}, children = []) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
}

export const swedish = (value, decimals) => value.toFixed(decimals).replace('.', ',');

export function chartCard(id, title, extra = []) {
  return element('section', { className: 'card' }, [
    element('h2', { textContent: title }),
    element('div', { id, className: 'chart' }),
    element('p', { className: 'empty', textContent: EMPTY, hidden: true }),
    ...extra,
  ]);
}

function registerLocale() {
  echarts.registerLocale('SV', {
    time: {
      month: MONTHS,
      monthAbbr: MONTHS.map((m) => m.slice(0, 3)),
      dayOfWeek: DAYS,
      dayOfWeekAbbr: DAYS.map((d) => d.slice(0, 3)),
    },
  });
  window.addEventListener('resize', () => {
    for (const chart of document.querySelectorAll('.chart')) {
      echarts.getInstanceByDom(chart)?.resize();
    }
  });
}

let localeRegistered = false;

// One step per frame, so the first card is visible before the last is drawn.
export function drawInTurn(steps) {
  const next = () => {
    steps.shift()();
    if (steps.length) later(next);
  };
  next();
}

// No points: the chart is replaced by a sentence saying that data is missing.
export function draw(id, points, option, empty = EMPTY) {
  const node = document.getElementById(id);
  node.hidden = points.length === 0;
  node.nextElementSibling.hidden = points.length > 0;
  node.nextElementSibling.textContent = empty;
  if (points.length) {
    if (!localeRegistered) registerLocale();
    localeRegistered = true;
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

// A collapsed "Data" section, 15 rows a page. columns: [title, decimals];
// no decimals means text. All rows are kept on node.rows.
export function dataTable(id, columns) {
  const body = element('tbody');
  const info = element('span');
  const previous = element('button', { textContent: '←', ariaLabel: 'Föregående sida' });
  const next = element('button', { textContent: '→', ariaLabel: 'Nästa sida' });
  const node = element('details', { id }, [
    element('summary', { textContent: 'Data' }),
    element('table', {}, [
      element('thead', {}, [element('tr', {}, columns.map(
        ([title]) => element('th', { textContent: title }),
      ))]),
      body,
    ]),
    element('p', { className: 'pager' }, [previous, info, next]),
  ]);
  let page = 0;
  const show = () => {
    const rows = node.rows;
    const first = page * PAGE;
    const shown = rows.slice(first, first + PAGE);
    body.replaceChildren(...shown.map((row) => element('tr', {}, row.map((value, i) => {
      const decimals = columns[i][1];
      let textContent = value ?? '—';
      if (value != null && decimals != null) textContent = swedish(value, decimals);
      return element('td', { textContent });
    }))));
    info.textContent = rows.length
      ? `Visar ${first + 1}–${first + shown.length} av ${rows.length}`
      : EMPTY;
    previous.disabled = page === 0;
    next.disabled = first + PAGE >= rows.length;
  };
  previous.onclick = () => { page -= 1; show(); };
  next.onclick = () => { page += 1; show(); };
  node.fill = (rows) => {
    node.rows = rows;
    page = 0;
    show();
  };
  return node;
}
