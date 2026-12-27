# Dashboard rebuild: precomputed JSON, FastAPI and a thin frontend

Designed and measured 2026-12-27. The decision to leave Shiny is taken; this document settles how. Baseline and survey: [app-serving-prior-art.md](app-serving-prior-art.md). Slice 1 is implemented; see the slice table. The product owner's decisions of 2026-12-27 are at the end.

## Summary

- R builds finished series over the whole history, one JSON file per sport plus a few shared ones. The browser clips them to the chosen dates and draws.
- The FastAPI receiver serves the files and a page of plain HTML, CSS and JavaScript, with no build step.
- Charts are drawn with ECharts, since they must be zoomable and pannable.
- A systemd path unit rebuilds the JSON when an import has written the caches, and a timer does so after midnight.
- Shiny stays in operation until every tab has parity.

## How to measure

```bash
# Size and build time (about 14 minutes; one minute with --skip=a). DIR holds cache/.
Rscript scripts/measure_dashboard_payload.R --data=DIR --out=OUT --libs
# Drawing time per chart library, on the JSON the first script wrote
.venv/bin/python scripts/measure_dashboard_render.py OUT
```

The numbers below are from an Apple M2 laptop and a copy of the server's caches of 2026-12-27: 15,991 sessions since 2004 and 4,942 days of health data. kB are 1000 bytes. Build times on the server are not measured.

## 1. What the app shows today

Global controls: date preset (all, 7d, 4w, 6w, 3m, 6m, ytd, 12m, 2y, 5y, or a custom range; default 6w) and sport (9 single sports and 5 buckets, 14 choices; default running). "Table" is the collapsed Data section under a chart. "Error" marks a panel that fails for some sports today, see the end of this section.

| Tab | Output | Fed by | Dates | Sport |
|---|---|---|---|---|
| Översikt | 5 KPI cards: readiness, week km, CTL, TSB, ACWR | `load_overview_metrics` | no, latest value | no, fixed scope |
| | Readiness, small chart | `load_overview_metrics` | yes | no |
| | Weekly volume, small chart | `summaries`, summed per week in the module | yes | no, running |
| | Ten latest runs (table) | `summaries` | no | no, running |
| | Trivia | `compute_fun_facts` | no | no |
| Träning | PMC, table | `fetch.plot.pmc`, `report_pmc` | yes | yes |
| | ACWR, table (error) | `fetch.plot.acwr`, `report_acwr` | yes | yes |
| | Monotony and strain, table | `fetch.plot.monotony`, `report_monotony` | yes | yes |
| | Change in median pace per week | `fetch.plot.pace_week_delta` | yes | yes |
| Utveckling | Current month across years, table | `plot_monthstatus`, `report_monthstatus` | no | yes |
| | Last month across years, table | `plot_monthlast`, `report_monthlast` | no | yes |
| | Current year, cumulative, table (error) | `fetch.plot.cumulative_km`, `report_yearstatus` | no | yes |
| | Whole years, table | `plot_yearstop`, `report_yearstop` | no | yes |
| | This month's sessions, table | `plot_runs_month`, `report_runs_year_month` | no | yes |
| | Pace per year, table | `fetch.plot.pace_year`, `report_yearstop` | no | yes |
| | Date period, table | `plot_datesum`, `report_datesum` | own picker and 6 buttons | yes |
| Sport-mix | Mix per period; period (3) and measure (3) | `plot_sport_mix` | yes | bucket, else all |
| | CTL per sport; check boxes | `plot_sport_ctl_overlay` | yes | bucket, else all |
| | Activity calendar | `plot_sport_calendar` | yes | bucket, else all |
| Hälsa | Readiness in four panels, table | `fetch.plot.readiness_score`, `report_readiness` | yes | no |
| | Resting HR, table | `fetch.plot.resting_hr`, `health_daily` | chart only | no |
| | HRV, table | `fetch.plot.hrv`, `health_daily` | chart only | no |
| | Sleep, table | `fetch.plot.sleep`, `get_readiness` | yes | no |
| | VO2max, table | `fetch.plot.vo2max`, `health_daily` | chart only | no |
| Prestation | EF, table | `fetch.plot.ef`, `report_ef` | yes | yes |
| | HRE, table | `fetch.plot.hre`, `report_hre` | yes | yes |
| | Decoupling, table | `fetch.plot.decoupling`, `report_decoupling` | yes | yes |
| | HR zones, table (error) | `fetch.plot.hr_zones`, `report_hr_zones` | yes | yes |
| | Recovery HR, table | `fetch.plot.recovery_hr`, `report_recovery_hr` | yes | yes |
| Löpprofil | Pace density per year | `fetch.plot.pace_year_ridges` | no | yes |
| | Share of km per pace tertile | `fetch.plot.pace_tertile_share` | no | yes |
| | Longest sessions per year (error) | `fetch.plot.longest_runs_year` | no | yes |
| | Season pattern in pace | `fetch.plot.season_pace` | no | yes |
| | Weekly km per year, heat map | `fetch.plot.heatmap_km` | no | yes |
| | Distance by pace and era | `fetch.plot.distance_pace_era` | no | yes |
| Tävling | Weekly plan and prose | `compute_taper_plan`, `render_taper_plan_prose` | race date, distance, taper weeks | no |
| | Race readiness and prose | `compute_race_readiness` | race date, taper weeks | no |
| Import | Upload a zip, preview, confirm | `traning_backfill` (runs the Python CLI) | no | no |

