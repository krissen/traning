#!/usr/bin/env Rscript
# Server-side timings for the tRanat app: startup, data loading, the compute_*
# calls and every panel's plot/table, without a browser.
# Browser timings: scripts/measure_app_perf.py.
#
# Run from the repo root (reads TRANING_DATA; writes nothing there):
#   Rscript scripts/measure_app_perf.R [--runs=3] [--lib=DIR]
# --lib=DIR also times library(traning) from a package installed there:
#   R CMD INSTALL --library=DIR .
# Times are seconds. "render" for plotly is ggplotly + JSON, for static plots
# printing to a 1400x500 PNG; "kB" is the size of that result.

args <- commandArgs(trailingOnly = TRUE)
arg <- function(name, default) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]*=", "", hit[[1]]) else default
}
runs <- as.integer(arg("runs", "3"))
lib <- arg("lib", "")

results <- list()
record <- function(name, seconds, kb = NA_real_) {
  results[[length(results) + 1]] <<- data.frame(
    name = name, seconds = seconds, kb = kb
  )
}
timed <- function(name, expr, n = runs) {
  expr <- substitute(expr)
  env <- parent.frame()
  value <- NULL
  for (i in seq_len(n)) {
    record(name, system.time(value <- eval(expr, env))[["elapsed"]])
  }
  invisible(value)
}

# Startup costs need a fresh R process each time.
in_new_r <- function(name, code) {
  for (i in seq_len(runs)) {
    out <- system2("Rscript", c("-e", shQuote(sprintf(
      "cat(system.time({%s})[['elapsed']])", code
    ))), stdout = TRUE, stderr = FALSE)
    record(name, as.numeric(out[length(out)]))
  }
}
ui_libs <- paste0(
  "suppressMessages({library(shiny);library(shinyjs);library(bslib);",
  "library(bsicons);library(DT);library(plotly);library(ggplot2)})"
)
in_new_r("startup: UI libraries", ui_libs)
in_new_r(
  "startup: devtools::load_all",
  "suppressMessages(devtools::load_all('.', quiet = TRUE))"
)
if (nzchar(lib)) {
  in_new_r("startup: library(traning)", sprintf(
    "suppressMessages(library(traning, lib.loc = '%s'))", lib
  ))
}

suppressMessages({
  library(plotly)
  library(ggplot2)
  devtools::load_all(".", quiet = TRUE)
})

data <- timed("load: load_session_data (per session)", load_session_data())
timed("load: load_myruns (Prestation, per session)", load_myruns())
myruns <- load_myruns()

s <- data@summaries
h <- data@health_daily
timed("compute: load_overview_metrics as app does", suppressMessages(
  load_overview_metrics(s, h, read_only = TRUE)
))
timed("compute: load_overview_metrics rebuilt", suppressMessages(
  load_overview_metrics(s, h, force = TRUE, read_only = TRUE)
))
pmc <- timed("compute: compute_pmc", compute_pmc(s, health_daily = h))
timed("compute: compute_acwr", compute_acwr(s, sport = "all", health_daily = h))
timed("compute: compute_readiness", compute_readiness(h, s, pmc = pmc))
timed("compute: compute_monotony_strain", compute_monotony_strain(s))
timed("compute: load_decoupling as app does", suppressMessages(
  load_decoupling(s, myruns, read_only = TRUE)
))
timed("compute: compute_decoupling", compute_decoupling(s, myruns))
timed("compute: compute_fun_facts", compute_fun_facts(s))

perf <- data
perf@myruns <- myruns
perf@decoupling_data <- suppressMessages(
  load_decoupling(s, myruns, read_only = TRUE)
)

to <- Sys.Date()
from <- to - 365
sp <- "running"

# One panel: build the data/plot object, then turn it into what the browser gets.
panel <- function(name, expr, kind) {
  expr <- substitute(expr)
  env <- parent.frame()
  for (i in seq_len(runs)) {
    build <- system.time(p <- suppressWarnings(eval(expr, env)))[["elapsed"]]
    record(paste0(name, ": build"), build)
    if (kind == "table") next
    render <- system.time(suppressWarnings(suppressMessages(
      if (kind == "plotly") {
        j <- plotly::plotly_json(plotly::ggplotly(p), jsonedit = FALSE)
        size <- nchar(j, type = "bytes")
      } else {
        f <- tempfile(fileext = ".png")
        grDevices::png(f, width = 1400, height = 500, res = 96)
        print(p)
        grDevices::dev.off()
        size <- file.size(f)
        unlink(f)
      }
    )))[["elapsed"]]
    record(paste0(name, ": render"), render, size / 1024)
  }
}
range_panel <- function(tab, what, plot, report, kind = "plotly") {
  eval(bquote(panel(.(paste(tab, what)), .(plot)(data,
    from = from, to = to, sport = sp
  ), .(kind))))
  eval(bquote(panel(.(paste(tab, what, "table")), .(report)(data,
    from = from, to = to, sport = sp
  ), "table")))
}

