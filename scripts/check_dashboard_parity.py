#!/usr/bin/env python3
"""Check that the dashboard shows what R reports, for every preset and sport.

    .venv/bin/python scripts/check_dashboard_parity.py [--data-dir DIR]

Copies the caches of DIR (default $TRANING_DATA), builds the dashboard from the
copy, serves it with the receiver and reads the drawn page in Chromium. The
reference is scripts/dashboard_reference.R on the same copy. Exit 1 on any
mismatch. Needs playwright; the receiver runs from python/.venv.

A new tab adds its cells here. The panels of Hälsa and Prestation show the whole
history, so their cells are per sport only; Sport-mix is per sport bucket.
"""

import argparse
import json
import re
import subprocess
import sys
import tempfile
from datetime import date, timedelta
from pathlib import Path

from measure_app_perf import ROOT, data_copy, r_env, start_app, stop
from playwright.sync_api import sync_playwright

PRESETS = ["all", "7d", "4w", "6w", "3m", "6m", "ytd", "12m", "2y", "5y"]
# The last two are empty: before the first session, and from after to.
# 2026-06-01..2026-06-30 ends on a day with a run, which must be in it.
CUSTOM = [
    ("2015-03-09", "2015-05-03"),
    ("2026-06-01", "2026-06-30"),
    ("2026-12-24", "2026-12-24"),
    ("2001-01-01", "2001-02-01"),
    ("2026-05-01", "2026-04-01"),
]
PRESET_DAYS = {
    "7d": 7,
    "4w": 28,
    "6w": 42,
    "3m": 90,
    "6m": 182,
    "12m": 365,
    "2y": 730,
    "5y": 1826,
}
# The buttons of the date period card on Utveckling, without "Allt".
BUTTON_DAYS = [7, 30, 90, 180, 365]
CELLS = ["kpi", "readiness", "volume", "runs", "facts"]

READ_PAGE = """() => {
  const series = (id) => {
    const node = document.getElementById(id);
    if (node.hidden) return [];
    return echarts.getInstanceByDom(node).getOption().series[0].data;
  };
  const texts = (selector) => [...document.querySelectorAll(selector)].map((e) => e.textContent);
  return {
    kpi: texts('.kpi strong'),
    readiness: series('overview-mini_readiness'),
    volume: series('overview-mini_volume'),
    runs: [...document.querySelectorAll('#overview-recent_runs tbody tr')].map(
      (tr) => [...tr.cells].map((td) => td.textContent)),
    facts: texts('#overview-fun_facts li'),
  };
}"""


TRAINING = [
    "pmc_table",
    "pmc_chart",
    "acwr_table",
    "acwr_chart",
    "mono_table",
    "mono_chart",
    "pace",
]

READ_TRAINING = """() => {
  const chart = (id) => {
    const node = document.getElementById(id);
    if (node.hidden) return {};
    return Object.fromEntries(echarts.getInstanceByDom(node).getOption().series.map(
      (s) => [s.name, s.data.map((p) => p.value ?? p).filter((p) => p[1] != null)]));
  };
  const table = (id) => {
    const node = document.getElementById(id);
    return {
      head: [...node.querySelectorAll('th')].map((e) => e.textContent),
      rows: node.rows,
      page: [...node.querySelectorAll('tbody tr')].map((tr) => [...tr.cells].map((td) => td.textContent)),
    };
  };
  return {
    pmc_table: table('training-pmc-data'),
    acwr_table: table('training-acwr-data'),
    mono_table: table('training-monotony-data'),
    pmc_chart: chart('training-pmc'),
    acwr_chart: chart('training-acwr'),
    mono_chart: chart('training-monotony'),
    pace: chart('training-pace_week_delta')['Δ mediantempo'] ?? [],
  };
}"""

DECIMALS = {
    "TRIMP": 1,
    "CTL": 1,
    "ATL": 1,
    "TSB": 1,
    "Km/dag": 1,
    "Km/vecka": 1,
    "TRIMP/dag": 1,
    "TRIMP/vecka": 1,
    "ACWR": 2,
    "Monotoni": 2,
    "Belastning": 1,
}


def same_values(shown, expected, tolerance=1e-6):
    """Two lists of rows: equal texts, numbers within the tolerance."""
    return len(shown) == len(expected) and all(
        len(a) == len(b)
        and all(
            x == y if x is None or y is None or isinstance(x, str) else abs(x - y) <= tolerance
            for x, y in zip(a, b, strict=True)
        )
        for a, b in zip(shown, expected, strict=True)
    )


def same_table(table, report):
    """Headers, every row, and the text of the first page."""
    head = list(report)
    rows = [list(row) for row in zip(*report.values(), strict=True)]
    text = [
        [
            "—"
            if v is None
            else v
            if h == "Datum"
            else f"{v:,.{DECIMALS[h]}f}".replace(",", "\u00a0").replace(".", ",")
            for h, v in zip(head, row, strict=True)
        ]
        for row in rows[:15]
    ]
    return table["head"] == head and same_values(table["rows"], rows) and table["page"] == text


def points(report, window, column, keep=None):
    """[date, value] of the days in the window, oldest first, as a chart draws them."""
    low, high = window
    return [
        [day, value]
        for i, (day, value) in enumerate(zip(report["Datum"], report[column], strict=True))
        if value is not None
        and (low is None or day >= low)
        and (high is None or day <= high)
        and (keep is None or keep(i, day))
    ][::-1]


