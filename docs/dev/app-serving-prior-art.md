# How to serve tRanat: measurements and prior art

Surveyed and measured 2026-12-27. This is a basis for a decision; nothing in the app was changed.

## How to measure

```bash
python3 -m venv .venv && .venv/bin/pip install playwright && .venv/bin/playwright install chromium   # once
.venv/bin/python scripts/measure_app_perf.py --preset 12m          # browser, local, on a copy of the caches
.venv/bin/python scripts/measure_app_perf.py --url https://HOST/   # browser, running app, read-only
Rscript scripts/measure_app_perf.R                                 # server side, per function
```

## Baseline

Medians of three runs, seconds. "Local" is an Apple M2 laptop with caches ending 2026-09 and preset 12m; "server" is the live app over Tailscale with its default preset (6 weeks), cache state unknown.

| Measure | Local, first session | Local, second session | Server |
|---|---|---|---|
| Process start to HTTP 200 | 3.0 | | not measured |
| Overview, overview cache current | 1.2 | 1.2 | 2.3 (1.9 on reload) |
| Overview, overview cache from an earlier day | 3.1 | 1.1 | |
| Tab Träning | 1.3 | 0.7 | 1.5 |
| Tab Utveckling | 1.3 | 1.3 | 2.2 |
| Tab Sport-mix | 1.5 | 1.5 | 1.2 |
| Tab Hälsa | 3.1 | 1.4 | 2.4 |
| Tab Prestation | 3.4 | 1.4 | 2.4 |
| Tab Löpprofil | 1.9 | 2.1 | 3.6 |
| Tab Tävling | 0.5 | 0.6 | 0.6 |

One earlier server run had maxima of 4.4 s (Hälsa) and 7.0 s (Prestation), probably the first session after a restart or an import.

Where the time goes:

- All outputs of a tab arrive in one flush, so nothing appears until the slowest and the last plot are done.
- Server-side R dominates. Largest single costs: overview metrics when the cache is not from today (1.8 s), the readiness plot (1.1 s build, 0.4 s render), `compute_decoupling` for non-running sports (1.1 s), `load_myruns` per session on Prestation (1.0 s), the sport-mix CTL overlay (0.9 s). Every other panel costs 0.05 to 0.6 s, but a tab has 4 to 7 of them.
- `bindCache` is applied to the reactive that builds the plot object, not to the render call, so `ggplotly()`, JSON serialisation and PNG drawing are repeated on every visit.
- `devtools::load_all` takes 1.2 s against 0.5 s for `library(traning)`. It is paid once per process, not per click.
- Transfer: a first visit to the server is 1.5 MB on the wire, about 1.1 MB of it the full `plotly.js` bundle; a reload is 44 kB. A tab sends 4 to 510 kB over the websocket.

## Options found

### Trim the existing Shiny app

- [`bindCache`](https://rstudio.github.io/shiny/reference/bindCache.html) also wraps `renderPlot` and `renderPlotly`, with an app-wide cache (200 MB by default) shared across sessions. Keys must include `data_version`, as today.
- Precompute at import what is now computed per session (overview metrics on date change, readiness, sport CTL).
- [`plotly::partial_bundle()`](https://rdrr.io/cran/plotly/man/partial_bundle.html): the cartesian bundle is 420 kB gzipped against 1083 kB for the full one (measured on 2.25.2 from cdn.plot.ly). Helps first visits only.
- [`ExtendedTask`](https://rstudio.github.io/shiny/reference/ExtendedTask.html) with [mirai](https://mirai.r-lib.org/articles/shiny.html) (both current: shiny 1.16.1, mirai 2.7.4, 2026) runs slow work outside the reactive flush, so fast cards can show first. It does not make the work shorter.
- [Shiny changelog](https://rstudio.github.io/shiny/news/index.html): OpenTelemetry tracing since 1.12, usable for measuring in production.
- Lighter interactive plots: [ggiraph](https://davidgohel.github.io/ggiraph/) (keeps ggplot code, SVG), [echarts4r](https://echarts4r.john-coene.com/) (ECharts 6, rewrite of plot code). Both released 2026-12.

### Static, pre-rendered at import

- [Quarto dashboards](https://quarto.org/docs/dashboards/) (quarto-cli 1.11, very active): ggplot and plotly cards rendered to plain files, which the existing FastAPI receiver could serve. [Interactivity](https://quarto.org/docs/dashboards/interactivity/index.html) needs either a Shiny server or client-side JavaScript.
- Home-grown variant: R writes `plotly_json` per panel at import and a small HTML page draws it with plotly.js. Keeps every R plot function that returns plotly; the static ggplot panels become PNG or are converted.

### In the browser: shinylive / webR

- [r-shinylive](https://posit-dev.github.io/r-shinylive/) 0.6.0 (2026-12-10) on [webR](https://docs.r-wasm.org/webr/latest/) 0.6.1. No server, but the browser downloads R, every package and the data; packages must exist as WebAssembly binaries. Nothing here suggests it would be faster for one user with a server available. It would also put all the health data in the browser. Not measured.

### Precomputed JSON and a thin frontend

- FastAPI (already running as the receiver) serves JSON written at import, or asks the warm R bridge that Vayu already uses; the frontend draws with plotly.js, [ECharts](https://github.com/apache/echarts) 6 or [uPlot](https://github.com/leeoniya/uPlot). Fastest and most work: every plot is rewritten in JavaScript.

### Dashboard-as-code frameworks

- [Evidence](https://docs.evidence.dev/) (active, commits 2026-12): SQL and Markdown to a static site. Our logic is R, so data would first be exported to tables. Releases of the core package have slowed (latest 2026-02).
- [Observable Framework](https://github.com/observablehq/framework): static site with data loaders in any language, including R. Last release 2026-03, last push 2026-05, and at least one [user has left for lack of maintenance](https://lucasbardella.com/blog/2026/observable-framework-to-astro/). Not recommended.

### Ready-made personal training dashboards

[Endurain](https://codeberg.org/endurain-project/endurain) (FastAPI, Garmin sync, active), [Open Wearables](https://github.com/the-momentum/open-wearables) (Garmin and Apple Health ingestion, 0.11, young) and [soma](https://github.com/drkostas/soma) (young, small). Judged from descriptions only: none replaces the analyses in this package (PMC, readiness, decoupling, the report set), so they are not candidates for replacing tRanat.

## Recommendation

Trim the Shiny app first, in this order, and measure after each step:

1. `bindCache` on every `renderPlot`/`renderPlotly` (one change in `mod_metric_panel` covers most panels). Takes away rebuild and render on repeat visits.
2. Keep the overview cache current when the date changes, and precompute readiness and the sport CTL at import.
3. Pre-load or precompute what Prestation needs so `myruns` is not read per session.
4. Partial plotly bundle and `library(traning)`: small gains, first visit and restart only.

Expectation, not measured: warm tabs well under 1 s, and first visits after an import mostly under 1.5 s. Trimming will not make the first view of a new date preset or sport instant, since each panel still renders in R. If that is the requirement, the next step is pre-rendered `plotly_json` or JSON plus a thin frontend. Cost and loss: the date presets (10 and a custom range) times sport choices (14) cannot all be pre-rendered cheaply (one combination is roughly 8 s of R on the laptop), so either the choices are restricted, filtering moves to JavaScript, or misses still go to R. The race planner and the zip import need a server in every variant.
