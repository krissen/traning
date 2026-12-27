#!/usr/bin/env Rscript
# Size and build time of the JSON behind a dashboard without Shiny, for three
# ways to split the work between R and the browser:
#   a  every panel rendered per date preset x sport, as tRanat sends it today
#      (plotly JSON, or a 1400x500 PNG for the static panels)
#   b  raw rows (one per session, one per day) that the browser aggregates
#   c  finished series over the whole history that the browser only clips
#
# Run from the repo root (reads the caches, never writes to them):
#   Rscript scripts/measure_dashboard_payload.R --data=DIR [--out=DIR]
#     [--skip=a] [--libs]
# --data  directory holding cache/ (default: TRANING_DATA)
# --out   keep the JSON files of b and c there; measure_dashboard_render.py
#         draws them
# --skip  leave out a (about ten minutes on a laptop)
# --libs  also download the candidate chart libraries and report their size
# kB are 1000 bytes. "gzip" compresses each file on its own, level 6.
# Load times in the browser: scripts/measure_app_perf.py.

args <- commandArgs(trailingOnly = TRUE)
arg <- function(name, default) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]*=", "", hit[[1]]) else default
}
# After startup, since .Renviron overrides the environment.
Sys.setenv(TRANING_DATA = arg("data", Sys.getenv("TRANING_DATA")))
out_dir <- arg("out", tempfile("dashboard-json-"))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

suppressMessages(devtools::load_all(".", quiet = TRUE))

direct_sports <- c(
  "running", "cycling", "walking", "swimming", "paddelsporter",
  "strength", "bordtennis", "badminton", "ovrigt"
)
buckets <- sport_bucket_names()
sports <- c(direct_sports, buckets)
today <- Sys.Date()
presets <- list(
  all = NULL, `7d` = today - 7, `4w` = today - 28, `6w` = today - 42,
  `3m` = today - 90, `6m` = today - 182,
  ytd = as.Date(format(today, "%Y-01-01")), `12m` = today - 365,
  `2y` = today - 730, `5y` = today - 1826
)

sizes <- list()
gz <- function(bytes) length(memCompress(bytes, "gzip"))
note <- function(alt, file, bytes, gzipped = gz(bytes)) {
  sizes[[length(sizes) + 1]] <<- data.frame(
    alt = alt, file = file, raw = length(bytes), gzip = gzipped
  )
}
write_json <- function(alt, file, x) {
  json <- jsonlite::toJSON(x,
    dataframe = "columns", digits = 3, na = "null", null = "null",
    auto_unbox = TRUE
  )
  path <- file.path(out_dir, file)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(json, path, useBytes = TRUE)
  note(alt, file, charToRaw(enc2utf8(json)))
}
seconds <- function(expr) system.time(expr)[["elapsed"]]
quiet <- function(expr) suppressWarnings(suppressMessages(expr))
pick <- function(df, cols) as.data.frame(df)[intersect(cols, names(df))]
mins <- function(x) as.numeric(x, units = "mins")

elapsed <- function() proc.time()[["elapsed"]]
start <- elapsed()
td <- quiet(load_traning_data())
load_s <- elapsed() - start
td_health <- td@health_daily
s <- as.data.frame(td@summaries)
cat(sprintf(
  "%d sessions, %d days of health data, %d presets, %d sports; caches loaded in %.1f s\n",
  nrow(s), length(unique(td_health$date)), length(presets), length(sports),
  load_s
))

# Decoupling needs the per-second tracks, so no alternative leaves it to the
# browser. The running result is cached at import; other sports are computed.
start <- elapsed()
decoupling <- quiet(lapply(stats::setNames(nm = sports), function(sp) {
  if (sp == "running") {
    return(td@decoupling_data)
  }
  compute_decoupling(td@summaries, td@myruns, sport = sp)
}))
decoupling_s <- elapsed() - start
td@myruns <- list()