Outside the tabs: a click on a KPI card opens the matching chart, and a notice offers a reload when new data has been imported.

Which rows a date range includes depends on the column: daily rows include the end date, sessions exclude it. The rule is in [filter-consistency.md](filter-consistency.md) and must be carried over exactly.

### Panels that fail today

The measurement rendered every combination of preset and sport, and 189 of 2,028 renders failed. The app then shows an R error in English in place of the chart.

| Panel | Failures | When | Cause |
|---|---|---|---|
| HR zones | 110 | every sport but running, endurance and all | no zone data; `paste0(character(0), "-01")` gives `"-01"`, which is not a date |
| ACWR | 69 | no ACWR value in the window | the date axis gets an empty range |
| Longest sessions | 5 | no year has five sessions | columns `k3` to `k5` are missing |
| Current year | 5 | no session this year | the end label has no row |

These are bugs in `R/plot*.R` that also reach the CLI and Vayu. They should be fixed there regardless of this rebuild. In the new page an empty selection says so in Swedish.

## 2. Measurements

### Where the work is done

- **a**: every panel is rendered in R for every preset and sport, in the form tRanat sends today (plotly JSON, or PNG for static panels).
- **b**: raw rows, one per session and one per day, and the browser computes everything.
- **c**: R computes finished series over the whole history, and the browser clips them.

| | a | b | c |
|---|---|---|---|
| Files | 2,028 | 2 | 35 |
| Uncompressed, kB | 81,060 | 2,019 | 15,913 |
| Gzip, kB | 48,710 | 374 | 3,578 |
| Build in R, s | 747 | 0.8 | 27 |
| Custom date range | no | yes | yes |
| Metrics implemented in | R | JavaScript | R |

Loading the caches (2 to 6 s) and decoupling for all sports (11 s, needed in every alternative) come on top. Alternative a excludes the tables, the two small overview charts, and all but one selection of the CTL check boxes. In c, 16 of the 27 s are the full-history tabs, where the script goes through ggplot to get at the data; computing the data directly should be faster, but that is not measured.

A first visit to Översikt would be about 220 kB for data and chart library, plus the page's own code, against 1,510 kB today. What one tab needs in c, gzip:

| Tab | File | Running, kB | Largest choice, kB |
|---|---|---|---|
| Översikt | `overview.json` | 59 | 59 |
| Träning, Prestation, Date period | `sport/<sport>.json` | 404 | 576 (all) |
| Utveckling, Löpprofil | `profile/<sport>.json` | 54 | 54 |
| Sport-mix | `mix/<bucket>.json` | 246 (all) | 246 |
| Hälsa | `health.json` | 331 | 331 |

### Chart libraries

The test draws the PMC card (two lines, bars coloured by zone, load bars, in three panels) for six weeks and for the whole history of about 8,000 days. Median of seven runs, milliseconds until painted. "Slow" throttles the processor four times, a stand-in for a phone.

| Library | Gzip, kB | 6 weeks | All | 6 weeks, slow | All, slow |
|---|---|---|---|---|---|
| uPlot 1.6.32 | 22 | 17 | 17 | 13 | 66 |
| Observable Plot 0.6.19 with d3 7.9.2 | 162 | 17 | 80 | 11 | 327 |
| ECharts 6.1.0, full | 369 | 17 | 106 | 19 | 439 |
| plotly.js cartesian 4.4.0 | 473 | 18 | 771 | 36 | 3,211 |

