#!/usr/bin/env python3
"""Measure how fast the tRanat Shiny app is, seen from a real browser.

Local run (starts its own app on a copy of $TRANING_DATA/cache):

    .venv/bin/python scripts/measure_app_perf.py --preset 12m

Against a running app (read-only, nothing is started or restarted):

    .venv/bin/python scripts/measure_app_perf.py --url https://host/

--app dashboard measures the page in app/dashboard instead, served by the
receiver (python/.venv); with --url, give the address of /app/. The dashboard
is built from the data copy before the first run. It notes its own draw times
in window.__perf, under the same output names as tRanat.

Needs `pip install playwright && playwright install chromium`. Times are
seconds. "session 1" is the first session of a fresh R process (empty
bindCache), "session 2" the next one. A tab time runs from the click to the
last output of that tab drawn in the browser. Per-function server timings:
scripts/measure_app_perf.R.
"""

import argparse
import json
import os
import shutil
import statistics
import subprocess
import tempfile
import time
import urllib.request
from collections import defaultdict
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
TABS = [
    "Träning",
    "Utveckling",
    "Sport-mix",
    "Hälsa",
    "Prestation",
    "Löpprofil",
    "Tävling",
    "Import",
]
QUIET_MS = 1500
TIMEOUT_MS = 180_000

# Records when each output is actually drawn (rAF after Shiny's value event).
HOOK = """
window.__perf = [];
document.addEventListener('DOMContentLoaded', () => {
  window.jQuery(document).on('shiny:value shiny:error', (e) => {
    const name = e.name || e.target.id;
    // req() raises a silent error (empty message); only report real ones.
    const error = e.type === 'shiny:error' && !!(e.error && e.error.message);
    setTimeout(() => requestAnimationFrame(() =>
      window.__perf.push({name, error, t: performance.now()})), 0);
  });
});
"""

SETTLED = """([since, quiet]) => {
  // Right after a reload the dashboard has not created the list yet.
  if (!window.__perf?.length) return false;
  const last = window.__perf[window.__perf.length - 1].t;
  return !document.documentElement.classList.contains('shiny-busy')
    && ![...document.querySelectorAll('.recalculating')].some(e => e.offsetParent)
    && performance.now() - Math.max(last, since) > quiet;
}"""


class Results:
    def __init__(self):
        self.rows = defaultdict(list)

    def add(self, group, name, value):
        self.rows[(group, name)].append(value)

    def print(self):
        print(f"\n{'group':<22} {'measure':<44} {'n':>2} {'median':>9} {'min':>9} {'max':>9}")
        for (group, name), v in self.rows.items():
            print(
                f"{group:<22} {name:<44} {len(v):>2} {statistics.median(v):>9.2f} "
                f"{min(v):>9.2f} {max(v):>9.2f}"
            )


def wait_settled(page, since):
    page.wait_for_function(SETTLED, arg=[since, QUIET_MS], timeout=TIMEOUT_MS, polling=100)


def record_outputs(res, group, label, events, since):
    """Per-output rows (--outputs): last time each output was drawn."""
    last = {e["name"]: e for e in events}
    for name, e in last.items():
        suffix = " ERROR" if e["error"] else ""
        res.add(f"  {group}", f"{label}: {name}{suffix} (s)", (e["t"] - since) / 1000)


def step(page, res, group, label, action, ws, opts):
    """Run one user action and record time to last drawn output."""
    since = page.evaluate("performance.now()")
    first = page.evaluate("window.__perf.length")
    ws_before = ws[0]
    action()
    if label == "tab race":  # R may work longer than the quiet period before anything is drawn.
        page.wait_for_function(
            "n => window.__perf.slice(n).some(p => p.name === 'race-results')",
            arg=first,
            timeout=TIMEOUT_MS,
        )
    wait_settled(page, since)
    events = page.evaluate("n => window.__perf.slice(n)", first)
    res.add(group, f"{label}: all outputs (s)", (events[-1]["t"] - since) / 1000 if events else 0)
    res.add(group, f"{label}: websocket received (kB)", (ws[0] - ws_before) / 1024)
    errors = [e["name"] for e in events if e["error"]]
    if errors:
        print(f"  output errors after {label}: {errors}")
    if opts.outputs:
        record_outputs(res, group, label, events, since)
    if opts.screenshots:
        page.screenshot(path=f"{opts.screenshots}/{group}_{label}.png", full_page=True)