# --- b: raw rows --------------------------------------------------------------
health_metrics <- c(
  "resting_heart_rate", "heart_rate_variability", "vo2_max",
  "sleep_totalSleep", "sleep_deep", "sleep_rem", "sleep_core", "sleep_awake",
  "walking_running_distance", "step_count", "apple_sleeping_wrist_temperature"
)
start <- elapsed()
daily <- td_health[td_health$metric %in% health_metrics, ]
daily <- stats::aggregate(value ~ date + metric, daily, mean)
quiet({
  zones <- grep("^garmin_hrTimeInZone", names(s), value = TRUE)
  raw <- data.frame(
    start = format(s$sessionStart, "%Y-%m-%dT%H:%M"), sport = s$sport,
    km = s$distance / 1000, min = mins(s$duration),
    moving = mins(s$durationMoving), pace = s$avgPaceMoving,
    hr = as.numeric(s$avgHeartRateMoving),
    s[c("garmin_maxHR", "garmin_vO2MaxValue", "garmin_recoveryHeartRate")],
    s[zones]
  )
  d <- decoupling$all
  raw$decoupling <- d$decoupling_pct[match(
    as.character(raw$start), format(d$sessionStart, "%Y-%m-%dT%H:%M")
  )]
  write_json("b", "raw/sessions.json", raw)
  write_json("b", "raw/days.json", tidyr::pivot_wider(daily,
    names_from = "metric", values_from = "value"
  ))
})
time_b <- elapsed() - start

# --- c: finished series -------------------------------------------------------
# One file per sport for the panels that follow the date range, one per sport
# for the full-history tabs, and shared files for the rest.
daily_series <- function(sp) {
  pmc <- compute_pmc(s, sport = sp, health_daily = td_health)
  acwr <- compute_acwr(s, sport = sp, health_daily = td_health)
  mono <- compute_monotony_strain(s, sport = sp)
  list(
    pmc = pick(pmc, c("date", "daily_trimp", "ctl", "atl", "tsb")),
    acwr = pick(acwr, c(
      "date", "daily_load", "weekly_load", "acwr", "acwr_uncoupled"
    )),
    monotony = pick(mono, c(
      "date", "daily_km", "weekly_km", "monotony", "strain"
    ))
  )
}
session_series <- function(sp) {
  runs <- filter_sport(s, sp)
  zone <- compute_zone_distribution(s, sport = sp)
  list(
    sessions = data.frame(
      date = as.Date(runs$sessionStart), km = runs$distance / 1000,
      min = mins(runs$durationMoving), pace = runs$avgPaceMoving,
      hr = as.numeric(runs$avgHeartRateMoving)
    ),
    ef = pick(compute_efficiency_factor(s, sport = sp), c(
      "sessionStart", "distance_km", "ef", "ef_rolling28"
    )),
    hre = pick(compute_hre(s, sport = sp), c(
      "sessionStart", "distance_km", "hre", "hre_rolling28"
    )),
    recovery = pick(compute_recovery_hr(s, sport = sp), c(
      "sessionStart", "distance_km", "avg_hr", "recovery_hr",
      "recovery_hr_rolling28"
    )),
    decoupling = pick(decoupling[[sp]], c(
      "sessionStart", "distance_km", "avg_pace", "avg_hr", "temperature",
      "decoupling_pct", "decoupling_rolling28", "capped"
    )),
    zones = pick(zone$per_activity, c(
      "sessionStart", "z1_sec", "z2_sec", "z3_sec", "total_sec"
    )),
    zones_monthly = tryCatch(
      compute_polarization_index(zone),
      error = function(e) NULL
    )
  )
}
# The data behind the ggplot layers is what the browser would draw.
layers <- function(plot_fn, sp) {
  built <- tryCatch(ggplot2::ggplot_build(plot_fn(s, sport = sp))$data,
    error = function(e) {
      cat("failed:", sp, conditionMessage(e), "\n")
      list()
    }
  )
  lapply(built, pick, cols = c(
    "x", "y", "xmin", "xmax", "ymin", "ymax", "height", "group", "PANEL",
    "fill", "label"
  ))
}
profile_series <- function(sp) {
  list(
    monthstatus = report_monthstatus(s, sport = sp),
    monthlast = report_monthlast(s, sport = sp),
    yearstatus = report_yearstatus(s, sport = sp),
    yearstop = report_yearstop(s, sport = sp),
    month_this = report_runs_year_month(s, sport = sp),
    cumulative = layers(fetch.plot.cumulative_km, sp),
    pace_year = layers(fetch.plot.pace_year, sp),
    ridges = layers(fetch.plot.pace_year_ridges, sp),
    tertiles = layers(fetch.plot.pace_tertile_share, sp),
    longest = layers(fetch.plot.longest_runs_year, sp),
    season = layers(fetch.plot.season_pace, sp),
    heatmap = layers(fetch.plot.heatmap_km, sp),
    era = layers(fetch.plot.distance_pace_era, sp)
  )
}
# TRIMP is scaled by the HRmax of the chosen population, hence one per bucket.
mix_series <- function(bucket) {
  scoped <- if (bucket == "all") s else filter_sport(s, bucket)
  metrics <- c("distance", "duration", "trimp")
  per_day <- lapply(stats::setNames(metrics, metrics), function(m) {
    pick(traning:::.sport_mix_data(scoped, "%Y-%m-%d",
      min_value = 0, metric = m
    ), c("period", "sport", "value"))
  })
  members <- names(utils::head(sort(table(scoped$sport), decreasing = TRUE), 12))
  ctl <- lapply(stats::setNames(nm = c(members, "all")), function(m) {
    compute_pmc(scoped, sport = m)$ctl
  })
  list(days = per_day, ctl = ctl)
}

