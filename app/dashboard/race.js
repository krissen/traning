// Tävling: the form goes to the receiver, which asks R. Nothing is computed here.
import { painted } from './app.js';
import { element, swedish } from './chart.js';

const COLOURS = { Klar: 'green', Tveksam: 'yellow', 'Inte klar': 'red' };
const isoDate = (d) => new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);

// The form outlives a change of tab. Distance stays text: "21,1" is fine.
const form = { date: '', distance: '21,1', weeks: '2' };
let asked = 0;

function show({ plan, prose, readiness }) {
  const row = (tag, cells) => element('tr', {}, cells.map(
    (textContent) => element(tag, { textContent }),
  ));
  const table = plan.length ? [element('table', {}, [
    element('thead', {}, [row('th', Object.keys(plan[0]))]),
    element('tbody', {}, plan.map((week) => row('td', [
      week.Vecka, week.Fas, swedish(week['Mål (km)'], 1), swedish(week['% av baseline'], 0),
    ]))),
  ])] : [];
  document.getElementById('race-plan').replaceChildren(
    ...table,
    element('pre', { textContent: prose }),
  );
  const score = readiness.score == null ? '—' : `${swedish(readiness.score, 0)}/100`;
  document.getElementById('race-readiness').replaceChildren(
    element('p', {
      className: `form-title ${COLOURS[readiness.status] ?? ''}`,
      textContent: `${readiness.status} · ${score}`,
    }),
    element('pre', { textContent: readiness.prose }),
  );
}

async function ask() {
  asked += 1;
  const turn = asked;
  const error = document.getElementById('race-error');
  const results = document.getElementById('race-results');
  results.ariaBusy = 'true';
  let answer;
  let failed = '';
  try {
    const query = new URLSearchParams({
      race_date: form.date, distance: form.distance, weeks: form.weeks,
    });
    const response = await fetch(`race?${query}`);
    const body = await response.json();
    if (response.ok) answer = body;
    else failed = body.detail;
  } catch {
    failed = 'Ingen kontakt med servern.';
  }
  if (turn !== asked) return; // A later question is on its way.
  results.ariaBusy = 'false';
  results.hidden = Boolean(failed);
  error.hidden = !failed;
  error.textContent = failed;
  if (answer) show(answer);
  painted('race-results');
}

function field(key, label, props) {
  const input = element('input', { id: `race-${key}`, value: form[key], ...props });
  input.onchange = () => {
    form[key] = input.value;
    ask();
  };
  return element('label', {}, [`${label} `, input]);
}

function card(title, children) {
  return element('section', { className: 'card' }, [element('h2', { textContent: title }), ...children]);
}

export function renderRace(view) {
  if (!document.getElementById('race-results')) {
    const today = new Date();
    const later = new Date();
    later.setDate(later.getDate() + 42);
    form.date ||= isoDate(later);
    const inputs = element('form', { className: 'tools', noValidate: true }, [
      field('date', 'Tävlingsdag', { type: 'date', min: isoDate(today) }),
      field('distance', 'Distans (km)', { type: 'text', inputMode: 'decimal', size: 6 }),
      field('weeks', 'Taper-veckor', {
        type: 'number', min: 1, max: 4, step: 1,
      }),
      element('button', { textContent: 'Räkna' }),
    ]);
    inputs.onsubmit = (event) => {
      event.preventDefault();
      ask();
    };
    view.replaceChildren(
      card('Tävlingsdatum', [inputs, element('p', {
        id: 'race-error', className: 'error', role: 'alert', hidden: true,
      })]),
      element('div', { id: 'race-results' }, [
        card('Veckoplan', [element('div', { id: 'race-plan', className: 'form' })]),
        card('Tävlingsberedskap', [element('div', { id: 'race-readiness', className: 'form' })]),
      ]),
    );
  }
  ask();
}