# What differs between the two apps: how to see that the first card is there
# how to pick a date preset and which other tabs to open.
APPS = {
    "shiny": {
        "path": "/",
        "ready": "#overview-vb_readiness .bslib-value-box",
        "preset": "v => document.getElementById('dates-preset').selectize.setValue(v)",
        "tabs": TABS,
        "tab_link": '#main_nav a[data-value="{}"]',
    },
    "dashboard": {
        "path": "/app/",
        "ready": "#overview-vb_readiness",
        "preset": "v => { const e = document.getElementById('preset'); e.value = v;"
        " e.dispatchEvent(new Event('change')) }",
        "tabs": ["training", "progress", "mix", "health", "performance", "profile", "race"],
        "tab_link": '#tabs a[data-tab="{}"]',
    },
}


def session(browser, url, res, group, opts):
    app = APPS[opts.app]
    context = browser.new_context(viewport={"width": 1440, "height": 900})
    if opts.app == "shiny":
        context.add_init_script(HOOK)
    page = context.new_page()
    ws = [0]
    responses = []
    page.on(
        "websocket", lambda s: s.on("framereceived", lambda f: ws.__setitem__(0, ws[0] + len(f)))
    )
    page.on("response", responses.append)

    page.goto(url, wait_until="commit")
    page.wait_for_selector(app["ready"], timeout=TIMEOUT_MS)
    wait_settled(page, 0)
    events = page.evaluate("window.__perf")
    kpi = next(e["t"] for e in events if e["name"].startswith("overview-vb_"))
    res.add(group, "load: first KPI card (s)", kpi / 1000)
    res.add(group, "load: all overview outputs (s)", events[-1]["t"] / 1000)
    if opts.outputs:
        record_outputs(res, group, "load", events, 0)
    res.add(group, "load: websocket received (kB)", ws[0] / 1024)

    wire = decoded = 0
    by_type = defaultdict(int)
    for r in responses:
        try:
            size = len(r.body())
            wire += r.request.sizes()["responseBodySize"]
        except Exception:  # redirects and websocket upgrades have no body
            continue
        decoded += size
        by_type[r.request.resource_type] += size
    res.add(group, "load: HTTP on the wire (kB)", wire / 1024)
    res.add(group, "load: HTTP decoded (kB)", decoded / 1024)
    for kind, size in sorted(by_type.items()):
        res.add(group, f"load: {kind} decoded (kB)", size / 1024)

    if opts.preset:
        step(
            page,
            res,
            group,
            f"preset {opts.preset}",
            lambda: page.evaluate(app["preset"], opts.preset),
            ws,
            opts,
        )
    for tab in app["tabs"]:
        link = page.locator(app["tab_link"].format(tab))
        step(page, res, group, f"tab {tab}", link.click, ws, opts)

    # Same browser again: what a returning visitor pays with a warm HTTP cache.
    del responses[:]
    page.reload(wait_until="commit")
    wait_settled(page, 0)
    events = page.evaluate("window.__perf")
    res.add(group, "reload: all overview outputs (s)", events[-1]["t"] / 1000)
    wire = 0
    for r in responses:
        try:
            r.body()
            wire += r.request.sizes()["responseBodySize"]
        except Exception:
            continue
    res.add(group, "reload: HTTP on the wire (kB)", wire / 1024)
    context.close()


def data_copy(tmp, source=None):
    """Copy the R caches and the device log so the app never touches the real data directory."""
    source = source or os.environ.get("TRANING_DATA")
    if not source:
        for line in (ROOT / ".Renviron").read_text().splitlines():
            if line.startswith("TRANING_DATA="):
                source = line.split("=", 1)[1].strip().strip("\"'")
    if not source:
        raise SystemExit("TRANING_DATA is not set and not in .Renviron")
    (tmp / "cache").mkdir()
    for f in (Path(source) / "cache").iterdir():
        if f.suffix in (".RData", ".json"):
            shutil.copy2(f, tmp / "cache" / f.name)
    devices = Path(source) / "kristian" / "devices.csv"
    if devices.exists():
        (tmp / "kristian").mkdir()
        shutil.copy2(devices, tmp / "kristian" / devices.name)
    return tmp