start <- elapsed()
m <- quiet(load_overview_metrics(s, td_health, force = TRUE, read_only = TRUE))
metrics_s <- elapsed() - start
time_c <- c(
  overview = metrics_s + seconds(quiet({
    last <- function(df, col) utils::tail(df[!is.na(df[[col]]), ], 1)
    running <- filter_sport(s, "running")
    recent <- utils::head(running[order(running$sessionStart, decreasing = TRUE), ], 10)
    write_json("c", "overview.json", list(
      kpi = list(
        readiness = last(m$readiness, "readiness_score")[c(
          "date", "readiness_score", "readiness_status"
        )],
        weekly_km = last(m$volume_running, "weekly_km")$weekly_km,
        pmc = last(m$pmc, "ctl")[c("date", "ctl", "tsb")],
        acwr = last(m$acwr_all, "acwr")$acwr
      ),
      readiness = pick(m$readiness, c("date", "readiness_score")),
      running = data.frame(
        date = as.Date(running$sessionStart), km = running$distance / 1000
      ),
      recent = pick(recent, c(
        "sessionStart", "distance", "avgPaceMoving", "avgHeartRateMoving"
      )),
      facts = compute_fun_facts(s)
    ))
  })),
  health = seconds(quiet({
    garmin <- s[!is.na(s$garmin_vO2MaxValue), ]
    write_json("c", "health.json", list(
      readiness = m$readiness,
      days = tidyr::pivot_wider(daily,
        names_from = "metric", values_from = "value"
      ),
      vo2max_garmin = data.frame(
        date = as.Date(garmin$sessionStart), value = garmin$garmin_vO2MaxValue
      )
    ))
  })),
  `sport (14 files)` = seconds(quiet(for (sp in sports) {
    write_json("c", sprintf("sport/%s.json", sp), c(
      daily_series(sp), session_series(sp)
    ))
  })),
  `profile (14 files)` = seconds(quiet(for (sp in sports) {
    write_json("c", sprintf("profile/%s.json", sp), profile_series(sp))
  })),
  `mix (5 files)` = seconds(quiet(for (b in buckets) {
    write_json("c", sprintf("mix/%s.json", b), mix_series(b))
  }))
)