def check_training(got, expected, full, band, window):
    """One result per name in TRAINING."""
    pmc, acwr, mono = full["pmc"], full["acwr"], full["monotony"]
    bands = {
        "Låg belastning": "low",
        "I balans": "balance",
        "Tyngre period": "heavy",
        "Djup belastning": "deep",
    }
    shown = got["pmc_chart"]
    pmc_series = {
        "Fitness (CTL)": points(pmc, window, "CTL"),
        "Trötthet (ATL)": points(pmc, window, "ATL"),
        "TRIMP": points(pmc, window, "TRIMP"),
        **{
            name: points(pmc, window, "TSB", lambda _, day, key=key: band[day] == key)
            for name, key in bands.items()
        },
    }
    ratio = lambda i, _: acwr["ACWR"][i] is not None  # noqa: E731
    unit = "TRIMP" if "TRIMP/vecka" in acwr else "Km"
    load = "Veckobelastning (TRIMP)" if unit == "TRIMP" else "Veckokilometer"
    acwr_series = {
        "ACWR": points(acwr, window, "ACWR"),
        load: points(acwr, window, f"{unit}/vecka", ratio),
    }
    mono_series = {
        "Monotoni": points(mono, window, "Monotoni"),
        "Belastning": points(mono, window, "Belastning"),
    }

    def same_chart(shown, series, has_rows):
        if not has_rows:
            return not shown
        return all(same_values(shown.get(name, []), values) for name, values in series.items())

    pace = expected["pace"]
    return [
        same_table(got["pmc_table"], expected["pmc"]),
        same_chart(shown, pmc_series, pmc_series["TRIMP"]),
        same_table(got["acwr_table"], expected["acwr"]),
        same_chart(got["acwr_chart"], acwr_series, acwr_series["ACWR"]),
        same_table(got["mono_table"], expected["monotony"]),
        # A range with days but no monotony still draws the panel.
        same_chart(got["mono_chart"], mono_series, points(mono, window, "Km/dag")),
        same_values(got["pace"], [list(r) for r in zip(*pace.values(), strict=True)], 1e-4),
    ]


def same_series(shown, expected, decimals):
    """Dates equal, values equal once the page value is rounded like the report."""
    return len(shown) == len(expected) and all(
        day == row["date"] and abs(round(value, decimals) - round(row["value"], decimals)) < 1e-6
        for (day, value), row in zip(shown, expected, strict=True)
    )


def same_runs(shown, expected):
    # The report has no duration column; Tid is checked in tests/testthat.
    def number(text):
        return None if text == "—" else float(text.replace(",", "."))

    return len(shown) == len(expected) and all(
        row[0] == e["Datum"]
        and number(row[1]) == e["Km"]
        and row[2] == e["Tempo"]
        and number(row[3]) == e["HR"]
        for row, e in zip(shown, expected, strict=True)
    )


HEALTH = ["readiness", "rhr", "hrv", "sleep", "vo2"]

READ_HEALTH = """() => {
  const chart = (name) => {
    const node = document.getElementById(`health-${name}`);
    if (node.hidden) return {};
    const out = {};
    for (const s of echarts.getInstanceByDom(node).getOption().series) {
      const key = out[s.name] ? `${s.name} 2` : s.name;
      out[key] = s.data.map((p) => p.value ?? p);
    }
    return out;
  };
  const devices = () => {
    const node = document.getElementById('health-rhr');
    if (node.hidden) return [];
    const line = echarts.getInstanceByDom(node).getOption().series[0].markLine;
    return (line?.data ?? []).map((d) => new Date(d.xAxis).toLocaleDateString('sv-SE'));
  };
  const rows = (name) => document.getElementById(`health-${name}-data`).rows;
  const panels = Object.fromEntries(['readiness', 'rhr', 'hrv', 'sleep', 'vo2'].map(
    (name) => [name, { chart: chart(name), rows: rows(name) }]));
  return { ...panels, devices: devices() };
}"""


def near(shown, expected, tolerance):
    """Rows of the page against rows of R: texts equal, numbers within tolerance."""
    return len(shown) == len(expected) and all(
        (x == y if x is None or y is None or isinstance(x, str) else abs(x - y) <= tolerance)
        for a, b in zip(shown, expected, strict=True)
        for x, y in zip(a, b, strict=False)
    )


def same_curve(series, curve):
    """A loess line within 3 % of the range of R's."""
    if curve is None:
        return series is None
    if series is None:
        return False
    slack = 0.03 * (max(curve) - min(curve)) + 0.05
    return close([p[1] for p in series], curve, slack)


def pairs_of(columns):
    return [list(p) for p in zip(columns["date"], columns["value"], strict=True)]


def check_health(got, expected):
    """One result per name in HEALTH."""
    ok = {}
    rows = [[None if v == "bedöms inte" else v for v in r] for r in got["readiness"]["rows"]]
    shown = got["readiness"]["chart"].get("Beredskap", [])
    ok["readiness"] = same_values(rows, rows_of(expected["readiness"])) and same_values(
        shown, rows_of(expected["scores"])
    )
    rhr = expected["rhr"]
    chart = got["rhr"]["chart"]
    ok["rhr"] = (
        near(got["rhr"]["rows"], rows_of(rhr), 1e-3)
        and same_curve(chart.get("Trend"), expected["rhr_curve"])
        and sorted(got["devices"]) == expected["devices"]
    )
    chart = got["hrv"]["chart"]
    ok["hrv"] = near(got["hrv"]["rows"], rows_of(expected["hrv"]), 0.0501) and all(
        near(
            [p for p in chart.get(f"{m} 7d-snitt", []) if p[1] is not None],
            pairs_of(expected["hrv_week"][m]),
            1e-3,
        )
        for m in ("SDNN", "RMSSD")
    )
    chart = got["sleep"]["chart"]
    names = {"Vaken": "awake", "Kärnsömn": "core", "REM": "rem", "Djupsömn": "deep"}
    ok["sleep"] = (
        near(got["sleep"]["rows"], rows_of(expected["sleep"]), 0.00501)
        and all(
            near(
                # A stage holds null for a period it has no value in.
                [p for p in chart.get(n, []) if p[1] is not None],
                pairs_of(expected["sleep_bars"][f"sleep_{k}"]),
                1e-3,
            )
            for n, k in names.items()
        )
        and same_curve(chart.get("Total sömn"), expected["sleep_curve"])
    )
    chart = got["vo2"]["chart"]
    table = sorted([[r[0], r[1]] for r in got["vo2"]["rows"]])
    ok["vo2"] = near(table, sorted(pairs_of(expected["vo2"])), 1e-3) and same_curve(
        chart.get("Apple Watch 2"), expected["vo2_curve"]
    )
    return ok