Chart.js 4.6.4 (77 kB) and the full plotly.js (1,446 kB) were only weighed. Fetching and parsing the 1.4 MB running file took 8 ms locally and 23 ms throttled, without network time.

## 3. Alternatives

### Where filtering happens: c

- **a** is ruled out by the numbers: over 12 minutes of R after each import on a laptop, and no custom range.
- **b** is smallest, but TRIMP, CTL/ATL, ACWR, readiness and background load would exist in both R and JavaScript. The two would drift apart; that has already happened once between Shiny and Vayu, when each enriched the same cache in its own way.
- **c** keeps every metric in R. A tab costs one file of 54 to 576 kB, fetched once, and a new date range costs no network request at all.

Three things do depend on the window and must be done in the browser:

1. Grouping by week or month: sleep, HR zones, sport mix, weekly volume, pace change and date period. These are sums, means and medians per period, with the same limits on span as in R.
2. Trend lines. R fits loess to the visible window. A direct loess is about 25 lines of JavaScript. Compared with R's default, which interpolates, the direct formula differed by at most 2.6 % of the y range for resting HR and 0.7 % for EF.
3. Date limits, as above. R sends each session's local date as text, so the browser never converts time zones.

One intentional difference: today the 7-day HRV baseline starts over at the left edge of the window. With the series computed over the whole history, the first days get a correct baseline.

### Chart library: ECharts

| | For | Against |
|---|---|---|
| Observable Plot | Closest to ggplot, so panels translate almost layer by layer: bands, ribbons, heat map cells, densities, log axis. Hover built in. | No zoom. SVG gets slower with many marks. Still 0.x, and the same company's Observable Framework has lost its maintenance. |
| ECharts | Zoom and linked axes built in, canvas, Apache project, active. | Twice the size without a build step. Option objects are further from ggplot, so each panel is more code. |
| uPlot | Smallest and fastest. | Time series only: heat maps, densities and stacked areas would be our own drawing code. One release in 24 months. |
| plotly.js partial | Same look and zoom as today. | Slowest by far on the full history, and largest. |

Zoom and pan are required, which rules out Observable Plot. ECharts is vendored as one local file in `app/dashboard/vendor/` (no CDN; the page must work on the tailnet without internet). Its ES modules need a bundler, so the choice without a build step is between the prebuilt files. Slices 1 and 2 used `echarts.common.min.js`; slice 5 replaced it with the full `echarts.min.js` 6.1.0 (1.1 MB, 369 kB gzip) for the custom series of the heat map and the distance and pace bins, with an exclude for that one path in the `check-added-large-files` hook. "All" on a phone is the weak spot: four cards at about 0.4 s each. Cards are therefore drawn one at a time, first card first, and if that is not enough, bars narrower than a pixel are merged.

### Frontend: plain files

One `index.html`, one stylesheet and a few ES modules in `app/dashboard/`, served as they are. Nine tabs, two selectors and 32 charts need no component framework, and a build step would add Node to a server that has only R and Python. Tables are `<table>`, collapsed sections `<details>`, date pickers `<input type="date">`; the last also removes the Swedish calendar workaround. Tab, dates and sport live in the URL hash, so views can be bookmarked and the back button works. Libraries are vendored in the repository with their licences, never loaded from a CDN.

After Översikt is drawn, the page fetches the files for the other tabs in idle time, about 1.0 MB. A later click then needs no network.

### Colours: `traning_palette` stays the only source

The build writes `theme.css` from the existing `traning_css_root()` and puts the whole `traning_palette` in `meta.json`. CSS uses the variables and chart code reads the palette. No hex values are written in JavaScript.

### Building the JSON

`build_dashboard()` in a new `R/dashboard.R`, run as `Rscript inst/cli.R --dashboard`, writes to `$TRANING_DATA/cache/dashboard/`, which is already outside git.

**When.** Three options:

| | For | Against |
|---|---|---|
| Inside `cli.R --import` | Same place as the overview cache | Misses health pushes, which import through `inst/notify_helper.R`. Delays notifications by the build time. |
| From the receiver after import | Notifications go first | Misses the Garmin timer and manual imports |
| systemd path unit on `summaries.RData` and `health_daily.RData` | Covers every import path without touching import code. Runs apart from notifications. | Two unit files. Only on the server; on the laptop the command is run by hand. |

The path unit is recommended, plus a timer at 00:05, since CTL, ATL, TSB and "this month" change with the date even without new data. The build notes the caches' modification times before loading and starts over if they have changed when it is done, at most three times, so an import during a build is not lost. That the unit reacts to the rename in `save_atomic()` must be confirmed on the server in slice 1.

