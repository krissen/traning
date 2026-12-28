// Löpprofil: six views of the whole history, finished in R.
import { chartCard, draw, drawInTurn, element, swedish } from './chart.js';
import { paceText } from './progress.js';

// Coloured rectangles [x0, x1, y0, y1], zoomable like the other charts.
function rectangles(data, more) {
  return {
    type: 'custom',
    // Zooming keeps the data outside the window; do not draw it over the axes.
    clip: true,
    data,
    encode: { x: [0, 1], y: [2, 3] },
    renderItem: (params, api) => {
      const [x0, y0] = api.coord([api.value(0), api.value(2)]);
      const [x1, y1] = api.coord([api.value(1), api.value(3)]);
      return {
        type: 'rect',
        shape: { x: Math.min(x0, x1), y: Math.min(y0, y1), width: Math.abs(x1 - x0) - 0.5, height: Math.abs(y1 - y0) - 0.5 },
        style: { fill: data[params.dataIndex].itemStyle.color },
      };
    },
    ...more,
  };
}

const zoom = (axes, filterMode = 'none') => ['inside', 'slider'].map((type) => ({
  type, filterMode, xAxisIndex: axes, ...(type === 'slider' && { height: 18, bottom: 6 }),
}));

function drawRidges(ridges) {
  const years = ridges?.years ?? [];
  draw('profile-pace_ridges', years, {
    xAxis: {
      type: 'value', inverse: true, name: 'min/km', nameLocation: 'middle', nameGap: 24,
      min: 'dataMin', max: 'dataMax',
      axisLabel: { formatter: paceText, showMinLabel: false, showMaxLabel: false },
    },
    yAxis: {
      type: 'value', min: 0, max: years.length + 1, interval: 1,
      splitLine: { show: false },
      axisLabel: { formatter: (v) => years[v]?.year ?? '' },
    },
    grid: { left: 48, right: 48, top: 12, bottom: 72 },
    dataZoom: zoom([0]),
    tooltip: {
      trigger: 'item',
      formatter: (p) => {
        const { year, km } = years[p.seriesIndex];
        return `${year}: ${swedish(km, 1)} km`;
      },
    },
    series: years.map(({ density, colour }, row) => ({
      type: 'line',
      // Lower rows cover the ones above them.
      z: years.length - row + 2,
      symbol: 'none',
      triggerLineEvent: true,
      data: density.map((value, i) => [ridges.pace[i], row + (1.8 * value) / ridges.max]),
      lineStyle: { color: '#fff', width: 1 },
      areaStyle: { color: colour, opacity: 0.8, origin: row },
    })),
  });
}

function drawTertiles(data, palette) {
  const years = data?.year ?? [];
  const colours = { Snabb: palette.traffic.fast, Medel: palette.traffic.medium, Lugn: palette.traffic.calm };
  const total = years.map((_, i) => data.Snabb[i] + data.Medel[i] + data.Lugn[i]);
  draw('profile-tertile_share', years, {
    xAxis: { type: 'category', boundaryGap: false },
    yAxis: { type: 'value', max: 100, axisLabel: { formatter: '{value} %' } },
    legend: { bottom: 30, data: Object.keys(colours) },
    grid: { left: 48, right: 16, top: 12, bottom: 80 },
    tooltip: { trigger: 'axis', valueFormatter: (v) => `${swedish(v, 0)} %` },
    series: years.length ? Object.entries(colours).map(([name, color]) => ({
      name,
      type: 'line',
      stack: 'share',
      symbol: 'none',
      data: years.map((year, i) => [String(year), (100 * data[name][i]) / total[i]]),
      lineStyle: { width: 0 },
      itemStyle: { color },
      areaStyle: { color, opacity: 0.92 },
    })) : [],
  });
}

// A bar reaches the longest session; its parts are the steps between the five.
function drawLongest(years, palette) {
  const names = ['5:e längsta', '4:e', '3:e', '2:a', '1:a längsta'];
  draw('profile-longest_runs', years, {
    xAxis: { type: 'category' },
    yAxis: { type: 'value', name: 'km', nameGap: 6 },
    legend: { bottom: 30 },
    grid: { left: 40, right: 16, top: 24, bottom: 92 },
    tooltip: {
      trigger: 'axis',
      formatter: ([first]) => {
        const { year, km } = years[first.dataIndex];
        return `${year}<br>${km.map((v, i) => `${i + 1}. ${swedish(v, 1)} km`).join('<br>')}`;
      },
    },
    series: names.map((name, step) => ({
      name,
      type: 'bar',
      stack: 'longest',
      itemStyle: { color: palette.duration_rank[step] },
      data: years.map(({ year, km }) => {
        const rank = 4 - step;
        return [String(year), (km[rank] ?? 0) - (km[rank + 1] ?? 0)];
      }),
      ...(step === 4 && {
        label: {
          show: true, position: 'top', fontSize: 10,
          formatter: (p) => swedish(years[p.dataIndex].km[0], 0),
        },
      }),
    })),
  });
}