def compare_health(page, cases, ref):
    failed = 0
    print(f"\n{'window':<34}" + "".join(f"{c:>11}" for c in HEALTH) + f"{'days':>8}")
    for case, expected in zip(cases, ref["health"], strict=True):
        state = {"preset": case["name"]}
        if "from" in case:
            state = {"preset": "custom", "from": case["from"], "to": case["to"]}
        show(page, "health", **state)
        ok = check_health(page.evaluate(READ_HEALTH), expected)
        failed += sum(not ok[c] for c in HEALTH)
        print(
            f"{case['name']:<34}"
            + "".join(f"{'ok' if ok[c] else 'FAIL':>11}" for c in HEALTH)
            + f"{len(expected['scores'].get('Datum', [])):>8}"
        )
    return failed


PERFORMANCE = ["ef", "hre", "decoupling", "zones", "recovery"]

READ_PERFORMANCE = """() => {
  const day = (x) => (typeof x === 'number' ? new Date(x).toLocaleDateString('sv-SE') : x);
  return Object.fromEntries(['ef', 'hre', 'decoupling', 'zones', 'recovery'].map((name) => {
    const node = document.getElementById(`perf-${name}`);
    const series = node.hidden ? [] : echarts.getInstanceByDom(node).getOption().series;
    return [name, {
      rows: document.getElementById(`perf-${name}-data`).rows,
      chart: Object.fromEntries(series.map((s) => [s.name, s.data.map((p) => p.value ?? p)])),
      devices: (series[0]?.markLine?.data ?? []).filter((d) => d.xAxis).map((d) => day(d.xAxis)),
    }];
  }));
}"""


def check_performance(got, expected):
    """One result per name in PERFORMANCE."""
    ok = {}
    for name in ["ef", "hre", "decoupling", "recovery"]:
        g, e = got[name], expected[name]
        chart = g["chart"]
        good = same_values(g["rows"], rows_of(e["table"]))
        good &= near(chart.get("Pass", []), pairs_of(e["points"]), 1e-6)
        rolling = chart.get("28-dagars medel")
        if chart:
            good &= (
                rolling is None
                if e["rolling"] is None
                else near(rolling or [], pairs_of(e["rolling"]), 1e-6)
            )
            good &= same_curve(chart.get("Trend"), e["curve"])
        if "volume" in e:
            good &= near(chart.get("Veckokilometer", []), pairs_of(e["volume"]), 1e-6)
            good &= sorted(g["devices"]) == (e["devices"] if chart else [])
        ok[name] = bool(good)
    g, e = got["zones"], expected["zones"]
    # The page keeps unrounded weekly shares; months are rounded as reported.
    shares = rows_of(e["shares"])
    good = same_values(g["rows"], rows_of(e["table"]))
    for index, zone in enumerate(["Lågintensiv (Z1)", "Tröskel (Z2)", "Högintensiv (Z3)"]):
        good &= near(g["chart"].get(zone, []), [[r[0], r[index + 1]] for r in shares], 1e-3)
    ok["zones"] = bool(good)
    return ok


def compare_performance(page, cases, ref, sports):
    failed = 0
    print(f"\n{'window':<34}" + "".join(f"{c:>11}" for c in PERFORMANCE) + f"{'ef rows':>10}")
    for index, case in enumerate(cases):
        ok = dict.fromkeys(PERFORMANCE, 0)
        rows = 0
        state = {"preset": case["name"]}
        if "from" in case:
            state = {"preset": "custom", "from": case["from"], "to": case["to"]}
        for sport in sports:
            show(page, "performance", **state, sport=sport)
            expected = ref["performance"][sport][index]
            results = check_performance(page.evaluate(READ_PERFORMANCE), expected)
            for name, good in results.items():
                ok[name] += good
            rows += len(rows_of(expected["ef"]["table"]))
        failed += sum(len(sports) - n for n in ok.values())
        print(
            f"{case['name']:<34}"
            + "".join(f"{f'{ok[c]}/{len(sports)}':>11}" for c in PERFORMANCE)
            + f"{rows:>10}"
        )
    return failed


MIX = ["bars", "ctl", "calendar"]

READ_MIX = """() => {
  const rows = (id) => document.getElementById(id).rows;
  const set = (id, value) => {
    const node = document.getElementById(id);
    node.value = value;
    node.onchange();
  };
  const bars = {};
  for (const period of ['month', 'week', 'year']) {
    for (const metric of ['trimp', 'distance', 'duration']) {
      set('mix-period', period);
      set('mix-metric', metric);
      bars[`${period} ${metric}`] = rows('mix-bar-data');
    }
  }
  set('mix-period', 'month');
  set('mix-metric', 'trimp');
  for (const box of document.querySelectorAll('#mix-sports input:not(:checked)')) box.click();
  const calendar = document.getElementById('mix-calendar');
  return {
    bars,
    ctl: rows('mix-ctl-data'),
    calendar: rows('mix-calendar-data'),
    days: calendar.hidden ? 0 : echarts.getInstanceByDom(calendar).getOption().series.reduce(
      (n, s) => n + s.data.length, 0),
  };
}"""


def by_key(rows):
    """Rows in the order of their texts, so that two sources can be compared."""
    return sorted(rows, key=lambda r: [x for x in r if isinstance(x, str)])


def check_mix(got, expected):
    """One result per name in MIX."""

    def equal(shown, want, tolerance):
        return same_values(by_key(shown), by_key(want), tolerance)

    return {
        "bars": all(equal(got["bars"][k], v, 1e-3) for k, v in expected["bars"].items()),
        # The page has one decimal, as Träning.
        "ctl": equal(got["ctl"], expected["ctl"], 0.051),
        "calendar": got["days"] == expected["days"]
        and equal(got["calendar"], expected["calendar"], 0),
    }