# --- a: every combination rendered -------------------------------------------
render <- function(file, expr, static = FALSE) {
  bytes <- tryCatch(quiet({
    p <- expr
    if (static) {
      f <- tempfile(fileext = ".png")
      on.exit(unlink(f))
      grDevices::png(f, width = 1400, height = 500, res = 96)
      print(p)
      grDevices::dev.off()
      readBin(f, "raw", file.size(f))
    } else {
      charToRaw(plotly::plotly_json(plotly::ggplotly(p), jsonedit = FALSE))
    }
  }), error = function(e) {
    cat("failed:", file, conditionMessage(e), "\n")
    while (grDevices::dev.cur() > 1) grDevices::dev.off()
    raw(0)
  })
  # PNG is already compressed.
  note("a", file, bytes, if (static) length(bytes) else gz(bytes))
}
render_ranges <- function() {
  for (pre in names(presets)) {
    from <- presets[[pre]]
    to <- if (pre == "all") NULL else today
    for (sp in sports) {
      name <- function(x) paste("sport", x, pre, sp, sep = "/")
      b <- td
      b@sport <- sp
      b@decoupling_data <- decoupling[[sp]]
      render(name("pmc"), fetch.plot.pmc(td, from = from, to = to, sport = sp), TRUE)
      render(name("acwr"), fetch.plot.acwr(td, from = from, to = to, sport = sp), TRUE)
      render(name("monotony"), fetch.plot.monotony(td, from = from, to = to, sport = sp), TRUE)
      render(name("delta"), fetch.plot.pace_week_delta(s, from = from, to = to, sport = sp), TRUE)
      render(name("decoupling"), fetch.plot.decoupling(b, from = from, to = to, sport = sp), TRUE)
      render(name("ef"), fetch.plot.ef(td, from = from, to = to, sport = sp))
      render(name("hre"), fetch.plot.hre(td, from = from, to = to, sport = sp))
      render(name("zones"), fetch.plot.hr_zones(b, from = from, to = to, sport = sp))
      render(name("recovery"), fetch.plot.recovery_hr(b, from = from, to = to, sport = sp))
    }
    name <- function(x) paste("health", x, pre, sep = "/")
    render(name("readiness"), fetch.plot.readiness_score(td, from = from, to = to), TRUE)
    render(name("resting_hr"), fetch.plot.resting_hr(td, from = from, to = to))
    render(name("hrv"), fetch.plot.hrv(td, from = from, to = to))
    render(name("sleep"), fetch.plot.sleep(td, from = from, to = to))
    render(name("vo2max"), fetch.plot.vo2max(td, from = from, to = to))
  }
}
render_mix <- function() {
  for (pre in names(presets)) {
    from <- presets[[pre]]
    to <- if (pre == "all") NULL else today
    for (b in buckets) {
      scoped <- if (b == "all") s else filter_sport(s, b)
      name <- function(x) paste("mix", x, pre, b, sep = "/")
      for (period in c("month", "week", "year")) {
        for (metric in c("trimp", "distance", "duration")) {
          render(name(paste(period, metric)), plot_sport_mix(scoped,
            period = period, metric = metric, from = from, to = to, sport = "all"
          ))
        }
      }
      # The sport check boxes give far more combinations; only the default here.
      render(name("ctl"), plot_sport_ctl_overlay(scoped,
        sports = c("cycling", "walking", "running", "all"), from = from, to = to
      ))
      render(name("calendar"), plot_sport_calendar(scoped,
        from = from, to = to, sport = "all"
      ), TRUE)
    }
  }
}
render_profile <- function() {
  plots <- list(
    monthstatus = plot_monthstatus, monthlast = plot_monthlast,
    yearstatus = fetch.plot.cumulative_km, yearstop = plot_yearstop,
    month_this = plot_runs_month, pace = fetch.plot.pace_year,
    ridges = fetch.plot.pace_year_ridges,
    tertiles = fetch.plot.pace_tertile_share,
    longest = fetch.plot.longest_runs_year,
    season = fetch.plot.season_pace, heatmap = fetch.plot.heatmap_km,
    era = fetch.plot.distance_pace_era
  )
  for (sp in sports) {
    for (n in names(plots)) {
      render(
        paste("profile", n, sp, sep = "/"), plots[[n]](s, sport = sp),
        n %in% c("pace", "ridges")
      )
    }
  }
}
time_a <- if (arg("skip", "") == "a") {
  NULL
} else {
  c(
    `date x sport` = seconds(render_ranges()), mix = seconds(render_mix()),
    profile = seconds(render_profile())
  )
}