range_panel(
  "training", "pmc", quote(fetch.plot.pmc), quote(report_pmc),
  "static"
)
range_panel(
  "training", "acwr", quote(fetch.plot.acwr), quote(report_acwr),
  "static"
)
range_panel(
  "training", "monotony", quote(fetch.plot.monotony),
  quote(report_monotony), "static"
)
panel("training pace_week_delta", fetch.plot.pace_week_delta(s,
  from = from, to = to, sport = sp
), "static")

panel("health readiness", fetch.plot.readiness_score(data,
  from = from, to = to
), "static")
panel("health resting_hr", fetch.plot.resting_hr(data,
  from = from, to = to
), "plotly")
panel("health hrv", fetch.plot.hrv(data, from = from, to = to), "plotly")
panel("health sleep", fetch.plot.sleep(data, from = from, to = to), "plotly")
panel("health vo2max", fetch.plot.vo2max(data, from = from, to = to), "plotly")

panel("progress monthstatus", plot_monthstatus(s, sport = sp), "plotly")
panel("progress monthlast", plot_monthlast(s, sport = sp), "plotly")
panel("progress yearstatus", fetch.plot.cumulative_km(s, sport = sp), "plotly")
panel("progress yearstop", plot_yearstop(s, sport = sp), "plotly")
panel("progress month_this", plot_runs_month(s, sport = sp), "plotly")
panel("progress pace", fetch.plot.pace_year(s, sport = sp), "static")
panel("progress datesum", plot_datesum(s, to - 180, to, sport = sp), "plotly")

panel("sport_mix mix", plot_sport_mix(s,
  period = "month",
  metric = "trimp", from = from, to = to, sport = "all"
), "plotly")
panel("sport_mix ctl", plot_sport_ctl_overlay(s,
  sports = c("cycling", "walking", "running", "all"), from = from, to = to
), "plotly")
panel("sport_mix calendar", plot_sport_calendar(s,
  from = from, to = to, sport = "all"
), "static")

range_panel("performance", "ef", quote(fetch.plot.ef), quote(report_ef))
range_panel("performance", "hre", quote(fetch.plot.hre), quote(report_hre))
panel("performance decoupling", fetch.plot.decoupling(perf,
  from = from, to = to, sport = sp
), "static")
range_panel(
  "performance", "hr_zones", quote(fetch.plot.hr_zones),
  quote(report_hr_zones)
)
range_panel(
  "performance", "recovery_hr", quote(fetch.plot.recovery_hr),
  quote(report_recovery_hr)
)

panel("runprofile pace_ridges", fetch.plot.pace_year_ridges(s,
  sport = sp
), "static")
panel("runprofile tertile_share", fetch.plot.pace_tertile_share(s,
  sport = sp
), "plotly")
panel("runprofile longest_runs", fetch.plot.longest_runs_year(s,
  sport = sp
), "plotly")
panel("runprofile season_pace", fetch.plot.season_pace(s, sport = sp), "plotly")
panel("runprofile heatmap_km", fetch.plot.heatmap_km(s, sport = sp), "plotly")
panel("runprofile dist_pace_era", fetch.plot.distance_pace_era(s,
  sport = sp
), "plotly")

all_rows <- do.call(rbind, results)
cat(sprintf(
  "\n%-52s %3s %8s %8s %8s %8s\n",
  "measure", "n", "median", "min", "max", "kB"
))
for (name in unique(all_rows$name)) {
  r <- all_rows[all_rows$name == name, ]
  cat(sprintf(
    "%-52s %3d %8.3f %8.3f %8.3f %8s\n", name, nrow(r),
    median(r$seconds), min(r$seconds), max(r$seconds),
    if (all(is.na(r$kb))) "" else sprintf("%.0f", median(r$kb))
  ))
}