def compare_mix(page, cases, ref):
    failed = 0
    print(f"\n{'window':<34}" + "".join(f"{c:>11}" for c in MIX))
    for index, case in enumerate(cases):
        ok = dict.fromkeys(MIX, 0)
        state = {"preset": case["name"]}
        if "from" in case:
            state = {"preset": "custom", "from": case["from"], "to": case["to"]}
        for bucket, expected in ref["mix"].items():
            show(page, "mix", **state, sport=bucket)
            for name, good in check_mix(page.evaluate(READ_MIX), expected[index]).items():
                ok[name] += good
        buckets = len(ref["mix"])
        failed += sum(buckets - n for n in ok.values())
        print(f"{case['name']:<34}" + "".join(f"{f'{ok[c]}/{buckets}':>11}" for c in MIX))
    return failed


def compare_tabs(page, sports, buckets):
    """CTL on Sport-mix and on Träning: the same number on every day."""
    failed = cells = 0
    for sport in sports:
        bucket = sport if sport in buckets else "all"
        label = page.evaluate(
            "s => [...document.querySelectorAll('#sport option')].find((o) => o.value === s).text",
            sport,
        )
        label = "Totalt" if sport == bucket else label
        show(page, "training", preset="all", sport=sport)
        chart = page.evaluate(READ_TRAINING)["pmc_chart"].get("Fitness (CTL)", [])
        show(page, "mix", preset="all", sport=bucket)
        rows = page.evaluate(READ_MIX)["ctl"]
        mix = {day: value for day, name, value in rows if name == label}
        if not mix:
            continue  # Not among the sports the card offers.
        cells += 1
        training = dict(chart)
        shared = training.keys() & mix.keys()
        differ = [d for d in shared if abs(training[d] - mix[d]) > 1e-9]
        if differ or not shared:
            failed += 1
            day = min(differ, default=None)
            print("CTL differs", sport, len(differ), day, training.get(day), mix.get(day))
    print(f"\nCTL on Sport-mix against Träning: {cells - failed}/{cells} sports")
    return failed, cells


READ_RACE = """() => ({
  rows: [...document.querySelectorAll('#race-plan tbody tr')].map(
    (tr) => [...tr.cells].map((td) => td.textContent)),
  prose: document.querySelector('#race-plan pre').textContent,
  title: document.querySelector('#race-readiness p').textContent,
  readiness: document.querySelector('#race-readiness pre').textContent,
})"""


def compare_race(page, ref):
    """Fill in the form as a user does; one cell per input."""
    ok = 0
    show(page, "race")
    for case in ref["race"]:
        page.fill("#race-date", case["date"])
        page.fill("#race-distance", str(case["distance"]).replace(".", ","))
        page.fill("#race-weeks", str(case["weeks"]))
        page.evaluate("window.__perf = []")
        page.click("form button")
        page.wait_for_function("window.__perf.some((p) => p.name === 'race-results')")
        rows = [
            [week, phase, f"{km:.1f}".replace(".", ","), f"{share:.0f}"]
            for week, phase, km, share in case["rows"]
        ]
        expected = {"rows": rows} | {k: case[k] for k in ("prose", "title", "readiness")}
        got = page.evaluate(READ_RACE)
        ok += got == expected
        if got != expected:
            print("race", case["date"], {k: got[k] for k in got if got[k] != expected[k]})
    print(f"\nrace: {ok}/{len(ref['race'])} inputs match, {len(ref['race'][0]['rows'])} weeks")
    return len(ref["race"]) - ok


def show(page, tab="overview", **state):
    """Set the URL state and wait until the last chart of the tab is drawn again."""
    last = {
        "overview": "overview-mini_volume",
        "training": "training-pace_week_delta",
        "progress": "progress-datesum",
        "profile": "profile-dist_pace_era",
        "health": "health-vo2",
        "performance": "perf-recovery",
        "mix": "mix-calendar",
        "race": "race-results",
    }[tab]
    hash_ = "&".join(f"{k}={v}" for k, v in {"tab": tab, **state}.items())
    before = page.evaluate("window.__perf.length")
    if page.evaluate("location.hash.slice(1)") == hash_:
        return
    page.evaluate("h => { location.hash = h }", hash_)
    page.wait_for_function(
        "([n, last]) => window.__perf.slice(n).some((e) => e.name === last)", arg=[before, last]
    )


def window_of(case):
    """The ISO dates of a case: a preset of n days, today included."""
    today = date.today()
    name = case["name"]
    if name == "all":
        return None, None
    if name == "ytd":
        return f"{today.year}-01-01", today.isoformat()
    if name in PRESET_DAYS:
        first = today - timedelta(days=PRESET_DAYS[name] - 1)
        return first.isoformat(), today.isoformat()
    return case["from"], case["to"]


def compare_training(page, cases, ref, sports):
    failed = 0
    print(f"\n{'window':<34}" + "".join(f"{c:>11}" for c in TRAINING) + f"{'pmc rows':>10}")
    for index, case in enumerate(cases):
        ok = [0] * len(TRAINING)
        rows = 0
        state = {"preset": case["name"]}
        if "from" in case:
            state = {"preset": "custom", "from": case["from"], "to": case["to"]}
        for sport in sports:
            show(page, "training", **state, sport=sport)
            expected = ref["training"][sport]
            window = expected["windows"][index]
            results = check_training(
                page.evaluate(READ_TRAINING),
                window,
                expected["full"],
                expected["band"],
                window_of(case),
            )
            ok = [n + bool(r) for n, r in zip(ok, results, strict=True)]
            rows += len(window["pmc"]["Datum"])
        failed += sum(len(sports) - n for n in ok)
        print(
            f"{case['name']:<34}"
            + "".join(f"{f'{n}/{len(sports)}':>11}" for n in ok)
            + f"{rows:>10}"
        )
    return failed


