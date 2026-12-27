#!/usr/bin/env python3
"""Check that the dashboard shows what R reports, for every preset and sport.

    .venv/bin/python scripts/check_dashboard_parity.py [--data-dir DIR]

Copies the caches of DIR (default $TRANING_DATA), builds the dashboard from the
copy, serves it with the receiver and reads the drawn page in Chromium. The
reference is scripts/dashboard_reference.R on the same copy. Exit 1 on any
mismatch. Needs playwright; the receiver runs from python/.venv.

Only Översikt exists so far; a new tab adds its cells here.
"""

import argparse
import json
import subprocess
import sys
import tempfile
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


def show(page, **state):
    """Set the URL state and wait until the second chart has been drawn again."""
    hash_ = "&".join(f"{k}={v}" for k, v in {"tab": "overview", **state}.items())
    before = page.evaluate("window.__perf.length")
    if page.evaluate("location.hash.slice(1)") == hash_:
        return
    page.evaluate("h => { location.hash = h }", hash_)
    page.wait_for_function(
        "n => window.__perf.slice(n).some((e) => e.name === 'overview-mini_volume')", arg=before
    )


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
        total = len(cases) * len(sports) * len(CELLS)
        print(f"\n{total - failed} of {total} cells match; page errors: {errors or 'none'}")
        browser.close()
    return failed or len(errors)


if __name__ == "__main__":
    main()