function drawSeason(season, palette) {
  const weeks = season?.week ?? [];
  const { history, current } = palette.run_profile;
  const curve = season?.curve;
  const line = (values) => curve.x.map((x, i) => [x, values[i]]);
  const band = curve ? [
    {
      type: 'line', stack: 'ci', stackStrategy: 'all', symbol: 'none', silent: true,
      data: line(curve.y.map((y, i) => y - curve.half[i])), lineStyle: { opacity: 0 },
    },
    {
      type: 'line', stack: 'ci', stackStrategy: 'all', symbol: 'none', silent: true,
      data: line(curve.half.map((h) => 2 * h)), lineStyle: { opacity: 0 },
      areaStyle: { color: history, opacity: 0.18 },
    },
    { name: 'Loess', type: 'line', symbol: 'none', data: line(curve.y), lineStyle: { color: history } },
  ] : [];
  draw('profile-season_pace', weeks, {
    xAxis: {
      type: 'value', min: 0.5, max: 52.5,
      axisLabel: { formatter: (v) => `V${Math.round(v)}`, showMinLabel: false, showMaxLabel: false },
    },
    yAxis: {
      type: 'value', inverse: true, min: season?.range[0], max: season?.range[1],
      axisLabel: { formatter: paceText },
    },
    grid: { left: 48, right: 16, top: 12, bottom: 56 },
    dataZoom: zoom([0]),
    tooltip: { trigger: 'item', formatter: (p) => `V${p.value[0]}: ${paceText(p.value[1])} min/km` },
    series: weeks.length ? [
      {
        name: 'Medeltempo', type: 'line', symbol: 'circle', symbolSize: 7,
        lineStyle: { opacity: 0 }, itemStyle: { color: current },
        data: weeks.map((week, i) => [week, season.pace[i]]),
        markArea: {
          silent: true,
          label: { position: 'insideTop', color: '#666', fontStyle: 'italic' },
          data: season.seasons.map(({ name, from, to, colour }) => [
            { xAxis: from - 0.5, name, itemStyle: { color: colour, opacity: 0.55 } },
            { xAxis: to + 0.5 },
          ]),
        },
      },
      ...band,
    ] : [],
  });
}

function drawHeatmap(data, palette) {
  const years = data?.years ?? [];
  const cell = (year, week, colour, km) => ({
    value: [week - 0.5, week + 0.5, years.indexOf(year), years.indexOf(year) + 1, km],
    itemStyle: { color: colour },
    year,
    week,
  });
  const empty = years.flatMap((year) => Array.from({ length: 52 }, (_, i) => cell(year, i + 1, '#e0e0e0', null)));
  const filled = (data?.km ?? []).map((km, i) => cell(data.year[i], data.week[i], data.colour[i], km));
  draw('profile-heatmap_km', years, {
    xAxis: {
      type: 'value', min: 0.5, max: 53.5, splitLine: { show: false },
      axisLabel: { formatter: (v) => `V${Math.round(v)}`, showMinLabel: false, showMaxLabel: false },
    },
    yAxis: {
      type: 'value', min: 0, max: years.length, interval: 1, splitLine: { show: false },
      axisLabel: { show: false },
    },
    grid: { left: 48, right: 16, top: 12, bottom: 56 },
    dataZoom: zoom([0]),
    tooltip: {
      trigger: 'item',
      formatter: ({ data: d }) => `${d.year} vecka ${d.week}: ${d.value[4] == null ? 'inga pass' : `${swedish(d.value[4], 1)} km`}`,
    },
    series: years.length ? [
      rectangles(empty),
      rectangles(filled),
      // Year names in the middle of their rows.
      {
        type: 'line', silent: true, symbolSize: 0, lineStyle: { opacity: 0 },
        data: years.map((year, i) => [0.5, i + 0.5]),
        label: { show: true, position: 'left', fontSize: 10, formatter: (p) => years[p.dataIndex] },
      },
    ] : [],
  });
}

// Log distance is linear in log10, so the bins are evenly wide. The panels
// keep their shape: as many beside each other as fit, in balanced rows.
const ERA_WIDTH = 340;
const ERA_HEIGHT = 240;