This also closes a gap in today's app: a health push does not renew `overview.RData`, so the next visitor waits for the recalculation (1.8 s on the laptop). The build renews it.

**Atomic writes.** `save_atomic()` only handles `save()`. Its write-and-rename part moves to an internal helper that both it and the JSON writer use. Each file is replaced whole, and `meta.json`, with build time and source times, is written last. The page asks for `meta.json` every minute and offers a reload when it has changed, as today. A page load in the middle of a build can mix two builds for a few seconds; the notice then follows.

**Cost.** Everything is rebuilt each time, about 40 s on the laptop with loading and decoupling. Heavy R work does not belong on the server, with a limit of about a minute, so the time is measured there in every slice. The first reduction is to cache decoupling per sport, which `load_decoupling()` supports through `cache_path`; the second is to compute the full-history data without ggplot.

### Serving

The receiver mounts two static directories, `/app` for the page and `/app/data` for the JSON. Compression comes from Starlette's `GZipMiddleware`, and conditional requests from `StaticFiles`. `Cache-Control: no-cache` must be set explicitly, otherwise browsers may show old data without asking. No new Python dependency is needed. Reading files does not wait for imports.

### Tävling and Import

- **Tävling**: `GET /app/api/race` with date, distance and weeks calls `compute_taper_plan` and `compute_race_readiness` through the existing `r_bridge.py`, where both functions are already registered. The receiver gets its own warm R process, since Vayu's lives in another service. In a one-off test on the laptop the first call took 1.9 s, later calls 0.01 s for the plan and 0.27 s for readiness. The page calls when the tab opens and shows a waiting state. The prose for the plan is rendered by a separate R function that the bridge does not expose; it needs one new registration.
- **Import**: the tab is dropped; `traning backfill` does the same from the terminal.

### Access

Today the app answers at `traning.niemi.cc` through Caddy. From the tailnet it returns the page; a request to the public address returned an empty 200 response (tested from the home network, so not proof of how it looks from outside). There is no login.

The new page holds the whole health history in a few files, so the same boundary matters more. The proposal is to keep it: Caddy forwards only `/app/*` to the receiver, for tailnet clients only. `/v1/*` keeps its API key and is not published under that name. The page gets no API key, because a key in the page is no secret. `POST` requests are accepted only with `Sec-Fetch-Site: same-origin`, so that another web page cannot trigger them. The Caddy change is made in the infrastructure repository.

One difference from Shiny, which listens on loopback: the receiver listens on the Tailscale address, so any device on the tailnet can also reach `/app` directly on port 8421.

## 4. Recommendation and slices

Alternative c, ECharts, plain files, a path unit with a midnight timer, and the existing receiver and R bridge.

Every slice ends the same way:

- **Parity.** `scripts/check_dashboard_parity.py`, built in slice 1, compares the rows the page shows with `report_*()` for every preset and sport, on the same caches. All cells must match, apart from differences listed in this document. Trend lines may differ by 3 % of the y range. Charts without a table are compared as screenshots next to Shiny.
- **Time.** `measure_app_perf.py` is run before and after against Shiny and the new page, locally and over Tailscale. It waits for `window.__perf`, which the new page fills in itself, so the same script measures both; it needs a `--app` option for selectors and start command. Target: a tab drawn in 0.3 s locally with files already fetched, against 0.7 to 3.4 s today.
- **Build.** Time and size from `cli.R --dashboard`, on the laptop and on the server.

| Slice | Builds | Parity shown by |
|---|---|---|
| 1. Översikt (built) | `build_dashboard()` with `overview.json`, `meta.json` and `theme.css`; the atomic helper; path unit and timer; the mounts in the receiver; page shell with tabs, dates, sport and reload notice; KPI cards, two charts, runs, trivia; both check scripts. Other tabs link to Shiny. | KPI values, weekly sums and the run list against R; empty selections |
| 2. Träning (built) | `sport/<sport>.json` with daily series; table component; PMC, ACWR, monotony, pace change | 4 panels, 10 presets, 14 sports |
| 3. Hälsa (built) | `health.json`; today's form; loess; device-change lines | 5 panels, 10 presets; loess against R |
| 4. Prestation (built) | `perf/<sport>.json` with the rows of `report_*()`; decoupling cached per sport | 5 panels, 10 presets, 14 sports |
| 5. Utveckling, Löpprofil (built, before 3 and 4) | `profile/<sport>.json`, computed without ggplot | 13 panels, 14 sports; date period with the 6 buttons |
| 6. Sport-mix (built) | `mix/<bucket>.json` | 3 panels, 10 presets, 5 buckets, all periods and measures |
| 7. Tävling (built) | `/app/race` through the warm R bridge; no Shiny links left | Same input to R and to the endpoint |
| 8. Shutdown | Remove `app/tRanat`, its service, the Shiny helpers and packages nothing else uses; update CLAUDE.md, `filter-consistency.md` and the pipeline guide | Nothing left refers to Shiny |

