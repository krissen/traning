// What Hälsa and Prestation share: windows, smoothing and device changes.
import { loess } from './loess.js';

const DAY = 86400000;
export const at = (date) => Date.parse(`${date}T00:00:00`);

// The window in days, as .compute_span_days(): a year when an end is open.
// Rounded, since a daylight saving change makes a day 23 or 25 hours.
export const spanDays = ({ from, to }) => (from && to ? Math.round((at(to) - at(from)) / DAY) + 1 : 365);

// Objects of the columns at the rows that `keep` accepts, in file order.
export function records(columns, keep) {
  const names = Object.keys(columns).filter((n) => Array.isArray(columns[n]));
  const out = [];
  for (let i = 0; i < columns[names[0]].length; i += 1) {
    if (keep(columns.date[i])) out.push(Object.fromEntries(names.map((n) => [n, columns[n][i]])));
  }
  return out;
}

// A loess line over [date, value] pairs, or nothing below `min` of them.
export function smooth(pairs, span, colour, { min = 5, name = 'Trend', ...more } = {}) {
  const points = pairs.filter(([, v]) => v != null).map(([d, v]) => [at(d), v])
    .sort((a, b) => a[0] - b[0]);
  if (points.length < min) return [];
  return [{
    name, type: 'line', showSymbol: false, data: loess(points, span),
    lineStyle: { color: colour, width: 2 }, itemStyle: { color: colour }, ...more,
  }];
}

// Device changes within the window, or within the data when an end is open.
// Above six, only new models are named.
// With `swapsOnly`, for charts filled with bars or lines, only a new model is named.
export function deviceLines(devices, { from, to }, dates, colour, swapsOnly = false) {
  if (!dates.length) return undefined;
  const sorted = [...dates].sort();
  const low = from ?? sorted[0];
  const high = to ?? sorted.at(-1);
  const shown = [...devices.date.keys()]
    .filter((i) => devices.date[i] >= low && devices.date[i] <= high);
  if (!shown.length) return undefined;
  const many = swapsOnly || shown.length > 6;
  return {
    silent: true,
    symbol: 'none',
    data: shown.map((i) => {
      const named = !many || devices.swap[i];
      return {
        xAxis: at(devices.date[i]),
        lineStyle: { color: colour, type: named ? 'dashed' : 'dotted', opacity: named ? 0.6 : 0.4 },
        label: {
          show: named, position: 'insideEndTop', fontSize: 9, color: colour,
          backgroundColor: 'rgba(255, 255, 255, 0.85)',
          formatter: () => devices.label[i],
        },
      };
    }),
  };
}
