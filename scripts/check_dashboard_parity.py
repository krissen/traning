#!/usr/bin/env python3
"""Check that the dashboard shows what R reports, for every preset and sport.

    .venv/bin/python scripts/check_dashboard_parity.py [--data-dir DIR]

Copies the caches of DIR (default $TRANING_DATA), builds the dashboard from the
copy, serves it with the receiver and reads the drawn page in Chromium. The
reference is scripts/dashboard_reference.R on the same copy. Exit 1 on any
mismatch. Needs playwright; the receiver runs from python/.venv.

Översikt and Träning exist so far; a new tab adds its cells here.
"""

import argparse
import json
import subprocess
import sys
import tempfile
from datetime import date, timedelta
from pathlib import Path

from measure_app_perf import ROOT, data_copy, r_env, start_app, stop
from playwright.sync_api import sync_playwright

PRESETS = ["all", "7d", "4w", "6w", "3m", "6m", "ytd", "12m", "2y", "5y"]
# The last two are empty: before the first session, and from after to.
CUSTOM = [
    ("2015-03-09", "2015-05-03"),
    ("2026-12-24", "2026-12-24"),
    ("2001-01-01", "2001-02-01"),
    ("2026-05-01", "2026-04-01"),
]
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
            "—" if v is None else v if h == "Datum" else f"{v:.{DECIMALS[h]}f}".replace(".", ",")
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


def show(page, tab="overview", **state):
    """Set the URL state and wait until the last chart of the tab is drawn again."""
    last = {"overview": "overview-mini_volume", "training": "training-pace_week_delta"}[tab]
    hash_ = "&".join(f"{k}={v}" for k, v in {"tab": tab, **state}.items())
    before = page.evaluate("window.__perf.length")
    if page.evaluate("location.hash.slice(1)") == hash_:
        return
    page.evaluate("h => { location.hash = h }", hash_)
    page.wait_for_function(
        "([n, last]) => window.__perf.slice(n).some((e) => e.name === last)", arg=[before, last]
    )


def window_of(case):
    """The ISO dates of a case, as mod_date_preset.R computes them."""
    days = {"7d": 7, "4w": 28, "6w": 42, "3m": 90, "6m": 182, "12m": 365, "2y": 730, "5y": 1826}
    today = date.today()
    name = case["name"]
    if name == "all":
        return None, None
    if name == "ytd":
        return f"{today.year}-01-01", today.isoformat()
    if name in days:
        return (today - timedelta(days=days[name])).isoformat(), today.isoformat()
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
    sys.exit(1 if failed else 0)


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


def compare(url, cases, ref):
    failed = 0
    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={"width": 1440, "height": 900})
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
        total = len(cases) * len(sports) * (len(CELLS) + len(TRAINING))
        print(f"\n{total - failed} of {total} cells match; page errors: {errors or 'none'}")
        browser.close()
    return failed or len(errors)


if __name__ == "__main__":
    main()
