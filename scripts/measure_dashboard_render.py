#!/usr/bin/env python3
"""Measure how fast candidate chart libraries draw the dashboard's data.

First let measure_dashboard_payload.R write the JSON and fetch the libraries:

    Rscript scripts/measure_dashboard_payload.R --data=DIR --out=OUT --skip=a --libs
    .venv/bin/python scripts/measure_dashboard_render.py OUT

Each library draws the PMC card: CTL and ATL lines, TSB bars coloured by zone
and daily TRIMP bars, three stacked panels, once for the last six weeks and
once for the whole history (about 8000 days, the worst case). Times are
milliseconds from the call until the browser has painted, median of --runs.
"json" is fetch plus parse of the file behind the tab. "slow" throttles the
CPU four times, a stand-in for a phone.
"""

import argparse
import functools
import http.server
import statistics
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

LIBS = {
    "uPlot": ["uPlot.iife.min.js"],
    "Observable Plot": ["d3.min.js", "plot.umd.min.js"],
    "ECharts": ["echarts.min.js"],
    "plotly (cartesian)": ["plotly-cartesian.min.js"],
}

# Every draw function gets columns (x in ms, ctl, atl, tsb, trimp, colour).
PAGE = """
const W = 700, H = 160;
const painted = () => new Promise(r => requestAnimationFrame(() => setTimeout(r, 0)));
const box = () => { const e = document.createElement('div');
  e.style.width = W + 'px'; document.body.append(e); return e; };
const zone = v => v > 15 ? '#3498db' : v > 5 ? '#27ae60' : v > -10 ? '#95a5a6'
  : v > -20 ? '#f1c40f' : '#e74c3c';
const draw = {
  'uPlot': d => {
    const bars = uPlot.paths.bars({size: [1, 100]});
    const x = d.x.map(v => v / 1000);
    const panel = (data, series) => new uPlot(
      {width: W, height: H, series: [{}, ...series]}, [x, ...data], box());
    panel([d.ctl, d.atl], [{stroke: '#3498db'}, {stroke: '#e74c3c'}]);
    const zones = [...new Set(d.colour)];
    panel(zones.map(z => d.tsb.map((v, i) => d.colour[i] === z ? v : null)),
      zones.map(z => ({fill: z, stroke: z, paths: bars})));
    panel([d.trimp], [{fill: '#8d6e63', paths: bars}]);
  },
  'Observable Plot': d => {
    const base = {width: W, height: H, x: {type: 'utc'}};
    const day = i => new Date(d.x[i]), next = i => new Date(d.x[i] + 864e5);
    const n = d3.range(d.x.length);
    const panel = marks => box().append(Plot.plot({...base, marks}));
    panel([Plot.lineY(n, {x: day, y: i => d.ctl[i], stroke: '#3498db', tip: true}),
      Plot.lineY(n, {x: day, y: i => d.atl[i], stroke: '#e74c3c'})]);
    panel([Plot.rectY(n, {x1: day, x2: next, y: i => d.tsb[i], fill: i => d.colour[i]})]);
    panel([Plot.rectY(n, {x1: day, x2: next, y: i => d.trimp[i], fill: '#8d6e63'})]);
  },
  'ECharts': d => {
    const e = box(); e.style.height = 3 * H + 'px';
    const xy = v => v.map((y, i) => [d.x[i], y]);
    const at = i => ({xAxisIndex: i, yAxisIndex: i});
    echarts.init(e).setOption({
      animation: false, tooltip: {trigger: 'axis'},
      axisPointer: {link: [{xAxisIndex: 'all'}]},
      grid: [0, 1, 2].map(i => ({top: 10 + i * H, height: H - 40})),
      xAxis: [0, 1, 2].map(i => ({type: 'time', gridIndex: i})),
      yAxis: [0, 1, 2].map(i => ({type: 'value', gridIndex: i})),
      series: [
        {type: 'line', showSymbol: false, data: xy(d.ctl), color: '#3498db', ...at(0)},
        {type: 'line', showSymbol: false, data: xy(d.atl), color: '#e74c3c', ...at(0)},
        {type: 'bar', data: d.tsb.map((y, i) =>
          ({value: [d.x[i], y], itemStyle: {color: d.colour[i]}})), ...at(1)},
        {type: 'bar', data: xy(d.trimp), color: '#8d6e63', ...at(2)},
      ],
    });
  },
  'plotly (cartesian)': d => {
    const x = d.x.map(v => new Date(v));
    Plotly.newPlot(box(), [
      {x, y: d.ctl, mode: 'lines', type: 'scatter'},
      {x, y: d.atl, mode: 'lines', type: 'scatter'},
      {x, y: d.tsb, type: 'bar', marker: {color: d.colour}, yaxis: 'y2'},
      {x, y: d.trimp, type: 'bar', yaxis: 'y3'},
    ], {width: W, height: 3 * H, yaxis: {domain: [.7, 1]}, yaxis2: {domain: [.36, .64]},
      yaxis3: {domain: [0, .3]}});
  },
};
window.run = async (lib, days) => {
  let t = performance.now();
  const p = (await (await fetch('sport/running.json', {cache: 'no-store'})).json()).pmc;
  const json = performance.now() - t;
  const from = days ? p.date.length - days : 0;
  const cut = k => p[k].slice(from);
  const d = {x: cut('date').map(Date.parse), ctl: cut('ctl'), atl: cut('atl'),
    tsb: cut('tsb'), trimp: cut('daily_trimp')};
  d.colour = d.tsb.map(zone);
  document.body.replaceChildren();
  await painted();
  t = performance.now();
  draw[lib](d);
  await painted();
  const marks = document.querySelectorAll('canvas, svg').length;
  return {json, draw: performance.now() - t, marks};
};
"""


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_args):
        pass


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("out", type=Path, help="--out directory of measure_dashboard_payload.R")
    ap.add_argument("--runs", type=int, default=7)
    ap.add_argument("--screenshots", type=Path, help="directory for one image per library")
    args = ap.parse_args()

    handler = functools.partial(Quiet, directory=str(args.out))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_port}/sport/"

    print(f"{'library':<20} {'cpu':<5} {'json':>6} {'6 weeks':>8} {'all':>8}  (ms)")
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for lib, files in LIBS.items():
            page = browser.new_page()
            page.goto(url)
            page.set_content(f'<base href="{url[:-6]}"><body></body>')
            for f in files:
                page.add_script_tag(path=args.out / "lib" / f)
            page.add_script_tag(content=PAGE)
            cdp = page.context.new_cdp_session(page)
            for cpu, rate in (("full", 1), ("slow", 4)):
                cdp.send("Emulation.setCPUThrottlingRate", {"rate": rate})
                res = {}
                for days in (42, 0):
                    runs = [
                        page.evaluate("([l, d]) => run(l, d)", [lib, days])
                        for _ in range(args.runs)
                    ]
                    if not all(r["marks"] for r in runs):
                        raise SystemExit(f"{lib} drew nothing")
                    res[days] = runs
                json_ms = statistics.median(r["json"] for r in res[0])
                draw = [statistics.median(r["draw"] for r in res[d]) for d in (42, 0)]
                print(f"{lib:<20} {cpu:<5} {json_ms:>6.0f} {draw[0]:>8.0f} {draw[1]:>8.0f}")
            if args.screenshots:
                page.screenshot(path=args.screenshots / f"{files[-1]}.png", full_page=True)
            page.close()
        browser.close()
    server.shutdown()


if __name__ == "__main__":
    main()