PROFILE = [
    "monthstatus",
    "monthlast",
    "yearstatus",
    "yearstop",
    "month_this",
    "pace_year",
    "datesum",
    "ridges",
    "tertiles",
    "longest",
    "season",
    "heatmap",
    "eras",
]
TABLE_DECIMALS = {"Km/dag, snitt": 2, "Km, tot": 1, "Km, max": 1, "Km, medel": 1, "Km": 1}
HEADINGS = {"Km/dag": "Km/dag, snitt", "Km, med": "Km, medel"}

READ_CHART = """(id) => {
  const node = document.getElementById(id);
  if (node.hidden) return [];
  return echarts.getInstanceByDom(node).getOption().series.map(
    (s) => s.data.map((p) => p.value ?? p));
}"""

READ_ROWS = """(id) => {
  const node = document.getElementById(id);
  return { head: [...node.querySelectorAll('th')].map((e) => e.textContent), rows: node.rows };
}"""


def rows_of(report):
    return [list(row) for row in zip(*report.values(), strict=True)] if report else []


def same_report(table, report):
    head = [HEADINGS.get(h, h) for h in report]
    return table["head"] == head and same_values(table["rows"], rows_of(report))


def close(a, b, tolerance):
    return len(a) == len(b) and all(abs(x - y) <= tolerance for x, y in zip(a, b, strict=True))


def interpolate(xs, ys, x):
    for x0, x1, y0, y1 in zip(xs, xs[1:], ys, ys[1:], strict=False):
        if x0 <= x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0 or 1)
    return 0.0


def check_progress(page, expected):
    """One result per name in PROFILE that Utveckling shows."""
    chart = lambda name: page.evaluate(READ_CHART, f"progress-{name}")  # noqa: E731
    table = lambda name: page.evaluate(READ_ROWS, f"progress-{name}-data")  # noqa: E731
    ok = {}
    for name in ["monthstatus", "monthlast", "yearstop"]:
        report = expected[name]
        bars = [[str(y), km] for y, km in zip(report["År"], report["Km, tot"], strict=True)][::-1]
        shown = chart(name)
        ok[name] = same_report(table(name), report) and same_values(shown[0] if shown else [], bars)
    # The last point of every year is the year's total up to today.
    totals = dict(zip(expected["yearstatus"]["År"], expected["yearstatus"]["Km, tot"], strict=True))
    past = dict(zip(expected["yearstop"]["År"], expected["yearstop"]["Km, tot"], strict=True))
    today = date.today()
    ends = [series[-1][1] for series in chart("yearstatus")]
    # Sessions without a start time make a year of their own in the report.
    years = sorted(y for y in past if y is not None)
    ok["yearstatus"] = same_report(table("yearstatus"), expected["yearstatus"]) and close(
        ends,
        [(totals.get(y) if y == today.year else past[y]) or 0 for y in years],
        0.051,
    )
    month = expected["month_this"]
    shown = chart("month_this")
    ok["month_this"] = same_report(table("month_this"), month) and same_values(
        [p[:2] for p in shown[0]] if shown else [],
        [[int(d[8:]), km] for d, km in zip(month["Datum"], month["Km"], strict=True)],
    )
    pace, marks = expected["pace_year"], expected["milestones"]
    shown = chart("pace")
    if pace is None:
        ok["pace_year"] = not shown and same_report(table("pace"), expected["yearstop"])
    else:
        median = [[y, v] for y, v in zip(pace["year"], pace["median_pace"], strict=True)]
        top = max(past[y] or 0 for y in pace["year"])
        ok["pace_year"] = (
            same_report(table("pace"), expected["yearstop"])
            and same_values(shown[2], median, 1e-5)
            and close([p[1] for p in shown[0]], pace["p25"], 1e-5)
            # The longest session (the third mark) is of all sessions here, as
            # in the bars of Löpprofil; Shiny takes it within the pace band.
            and same_values(
                [shown[3][i] for i in (0, 1, 3, 4)],
                [[marks["year"][i], marks["y_anchor"][i]] for i in (0, 1, 3, 4)],
                1e-5,
            )
            and past[shown[3][5][0]] == top
        )
    # "Längsta pass" is one number in the pace chart and in Löpprofil's bars.
    if expected["longest"] is not None and pace is not None:
        text = page.evaluate("""() => echarts.getInstanceByDom(
            document.getElementById('progress-pace')).getOption().series[3].data[2].text""")
        # The bars are stacked steps, so a year's longest is their sum.
        bars = expected["longest"]
        totals = {y: 0.0 for y in bars["year"]}
        for year, step in zip(bars["year"], bars["km"], strict=True):
            totals[year] += step
        km = f"{max(totals.values()):.1f}".replace(".", ",")
        ok["pace_year"] &= f" {km} km (" in text
    return ok | {"datesum": check_datesum(page, expected["periods"])}


def check_datesum(page, periods):
    buttons = page.locator("#datesum-buttons button")
    good = True
    for index, period in enumerate(periods):
        if index < 6:
            buttons.nth(index).click()
        else:
            page.fill("#datesum-from", period["from"])
            page.fill("#datesum-to", period["to"])
        got = page.evaluate(READ_ROWS, "progress-datesum-data")
        bars = page.evaluate(READ_CHART, "progress-datesum")
        report = period["table"]
        good &= same_report(got, report)
        # A month of "Allt" sums hundreds of rounded distances.
        good &= same_values(bars[0] if bars else [], rows_of(period["bars"]), 1e-4)
    return bool(good)