### Status

Slices 1 to 7 are built. Measured on the laptop with slice 2: `--dashboard` takes about 4 s in R after an import (5 s wall clock), of which the 14 sport files take 2.3 s (mostly TRIMP, which ACWR and PMC each compute) and the rest is loading and the overview metrics. The data is 6.6 MB, 14 sport files of 0.2 to 1.1 MB (running 0.9 MB, 0.2 MB gzipped), more than the 3.6 MB estimated for one file. The Träning tab is drawn in 0.33 s including the fetch of its file, against 1.2 s (first session) and 0.7 s (cached) in Shiny; a preset change takes 0.1 s, "all" 0.5 to 0.7 s. Parity: every cell of both tabs matches for 14 windows and 14 sports. The build time on the server is not measured yet.

Slice 5, measured on the laptop: `--dashboard` takes about 12 s in R for all built tabs (14 s wall clock), of which the sport files are about half and the profile files a third; the server limit is a minute and is not measured yet. If it is too slow there, the sports can be built in parallel. The data is 8.8 MB; a tab change fetches at most 278 kB gzip (`sport/all.json`), and `profile/running.json` is 101 kB. A first visit is 455 kB on the wire, of which ECharts is 369 kB. Utveckling is drawn in 0.19 s and Löpprofil in 0.16 s, against 1.3 to 1.7 s and 1.7 to 2.0 s in Shiny.

Slices 3 and 4, measured on the laptop while other jobs loaded it heavily (load average 130 to 300 on 8 cores), so compare the columns, not the seconds with those above: Hälsa is drawn in 0.37 s and Prestation in 0.20 s for 12 months (0.96 and 0.52 s for "all"), against 3.6 and 2.7 s in Shiny. `health.json` is 216 kB and `perf/running.json` 89 kB gzip. `--dashboard` took 58 s with warm caches and 62 s when the decoupling caches were built, of which Hälsa is about 5 s and Prestation 14 s; the server limit of a minute has not been measured there and may not hold.

Slices 6 and 7, measured on the laptop at a load average of 250 to 750: Sport-mix is drawn in 0.42 s and Tävling in 0.66 s for 12 months, against 2.0 and 0.76 s in Shiny. `mix/all.json` is 177 kB gzip and `mix/endurance.json` 161 kB, the other three under 17 kB. A race request takes about 1 s once the R bridge is warm and about 11 s when it has to start R, on this loaded machine.

The whole build takes 15 s of CPU (user and system) and 22 s wall clock with warm decoupling caches: overview metrics 1.6 s CPU, Hälsa 1.3, the sport files 3.1, the profile files 2.0, reading `myruns` 1.3, Prestation 2.7, Sport-mix 2.6. `get_hr_rest()` compared the whole resting heart rate series for every date, the largest repeated work in `compute_trimp()`, which ACWR, PMC and the CTL lines all call; it now looks the window up, with identical results. The server limit of a minute is still not measured there.

### Same number, same verdict: Sport-mix and Tävling

| Number or label | Also shown on | Same selection |
|---|---|---|
| Distance per period and sport | Utveckling (months, years), Översikt (weekly running km) | The same sessions, except that Sport-mix ends the day before the period's last day |
| CTL, one line per sport | Träning (PMC) | Same for Löpning and Cykling and the other sports without background activity. Gång and Totalt count logged sessions only, while Träning adds everyday walking and reads higher; a note on the tab says so |
| TRIMP and duration per period | Nowhere else | The maximum heart rate is taken per sport group, as in Shiny |
| Activity calendar | Nowhere else | All sports of the chosen group |
| Tävling: CTL and TSB | Träning with Alla sporter | Same function and data, background activity included |
| Tävling: HRV and resting heart rate, 7 against 28 days | Hälsa | Other windows and another verdict than the Hälsa zones |
| Tävling: Klar, Tveksam, Inte klar | Nowhere else | A score for a race date, not the Dagsform of Hälsa. It can read Klar while the plan says that there is no running to plan from, in Shiny as here |