function drawEras(data, palette) {
  const eras = data?.eras ?? [];
  const log = Math.log10;
  const node = document.getElementById('profile-dist_pace_era');
  const fit = Math.max(1, Math.floor(node.parentElement.clientWidth / ERA_WIDTH));
  const rows = Math.ceil(eras.length / fit) || 1;
  const cols = Math.ceil(eras.length / rows) || 1;
  const width = 100 / cols;
  const place = (i) => ({ left: (i % cols) * width, top: Math.floor(i / cols) * ERA_HEIGHT });
  node.style.height = `${rows * ERA_HEIGHT + 32}px`; // Room for the slider.
  if (!node.eras) new ResizeObserver(() => node.eras.redraw()).observe(node.parentElement);
  // Redrawn only when the number of columns changes, and not after the tab has been left.
  node.eras = { fit, redraw: () => { if (node.isConnected && node.eras.fit !== Math.max(1, Math.floor(node.parentElement.clientWidth / ERA_WIDTH))) drawEras(data, palette); } };
  draw('profile-dist_pace_era', eras, {
    title: eras.map((era, i) => ({ text: era.name, left: `${place(i).left + 0.3}%`, top: place(i).top, textStyle: { fontSize: 12 } })),
    grid: eras.map((_, i) => ({
      left: `${place(i).left + 3.5 / cols + 0.5}%`, width: `${width - 5 / cols - 1}%`,
      top: place(i).top + 24, height: ERA_HEIGHT - 64,
    })),
    xAxis: eras.map((_, i) => ({
      type: 'value', gridIndex: i, min: log(data.km[0]), max: log(data.km.at(-1)),
      splitLine: { show: false }, axisLine: { onZero: false },
      // Only the lowest panel of each column names the distances.
      axisLabel: { show: i + cols >= eras.length, hideOverlap: true, formatter: (v) => `${swedish(10 ** v, 1)} km` },
    })),
    yAxis: eras.map((_, i) => ({
      type: 'value', gridIndex: i, inverse: true, min: data.pace[0], max: data.pace.at(-1),
      splitLine: { show: false }, axisLine: { onZero: false },
      // The last bin edge falls between the ticks.
      axisLabel: { formatter: paceText, showMaxLabel: false },
    })),
    // The slider spans the card, not the first panel.
    dataZoom: zoom(eras.map((_, i) => i)).map((z) => ({ ...z, ...(z.type === 'slider' && { left: 48, right: 16 }) })),
    tooltip: {
      trigger: 'item',
      formatter: ({ data: d }) => `${swedish(10 ** d.value[0], 1)}–${swedish(10 ** d.value[1], 1)} km, ${paceText(d.value[2])}–${paceText(d.value[3])} min/km: ${d.value[4]} pass`,
    },
    series: eras.map((era, i) => rectangles(era.n.map((n, j) => ({
      value: [
        log(data.km[era.km[j] - 1]), log(data.km[era.km[j]]),
        data.pace[era.pace[j] - 1], data.pace[era.pace[j]], n,
      ],
      itemStyle: { color: era.colour[j] },
    })), {
      xAxisIndex: i,
      yAxisIndex: i,
      // The median of all sessions, the same in every panel.
      markLine: {
        silent: true, symbol: 'none', label: { show: false },
        lineStyle: { color: palette.text_dark, type: 'dashed' },
        data: [{ xAxis: log(data.median.km) }, { yAxis: data.median.pace }],
      },
    })),
  });
}

function layout(view) {
  const card = (name, title, note) => chartCard(`profile-${name}`, title, [
    element('p', { className: 'note', textContent: note }),
  ]);
  const pair = (...cards) => element('div', { className: 'charts' }, cards);
  view.replaceChildren(
    card('pace_ridges', 'Tempo per år (täthet)', 'Färg = årets totala km (mörkare = mer).'),
    pair(
      card('tertile_share', 'Tempo-fördelning per år', 'Andel av årets km i lugnt, medelsnabbt och snabbt tempo.'),
      card('longest_runs', 'Längsta pass per år', 'Stapeln visar de fem längsta passen; siffran är det längsta.'),
    ),
    pair(
      card('season_pace', 'Säsongsmönster i tempo', 'Veckans medeltempo över alla år. Bakgrund = årstid; kurva = loess.'),
      card('heatmap_km', 'Veckokilometer per år', 'Cellfärg = kalenderveckans km, måndag–söndag (mörk = få, gul = många). Grå = inga pass.'),
    ),
    card('dist_pace_era', 'Distans × tempo per epok', 'Antal pass per ruta (mörk = få, gul = många). Streck = hela historikens median.'),
  );
  document.getElementById('profile-pace_ridges').classList.add('tall');
  document.getElementById('profile-heatmap_km').classList.add('tall');
  document.getElementById('profile-dist_pace_era').classList.add('full');
}

export function renderProfile(view, data, { palette }) {
  if (!document.getElementById('profile-pace_ridges')) layout(view);
  drawInTurn([
    () => drawRidges(data.ridges),
    () => drawTertiles(data.tertiles, palette),
    () => drawLongest(data.longest, palette),
    () => drawSeason(data.season, palette),
    () => drawHeatmap(data.heatmap, palette),
    () => drawEras(data.eras, palette),
  ]);
}