def r_env(tmp, data_dir):
    # R lets .Renviron override the environment, so point it at our own file.
    renviron = tmp / "Renviron"
    renviron.write_text(f"TRANING_DATA={data_dir}\n")
    return {
        **os.environ,
        "R_ENVIRON_USER": str(renviron),
        "TRANING_DATA": str(data_dir),
        # The receiver's R bridge must run this checkout, not an installed package.
        "TRANING_BRIDGE_LOADER": "load_all",
    }


def start_app(env, port, log, app="shiny"):
    command = ["Rscript", "-e", f"shiny::runApp('app/tRanat', host='127.0.0.1', port={port})"]
    if app == "dashboard":
        command = ["python/.venv/bin/traning", "serve", "--host", "127.0.0.1", "--port", str(port)]
    start = time.monotonic()
    proc = subprocess.Popen(
        command,
        cwd=ROOT,
        env=env,
        stdout=log,
        stderr=log,
    )
    while time.monotonic() - start < TIMEOUT_MS / 1000:
        if proc.poll() is not None:
            raise SystemExit(f"app exited, see {log.name}")
        try:
            url = f"http://127.0.0.1:{port}{APPS[app]['path']}"
            with urllib.request.urlopen(url, timeout=60):
                return proc, time.monotonic() - start
        except OSError:
            time.sleep(0.1)
    proc.kill()
    raise SystemExit(f"no HTTP 200 within the timeout, see {log.name}")


def stop(proc):
    proc.terminate()
    try:
        proc.wait(timeout=20)
    except subprocess.TimeoutExpired:
        proc.kill()


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--app", choices=APPS, default="shiny")
    ap.add_argument("--url", help="measure an already running app instead of starting one")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--port", type=int, default=8499)
    ap.add_argument("--preset", help="date preset to select after load, e.g. 12m")
    ap.add_argument("--data-dir", help="data directory to use as is (default: temporary copy)")
    ap.add_argument("--json", help="also write raw values to this file")
    ap.add_argument("--outputs", action="store_true", help="also list every output")
    ap.add_argument("--screenshots", help="directory for one screenshot per step")
    ap.add_argument("--log", help="app log file (default: discarded)")
    args = ap.parse_args()
    if args.port == 8423 and not args.url:
        ap.error("port 8423 belongs to the live app")

    res = Results()
    with tempfile.TemporaryDirectory() as t, sync_playwright() as p:
        tmp = Path(t)
        browser = p.chromium.launch()
        if args.url:
            for i in range(args.runs):
                print(f"session {i + 1}/{args.runs}", flush=True)
                session(browser, args.url, res, "remote", args)
        else:
            data_dir = args.data_dir or data_copy(tmp)
            env = r_env(tmp, data_dir)
            if args.app == "dashboard":
                subprocess.run(
                    ["Rscript", "inst/cli.R", "--dashboard"], cwd=ROOT, env=env, check=True
                )
            with open(args.log or os.devnull, "w") as log:
                for i in range(args.runs):
                    print(f"process {i + 1}/{args.runs}", flush=True)
                    proc, cold = start_app(env, args.port, log, args.app)
                    try:
                        res.add("process", "cold start to HTTP 200 (s)", cold)
                        url = f"http://127.0.0.1:{args.port}{APPS[args.app]['path']}"
                        session(browser, url, res, "session 1", args)
                        session(browser, url, res, "session 2", args)
                    finally:
                        stop(proc)
        browser.close()
    res.print()
    if args.json:
        Path(args.json).write_text(
            json.dumps({" | ".join(k): v for k, v in res.rows.items()}, indent=1)
        )


if __name__ == "__main__":
    main()