### Differences from Shiny

- The PMC chart takes its TSB bands and their names from `.tsb_band()`, as the KPI card and the notifications do: four bands, against the five zones and other names of `fetch.plot.pmc`.
- The ACWR zones are labelled background bands; the line is not coloured by zone. Their words are those of the notification line (mindre än, som, mer än, klart mer än vanligt), not Shiny's Underbelastning, Optimalt, Varning and Överbelastning, which are injury thresholds not validated for recreational running. A line under the chart says so.
- The CTL, TSB and ACWR cards say that they cover all sports and open the Träning tab with that sport choice, so that card and chart show the same number. The chart titles name the sport and, for ACWR, the unit.
- A window without data says so in place of the chart, also where Shiny draws empty axes or an R error.
- Utveckling and Löpprofil hide the period choice, which Shiny shows there and ignores.
- Cumulative km counts every session in seven-day steps from 1 January, so that the current year ends at the total of the table under it; Shiny counts ISO weeks of sessions over 0.5 km and 5 minutes.
- The heat map counts every session per ISO week and year, the same number as the week's bar on Översikt; Shiny filters short sessions and pairs ISO week with calendar year. Datumperiod labels its weeks by ISO year for the same reason.
- "Mest km-år" and the colour of the pace densities use the year totals of the table; the pace milestones are written as m:ss, and "Denna månad" lists date, pace and columns as Översikt does.
- "Längsta pass" in the pace chart is the longest of all sessions, as in "Längsta pass per år"; Shiny takes it among sessions of 2:30–10:00 min/km, which for cycling gives another number under the same name.
- The longest session is in the distance and pace bins; in Shiny rounding drops it. Panels that fail in Shiny for some sports show what there is.
- "Km/dag" is headed "Km/dag, snitt" (on Träning "Km/dag" is that day's distance) and "Km, med", a mean, "Km, medel".
- Tables have 15 rows a page as in Shiny but cannot be sorted by column, and numbers have a decimal comma.
- Hälsa opens with today's form: the header and the "Drar ner" and "OK" lines of the morning notification and `get_form`, built by the same functions, without the lines about training and alcohol. A note says that training balance (TSB) and the load ratio (ACWR) compare different windows and may disagree.
- HRV is drawn as two series, SDNN and RMSSD, each with its own zone, never joined; nights without a zone of their own are shaded and called "bedöms inte", also in the readiness and HRV tables.
- All tables on Hälsa follow the chosen period; in Shiny only the readiness and sleep tables do. The VO2max table includes Garmin and names the source, and the sleep table leaves out days without sleep.
- Prestation has its own file per sport, not series in the sport file, so that Träning does not fetch them. Each sport has its own decoupling cache, `cache/decoupling_<sport>.RData`, so a build only computes new sessions; Shiny recomputes a sport other than running for each session of the app.
- As the Prestation tables of Shiny, a period ends before its last day, while Hälsa and Träning include it: a session run today is shown with "Allt" but not with "7 dagar". The recovery chart draws average heart rate on a right axis of its own instead of rescaled onto the left one.
- The trend lines are R's loess with `surface = "direct"`, the fit itself; ggplot2 draws an interpolation of it, which can differ by some units where the span is small.
- Sport-mix and Tävling use the functions of the Shiny tabs. A plain sport choice shows all sports on Sport-mix, and the page says so. The period ends before its last day, as in Shiny.
- On Sport-mix the rest days of the calendar are named "Vila" and the sports have one colour in all three charts.
- Tävling takes the race day, 1 to 200 km and 1 to 4 taper weeks; the receiver refuses anything else in Swedish and accepts a decimal comma. The race day may be at most two years ahead.

Slice 1 is the smallest that proves the whole chain, from import to a painted chart. Custom date ranges are tested with at least one range per panel, including an empty one. `measure_dashboard_payload.R` and `measure_dashboard_render.py` can be removed in slice 8, when the real build has replaced what they imitate.

### Settled by the numbers

- Filtering in the browser on series that R has finished (c).
- Neither plotly.js nor pre-rendered panels.
- No frontend framework and no build step.
- One file per sport, not one for everything (3.6 MB) and not one per panel.

### Decisions by the product owner, 2026-12-27

1. Charts must be zoomable and pannable: ECharts, not Observable Plot.
2. Access as today: any device on the tailnet, no login.
3. The Import tab is dropped. Slice 7 is Tävling only.
4. Shiny is shut down as soon as the last tab has parity, without a waiting period.