def check_profile(page, expected, weekly):
    chart = lambda name: page.evaluate(READ_CHART, f"profile-{name}")  # noqa: E731
    ok = {}

    shown, ridges = chart("pace_ridges"), expected["ridges"]
    if ridges is None:
        ok["ridges"] = not shown
    else:
        groups = sorted(set(ridges["group"]))
        peak = max(ridges["density"])
        ours = max(max(y - row for _, y in series) for row, series in enumerate(shown))
        good = len(groups) == len(shown)
        for row, group in enumerate(groups if good else []):
            xs = [p[0] for p in shown[row]]
            ys = [(p[1] - row) / ours for p in shown[row]]
            # ggplot negates x on a reversed axis.
            good &= all(
                abs(interpolate(xs, ys, -x) - d / peak) <= 0.03
                for g, x, d in zip(ridges["group"], ridges["x"], ridges["density"], strict=True)
                if g == group and xs[0] <= -x <= xs[-1]
            )
        ok["ridges"] = bool(good)

    shown, data = chart("tertile_share"), expected["tertiles"]
    if data is None:
        ok["tertiles"] = not shown
    else:
        km = {
            (y, i): v for y, i, v in zip(data["year"], data["intensity"], data["km"], strict=True)
        }
        years = sorted(set(data["year"]))
        total = {y: sum(v for (year, _), v in km.items() if year == y) for y in years}
        ok["tertiles"] = all(
            same_values(
                series, [[str(y), 100 * km.get((y, name), 0) / total[y]] for y in years], 1e-4
            )
            for name, series in zip(["Snabb", "Medel", "Lugn"], shown, strict=True)
        )

    shown, data = chart("longest_runs"), expected["longest"]
    if data is None:
        # Shiny fails when no year has five sessions; then there is nothing to compare.
        ok["longest"] = True
    else:
        steps = {
            (y, s): v for y, s, v in zip(data["year"], data["segment"], data["km"], strict=True)
        }
        names = ["5:e längsta", "4:e", "3:e", "2:a", "1:a längsta"]
        years = sorted(set(data["year"]))
        ok["longest"] = all(
            same_values(series, [[str(y), steps[y, name]] for y in years], 1e-4)
            for name, series in zip(names, shown, strict=True)
        )

    shown, data = chart("season_pace"), expected["season"]
    if data is None:
        ok["season"] = not shown
    else:
        points_ = [list(r) for r in zip(data["woy"], data["mean_pace"], strict=True)]
        good = same_values(shown[0], points_, 1e-5)
        curve = expected["loess"]
        if curve and len(shown) > 1:
            span = max(data["mean_pace"]) - min(data["mean_pace"]) + 0.5
            ys = [p[1] for p in shown[3]]
            good &= close([p[0] for p in shown[3]], curve["x"], 1e-4)
            good &= close(ys, curve["y"], 0.03 * span)
            good &= close([p[1] / 2 for p in shown[2]], curve["half"], 0.03 * span)
        else:
            good &= (curve is None) == (len(shown) == 1)
        ok["season"] = bool(good)

    shown, data = chart("heatmap_km"), expected["heatmap"]
    # Series: grey cells, filled cells, year names. Rows are the years in order.
    cells = {}
    if shown:
        years = sorted({int(week[:4]) for week in data["week"]})
        cells = {f"{years[int(v[2])]}-{int(v[0] + 0.5):02d}": v[4] for v in shown[1]}
    reference = dict(zip(data["week"], data["km"], strict=True))
    good = cells.keys() == reference.keys() and all(
        abs(cells[k] - reference[k]) < 1e-4 for k in cells
    )
    # For running the cells are the bars of the weekly volume on Översikt.
    if weekly is not None:
        for row in weekly:
            monday, km = row["date"], row["value"]
            year, week, _ = date.fromisoformat(monday).isocalendar()
            if year >= 2005:
                good &= abs(cells.get(f"{year}-{week:02d}", -1) - km) < 1e-4
    ok["heatmap"] = bool(good)

    shown, data = chart("dist_pace_era"), expected["eras"]
    if data is None:
        ok["eras"] = not shown
    else:
        total = sum(v[4] for series in shown for v in series)
        ok["eras"] = total == sum(data["count"]) and [
            sorted(int(v[4]) for v in series) for series in shown
        ] == [
            sorted(n for e, n in zip(data["era"], data["count"], strict=True) if e == era)
            for era in ["2022–2026", "2017–2021", "2011–2016", "2005–2010"]
            if era in data["era"]
        ]
    return ok


def compare_profile(page, ref, sports):
    failed = 0
    print(f"\n{'sport':<16}" + "".join(f"{c[:10]:>12}" for c in PROFILE))
    for sport in sports:
        expected = ref["profile"][sport]
        show(page, "progress", sport=sport)
        ok = check_progress(page, expected)
        show(page, "profile", sport=sport)
        weekly = ref["windows"][0]["volume"] if sport == "running" else None
        ok |= check_profile(page, expected, weekly)
        failed += sum(not ok[c] for c in PROFILE)
        print(f"{sport:<16}" + "".join(f"{'ok' if ok[c] else 'FAIL':>12}" for c in PROFILE))
    return failed


# A sport group whose sessions are removed for the empty-selection check.
EMPTY_GROUP = "wintersport"
DROP_GROUP = """
devtools::load_all(".", quiet = TRUE)
path <- file.path(Sys.getenv("TRANING_DATA"), "cache", "summaries.RData")
name <- load(path)
all <- get(name)
assign(name, all[!all$sport %in% sport_bucket_members(commandArgs(TRUE)[1]), ])
save(list = name, file = path)
"""

# What a tab still draws or lists. An emptied panel adds nothing.
LEFT_OVER = """() => {
  const found = [];
  for (const node of document.querySelectorAll('main .chart')) {
    if (node.hidden) {
      if (!node.nextElementSibling.textContent) found.push(`${node.id}: empty without a word`);
      continue;
    }
    const series = echarts.getInstanceByDom(node)?.getOption().series ?? [];
    const points = series.flatMap((s) => s.data ?? []).filter((p) => {
      const value = (p?.value ?? p)?.at?.(-1) ?? p?.value ?? p;
      return value != null && value !== 0;
    });
    if (points.length) found.push(`${node.id}: ${points.length} points`);
  }
  for (const node of document.querySelectorAll('main details')) {
    // A row of blanks and zeros states that there is nothing.
    const rows = (node.rows ?? []).filter((r) => r.slice(1).some((v) => v && v !== '—'));
    if (rows.length) found.push(`${node.id}: ${rows.length} rows`);
  }
  return found;
}"""