# --- Report -------------------------------------------------------------------
sizes <- do.call(rbind, sizes)
kb <- function(x) sprintf("%.0f", x / 1000)
total_time <- c(a = sum(time_a), b = time_b, c = sum(time_c))
cat("\nTotals (build time excludes loading the caches and decoupling)\n")
cat(sprintf(
  "%-4s %6s %6s %10s %10s %10s\n", "alt", "files", "empty", "raw kB", "gzip kB",
  "build s"
))
for (a in unique(sort(sizes$alt))) {
  z <- sizes[sizes$alt == a, ]
  cat(sprintf(
    "%-4s %6d %6d %10s %10s %10.1f\n", a, nrow(z), sum(z$raw == 0),
    kb(sum(z$raw)), kb(sum(z$gzip)), total_time[[a]]
  ))
}
cat(sprintf("decoupling, all sports: %.1f s\n", decoupling_s))
for (part in list(time_a, time_c)) {
  cat(sprintf("  %-22s %6.1f s\n", names(part), part), sep = "")
}
cat("\nFiles of b and c (kB)\n")
bc <- sizes[sizes$alt != "a", ]
cat(sprintf(
  "%-32s %8s %8s\n", paste(bc$alt, bc$file), kb(bc$raw), kb(bc$gzip)
), sep = "")

# The trend lines are loess fits on the visible window, so c needs loess in the
# browser. R interpolates by default; a port would solve each point directly.
cat("\nLoess: largest gap between R's default and the direct formula, % of y range\n")
rhr <- td_health[td_health$metric == "resting_heart_rate", ]
ef <- compute_efficiency_factor(s, sport = "running")
loess_gap <- function(date, y, span) {
  x <- as.numeric(as.Date(date))
  grid <- data.frame(x = seq(min(x), max(x), length.out = 80))
  fit <- function(...) stats::predict(stats::loess(y ~ x, span = span, ...), grid)
  direct <- fit(control = stats::loess.control(surface = "direct"))
  100 * max(abs(fit() - direct), na.rm = TRUE) / diff(range(y))
}
for (pre in c("3m", "12m", "5y", "all")) {
  from <- if (pre == "all") as.Date("2000-01-01") else presets[[pre]]
  r <- rhr[rhr$date >= from, ]
  e <- ef[as.Date(ef$sessionStart) >= from & is.finite(ef$ef), ]
  cat(sprintf(
    "  %-4s resting HR %.2f (n=%d)   EF %.2f (n=%d)\n", pre,
    quiet(loess_gap(r$date, r$value, if (pre == "3m") 0.3 else 0.1)), nrow(r),
    quiet(loess_gap(e$sessionStart, e$ef, 0.75)), nrow(e)
  ))
}

if ("--libs" %in% args) {
  cdn <- "https://cdn.jsdelivr.net/npm/"
  libs <- c(
    "uplot@1.6.32/dist/uPlot.iife.min.js",
    "chart.js@4.6.4/dist/chart.umd.js",
    "@observablehq/plot@0.6.19/dist/plot.umd.min.js",
    "d3@7.9.2/dist/d3.min.js",
    "echarts@6.1.0/dist/echarts.min.js",
    "echarts@6.1.0/dist/echarts.simple.min.js",
    "plotly.js-cartesian-dist-min@4.4.0/plotly-cartesian.min.js",
    "plotly.js-dist-min@4.4.0/plotly.min.js"
  )
  dir.create(file.path(out_dir, "lib"), showWarnings = FALSE)
  cat("\nChart libraries (kB)\n")
  for (l in libs) {
    f <- file.path(out_dir, "lib", basename(l))
    ok <- tryCatch(utils::download.file(paste0(cdn, l), f, quiet = TRUE) == 0,
      error = function(e) FALSE, warning = function(w) FALSE
    )
    bytes <- if (ok) readBin(f, "raw", file.size(f)) else raw(0)
    cat(sprintf("%-62s %8s %8s\n", l, kb(length(bytes)), kb(gz(bytes))))
  }
}
cat("\nJSON files:", out_dir, "\n")
