// The page shell: tabs, date range, sport, and the notice about new data.
// A new tab is a JSON file from build_dashboard(), a render function and a row
// in TABS. A tab without a render function links to the Shiny app.
import { renderOverview } from './overview.js';
import { renderTraining } from './training.js';
import { renderHealth } from './health.js';
import { renderPerformance } from './performance.js';
import { renderProgress } from './progress.js';
import { renderMix } from './mix.js';
import { renderProfile } from './profile.js';

const SHINY_URL = '/';
const TABS = [
  { id: 'overview', label: 'Översikt', file: () => 'overview.json', render: renderOverview },
  {
    id: 'training', label: 'Träning', file: ({ sport }) => `sport/${sport}.json`, render: renderTraining,
  },
  {
    id: 'progress', label: 'Utveckling', file: ({ sport }) => `profile/${sport}.json`,
    render: renderProgress, history: true,
  },
  {
    id: 'mix', label: 'Sport-mix', render: renderMix,
    file: ({ sport }) => `mix/${meta.buckets.includes(sport) ? sport : 'all'}.json`,
  },
  {
    id: 'health', label: 'Hälsa', file: () => 'health.json', render: renderHealth, sportless: true,
  },
  {
    id: 'performance', label: 'Prestation', file: ({ sport }) => `perf/${sport}.json`, render: renderPerformance,
  },
  {
    id: 'profile', label: 'Löpprofil', file: ({ sport }) => `profile/${sport}.json`,
    render: renderProfile, history: true,
  },
  { id: 'race', label: 'Tävling' },
];

// [value, label, days back]. The same windows as mod_date_preset.R.
const PRESETS = [
  ['all', 'Allt'], ['7d', '7 dagar', 7], ['4w', '4 veckor', 28], ['6w', '6 v', 42],
  ['3m', '3 månader', 90], ['6m', '6 månader', 182], ['ytd', 'I år'],
  ['12m', '12 månader', 365], ['2y', '2 år', 730], ['5y', '5 år', 1826],
  ['custom', 'Anpassa…'],
];

// Every drawn output is noted here; scripts/measure_app_perf.py waits for it.
window.__perf = [];
export function painted(name) {
  requestAnimationFrame(() => window.__perf.push({ name, error: false, t: performance.now() }));
}

const $ = (id) => document.getElementById(id);
const isoDate = (d) => new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
const daysAgo = (n) => {
  const d = new Date();
  d.setDate(d.getDate() - n);
  return isoDate(d);
};

const state = { tab: 'overview', preset: '6w', sport: 'running', from: '', to: '' };
let meta;
const files = new Map();

function readHash() {
  const query = new URLSearchParams(location.hash.slice(1));
  for (const key of Object.keys(state)) state[key] = query.get(key) ?? state[key];
  if (!TABS.some((tab) => tab.id === state.tab && tab.render)) state.tab = 'overview';
  if (!PRESETS.some(([value]) => value === state.preset)) state.preset = '6w';
}

// {from, to} as ISO dates; null is an open end.
export function dateRange() {
  const { preset } = state;
  if (preset === 'all') return { from: null, to: null };
  if (preset === 'custom') return { from: state.from || null, to: state.to || null };
  const today = daysAgo(0);
  if (preset === 'ytd') return { from: `${today.slice(0, 4)}-01-01`, to: today };
  return { from: daysAgo(PRESETS.find(([value]) => value === preset)[2]), to: today };
}

async function load(file) {
  if (!files.has(file)) {
    const response = await fetch(`data/${file}`);
    if (!response.ok) throw new Error(`${file}: ${response.status}`);
    files.set(file, await response.json());
  }
  return files.get(file);
}

function option(value, label) {
  return new Option(label, value);
}

function notice(text, button) {
  const node = $('notice');
  node.textContent = text;
  if (button) {
    const reload = document.createElement('button');
    reload.textContent = button;
    reload.onclick = () => location.reload();
    node.append(' ', reload);
  }
  node.hidden = false;
}

let shown = 0;
let drawnTab;

// Draw in a later frame. Dropped if show() has run since, so that no tab draws
// into a view that has been replaced.
export function later(draw) {
  const turn = shown;
  requestAnimationFrame(() => setTimeout(() => {
    if (turn === shown) draw();
  }));
}

async function show() {
  for (const link of $('tabs').querySelectorAll('a[data-tab]')) {
    link.toggleAttribute('aria-current', link.dataset.tab === state.tab);
  }
  $('preset').value = state.preset;
  $('sport').value = state.sport;
  $('from').value = state.from;
  $('to').value = state.to;
  const tab = TABS.find((t) => t.id === state.tab);
  // Utveckling and Löpprofil show the whole history.
  $('period').hidden = Boolean(tab.history);
  $('sports').hidden = Boolean(tab.sportless);
  $('custom').hidden = Boolean(tab.history) || state.preset !== 'custom';
  const turn = ++shown;
  try {
    const data = await load(tab.file(state));
    if (turn !== shown) return; // A later choice was made while loading.
    if (drawnTab !== tab.id) {
      for (const chart of document.querySelectorAll('.chart')) echarts.getInstanceByDom(chart)?.dispose();
      $('view').replaceChildren();
      drawnTab = tab.id;
    }
    tab.render($('view'), data, {
      range: dateRange(), sport: state.sport, palette: meta.palette, buckets: meta.buckets,
    });
  } catch (error) {
    notice(`Kunde inte visa ${tab.label}: ${error.message}`);
    throw error;
  }
}

function change(key, value) {
  state[key] = value;
  // A first custom range starts as the default window.
  if (key === 'preset' && value === 'custom' && !state.from && !state.to) {
    state.from = daysAgo(42);
    state.to = daysAgo(0);
  }
  location.hash = new URLSearchParams(state).toString();
}

async function fetchMeta() {
  const response = await fetch('data/meta.json', { cache: 'no-store' });
  if (!response.ok) throw new Error(`meta.json: ${response.status}`);
  return response.json();
}

async function start() {
  for (const tab of TABS) {
    const link = document.createElement('a');
    link.textContent = tab.label;
    if (tab.render) {
      link.href = `#tab=${tab.id}`;
      link.dataset.tab = tab.id;
      link.onclick = (event) => {
        event.preventDefault();
        change('tab', tab.id);
      };
    } else {
      link.href = SHINY_URL;
      link.title = 'Öppnas i den gamla appen';
      link.textContent += ' ↗';
    }
    $('tabs').append(link);
  }
  try {
    meta = await fetchMeta();
  } catch (error) {
    notice(`Ingen byggd data ännu (${error.message}). Kör: Rscript inst/cli.R --dashboard`);
    return;
  }
  for (const [value, label] of PRESETS) $('preset').add(option(value, label));
  for (const { group, choices } of meta.sports) {
    const node = document.createElement('optgroup');
    node.label = group;
    node.append(...choices.map(({ value, label }) => option(value, label)));
    $('sport').append(node);
  }
  for (const id of ['preset', 'sport', 'from', 'to']) {
    $(id).onchange = (event) => change(id, event.target.value);
  }
  window.addEventListener('hashchange', () => {
    readHash();
    show();
  });
  readHash();
  await show();

  setInterval(async () => {
    try {
      if ((await fetchMeta()).built_at !== meta.built_at) {
        notice('Ny data har kommit in.', 'Ladda om');
      }
    } catch {
      // Offline or mid-deploy: ask again in a minute.
    }
  }, 60000);
}

start();