def check_empty(page, url):
    """Every tab with a sport group without sessions, and with a period without data.

    Each tab is drawn with data first, so that a panel which keeps its old
    picture is seen. Returns (failed, cells).
    """
    page.goto(url)
    page.wait_for_selector(".kpi strong")
    failed = cells = 0
    checks = [
        (tab, {"preset": "all", "sport": EMPTY_GROUP})
        for tab in ["training", "progress", "profile", "performance", "mix"]
    ] + [
        (tab, {"preset": "custom", "from": "2001-01-01", "to": "2001-02-01", "sport": "running"})
        for tab in ["overview", "training", "health", "performance", "mix"]
    ]
    for tab, state in checks:
        show(page, tab, preset="all", sport="running")
        drawn = page.evaluate(LEFT_OVER)  # Must see something, or it checks nothing.
        show(page, tab, **state)
        left = page.evaluate(LEFT_OVER) if drawn else ["nothing drawn before"]
        cells += 1
        if left:
            failed += 1
            print("not emptied", tab, state["sport"], state["preset"], left)
    print(f"\nempty selections: {cells - failed}/{cells} tabs emptied")
    return failed, cells


def run_empty(source, port):
    """Build and serve a copy without EMPTY_GROUP and check the empty selections."""
    with tempfile.TemporaryDirectory() as t:
        tmp = Path(t)
        data_dir = data_copy(tmp, source)
        (data_dir / "cache" / "overview.RData").unlink(missing_ok=True)
        env = r_env(tmp, data_dir)
        (tmp / "drop.R").write_text(DROP_GROUP)
        for cmd in (
            ["Rscript", tmp / "drop.R", EMPTY_GROUP],
            ["Rscript", "inst/cli.R", "--dashboard"],
        ):
            subprocess.run(cmd, cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL)
        with open(tmp / "serve.log", "w") as log, sync_playwright() as p:
            proc, _ = start_app(env, port, log, app="dashboard")
            try:
                browser = p.chromium.launch()
                page = browser.new_page(viewport={"width": 1440, "height": 900})
                page.set_default_timeout(180_000)
                errors = []
                page.on("pageerror", lambda e: errors.append(str(e)))
                failed, cells = check_empty(page, f"http://127.0.0.1:{port}/app/")
                browser.close()
            finally:
                stop(proc)
    print(f"page errors with empty selections: {errors or 'none'}")
    return failed + len(errors), cells


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--data-dir", help="data directory to copy (default: $TRANING_DATA)")
    ap.add_argument("--port", type=int, default=8498)
    args = ap.parse_args()

    cases = [{"name": p} for p in PRESETS]
    cases += [{"name": f"custom {a}..{b}", "from": a, "to": b} for a, b in CUSTOM]

    with tempfile.TemporaryDirectory() as t:
        tmp = Path(t)
        data_dir = data_copy(tmp, args.data_dir)
        # The cache is keyed on the data and the day, not on the code.
        (data_dir / "cache" / "overview.RData").unlink(missing_ok=True)
        env = r_env(tmp, data_dir)
        (tmp / "cases.json").write_text(json.dumps(cases))
        for cmd in (
            ["Rscript", "inst/cli.R", "--dashboard"],
            ["Rscript", "scripts/dashboard_reference.R", tmp / "cases.json", tmp / "ref.json"],
        ):
            subprocess.run(cmd, cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL)
        ref = json.loads((tmp / "ref.json").read_text())

        with open(tmp / "serve.log", "w") as log:
            proc, _ = start_app(env, args.port, log, app="dashboard")
            try:
                failed = compare(f"http://127.0.0.1:{args.port}/app/", cases, ref)
            finally:
                stop(proc)
    empty_failed, _ = run_empty(args.data_dir, args.port)
    sys.exit(1 if failed or empty_failed else 0)


def leave_mid_render(page, start, painted, to):
    """Open tab `start` and go to tab `to` as soon as its first card is painted.

    Steps the tab left behind still has queued must not run.
    """
    # Start from the other tab, or setting the hash would not draw anything.
    page.evaluate("to => { location.hash = `tab=${to}` }", to)
    page.wait_for_timeout(500)
    page.evaluate(
        """([start, painted, to]) => {
          const push = window.__perf.push.bind(window.__perf);
          window.__perf.push = (event) => {
            if (event.name === painted) {
              window.__perf.push = push;
              location.hash = `tab=${to}`;
            }
            return push(event);
          };
          location.hash = `tab=${start}`;
          window.__hooked = () => window.__perf.push !== push;
        }""",
        [start, painted, to],
    )
    # A hook that never fired would leave the tab later on, and test nothing now.
    page.wait_for_function("!window.__hooked()")
    page.wait_for_timeout(500)


# Every text a drawn chart shows: canvas labels, a tooltip per series, the
# labels of the zoom slider, and the page text around the charts.
CHART_TEXTS = """() => {
  const found = [...document.querySelectorAll('main *')]
    .filter((e) => !e.childElementCount).map((e) => ['page', e.textContent]);
  for (const node of document.querySelectorAll('.chart')) {
    const chart = echarts.getInstanceByDom(node);
    if (!chart || node.hidden) continue;
    for (const shown of chart.getZr().storage.getDisplayList(true)) {
      if (shown.style?.text != null) found.push([node.id, String(shown.style.text)]);
    }
    const option = chart.getOption();
    option.series.forEach((series, seriesIndex) => {
      if (!series.data?.length || series.silent) return;
      chart.dispatchAction({ type: 'showTip', seriesIndex, dataIndex: series.data.length - 1 });
      const tip = [...node.children].at(-1);
      if (tip && !tip.querySelector('canvas')) found.push([node.id, tip.innerText]);
    });
    const [x] = option.xAxis;
    const slider = option.dataZoom.find((z) => z.type === 'slider');
    if (slider && x.type === 'value') {
      found.push([node.id, String(slider.labelFormatter?.(1234.5) ?? '1234.5')]);
    }
  }
  return found;
}"""
# A decimal point, or a comma between thousands ("0,039" is Swedish).
ENGLISH = re.compile(r"(?<![\d,])[1-9]\d{0,2},\d{3}(?!\d)|\d\.\d")
# A device label carries model and OS versions, which are not numbers.
DEVICE = re.compile(r"(Apple Watch|Forerunner|fenix)[^\n]*")


def check_numbers(page, sports):
    """Numbers in English format, on every tab with the whole history."""
    bad = {}
    for sport in sports:
        for tab in [
            "overview",
            "training",
            "progress",
            "profile",
            "health",
            "performance",
            "mix",
            "race",
        ]:
            show(page, tab, preset="all", sport=sport)
            for where, text in page.evaluate(CHART_TEXTS):
                if ENGLISH.search(DEVICE.sub("", text)):
                    bad.setdefault(f"{tab} {where}", text[:60])
    for where, text in sorted(bad.items()):
        print(f"English number: {where}: {text}")
    return len(bad)


def check_presets(page):
    """Every preset and period button covers as many days as its name says."""

    def length(first, last):
        return (date.fromisoformat(last) - date.fromisoformat(first)).days + 1

    got = {}
    for name, days in PRESET_DAYS.items():
        show(page, preset=name, sport="running")
        window = page.evaluate("async () => (await import('./app.js')).dateRange()")
        got[f"preset {name}"] = (length(window["from"], window["to"]), days)
    show(page, "progress", preset="all", sport="running")
    buttons = page.locator("#datesum-buttons button")
    for index, days in enumerate(BUTTON_DAYS):
        buttons.nth(index).click()
        first, last = (page.input_value(f"#datesum-{end}") for end in ("from", "to"))
        got[f"button {days}"] = (length(first, last), days)
    # A daily series draws one point per day of the window.
    show(page, "training", preset="7d", sport="running")
    got["PMC days, 7 dagar"] = (len(page.evaluate(READ_TRAINING)["pmc_chart"]["Fitness (CTL)"]), 7)
    wrong = {k: v for k, v in got.items() if v[0] != v[1]}
    for name, (shown, days) in wrong.items():
        print(f"{name}: {shown} days, not {days}")
    print(f"{len(got) - len(wrong)} of {len(got)} windows have the named number of days")
    return len(wrong), len(got)


def compare(url, cases, ref):
    failed = 0
    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={"width": 1440, "height": 900})
        # A loaded machine draws slowly; a chart that never draws still fails.
        page.set_default_timeout(180_000)
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(url)
        page.wait_for_function("window.__perf.some((e) => e.name === 'overview-mini_volume')")
        sports = page.locator("#sport option").evaluate_all("o => o.map((e) => e.value)")
        leave_mid_render(page, "training", "training-pmc", "overview")
        leave_mid_render(page, "training", "training-acwr", "overview")
        show(page, preset="all")
        leave_mid_render(page, "training", "training-pmc", "overview")
        leave_mid_render(page, "overview", "overview-mini_readiness", "training")
        show(page, preset="6w")
        leave_mid_render(page, "progress", "progress-monthstatus", "overview")
        leave_mid_render(page, "profile", "profile-pace_ridges", "overview")
        leave_mid_render(page, "health", "health-readiness", "overview")
        leave_mid_render(page, "performance", "perf-ef", "overview")
        leave_mid_render(page, "mix", "mix-bar", "overview")

        print(f"{len(sports)} sport choices; cell = sports that match")
        print(f"{'window':<34}" + "".join(f"{c:>11}" for c in CELLS) + f"{'rows r/v':>12}")
        for case, expected in zip(cases, ref["windows"], strict=True):
            ok = dict.fromkeys(CELLS, 0)
            state = {"preset": case["name"]}
            if "from" in case:
                state = {"preset": "custom", "from": case["from"], "to": case["to"]}
            for sport in sports:
                show(page, **state, sport=sport)
                got = page.evaluate(READ_PAGE)
                ok["kpi"] += got["kpi"] == ref["kpi"]
                ok["readiness"] += same_series(got["readiness"], expected["readiness"], 0)
                ok["volume"] += same_series(got["volume"], expected["volume"], 3)
                ok["runs"] += same_runs(got["runs"], ref["runs"])
                ok["facts"] += got["facts"] == ref["facts"]
            failed += sum(len(sports) - n for n in ok.values())
            print(
                f"{case['name']:<34}"
                + "".join(f"{f'{ok[c]}/{len(sports)}':>11}" for c in CELLS)
                + f"{len(expected['readiness']):>7}/{len(expected['volume'])}"
            )
        failed += compare_training(page, cases, ref, sports)
        failed += compare_profile(page, ref, sports)
        failed += compare_health(page, cases, ref)
        failed += compare_performance(page, cases, ref, sports)
        failed += compare_mix(page, cases, ref)
        failed += compare_race(page, ref)
        differ, tabs = compare_tabs(page, sports, list(ref["mix"]))
        failed += differ
        short, windows = check_presets(page)
        failed += short
        tabs += windows
        total = len(cases) * len(sports) * (len(CELLS) + len(TRAINING)) + len(sports) * len(PROFILE)
        total += len(cases) * (len(HEALTH) + len(sports) * len(PERFORMANCE))
        total += len(cases) * len(ref["mix"]) * len(MIX) + len(ref["race"]) + tabs
        english = check_numbers(page, ["running", "cycling", "all"])
        print(f"{english} places with numbers in English format")
        failed += english
        total += english
        print(f"\n{total - failed} of {total} cells match; page errors: {errors or 'none'}")
        browser.close()
    return failed or len(errors)


if __name__ == "__main__":
    main()
