#!/usr/bin/env Rscript
# Render the R-built notifications for past days with the code as it is now,
# in the format of notifications.jsonl, so that measure.R can read them.
#
#   TRANING_DATA=<copy of the data dir> \
#     Rscript --vanilla scripts/analysis/notify_stance/replay.R OUT.jsonl [end] [days]
#
# Defaults: end = newest health day, days = 60. Triggers: day_summary,
# garmin_timer_insight (days with a run), health_morning and health_update
# (a re-render after a morning that only had the load component, and the
# first tier-1 metric). Each day_summary is rendered as on that evening, with
# workouts delivered at 19:00. Two states the archive does not keep are
# rendered too: day_summary_nopass (none of the day's sessions has come in)
# and health_morning_early (no HRV, sleep or resting heart rate yet). Import
# the workouts into the copy first (inst/cli.R --import). Sends nothing.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("Ange utfil (och ev. slutdatum och antal dagar)")

td <- Sys.getenv("TRANING_DATA")
s <- my_dbs_load(
  file.path(td, "cache", "summaries.RData"),
  file.path(td, "cache", "myruns.RData")
)[["summaries"]]
h <- load_health_data()
end <- if (length(args) > 1) as.Date(args[2]) else max(h$date)
n_days <- if (length(args) > 2) as.integer(args[3]) else 60L

out <- file(args[1], "w")
put <- function(day, trigger, message) {
  if (!is.null(message) && length(message) == 1 && nzchar(message)) {
    cat(jsonlite::toJSON(list(
      ts = paste0(day, "T00:00:00"), trigger = trigger, message = message
    ), auto_unbox = TRUE), "\n", sep = "", file = out)
  }
}
try_put <- function(day, trigger, expr) {
  put(day, trigger, tryCatch(expr, error = function(e) {
    message(day, " ", trigger, ": ", conditionMessage(e))
    NULL
  }))
}

# Render the summary of `day` as that evening. The data is moved in time so
# that `day` is today, which is what the summary of an evening is about.
evening <- function(day, sessions, health) {
  shift <- as.integer(Sys.Date() - day)
  sessions$sessionStart <- sessions$sessionStart + shift * 86400
  health$date <- health$date + shift
  day_summary_prose(sessions,
    date = Sys.Date(), health_daily = health,
    freshness = list(flows = list(workouts = list(
      ok = TRUE, last_data = as.POSIXct(paste(Sys.Date(), "19:00:00"))
    )))
  )
}
night <- function(metric) {
  grepl("^sleep_|^heart_rate_variability|^resting_heart_rate$", metric)
}

for (i in seq(n_days - 1L, 0L)) {
  d <- end - i
  day <- format(d)
  s_d <- s[which(as.Date(s$sessionStart) <= d), ]
  h_d <- h[h$date <= d, ]
  bundle <- traning_data(summaries = s_d, health_daily = h_d)
  try_put(day, "day_summary", evening(d, s_d, h_d))
  try_put(day, "day_summary_nopass", evening(
    d, s_d[which(as.Date(s_d$sessionStart) < d), ], h_d
  ))
  early <- h_d[!(h_d$date == d & night(h_d$metric)), ]
  try_put(day, "health_morning_early", health_insight_readiness(
    traning_data(summaries = s_d, health_daily = early),
    on_date = d
  )$prosa)
  runs <- .filter_sport(s_d, "running")
  if (any(as.Date(runs$sessionStart) == d)) {
    try_put(day, "garmin_timer_insight", session_prose(s_d,
      health_daily = h_d, trigger_source = "garmin"
    ))
  }
  morning <- tryCatch(health_insight_readiness(bundle, on_date = d),
    error = function(e) NULL
  )
  put(day, "health_morning", morning$prosa)
  if (!is.null(morning) && !is.na(morning$datum)) {
    prev <- list(
      date = day, morning_kvalitet = "partial",
      morning_components = list(load = TRUE), morning_status = "Grön",
      morning_score = 80
    )
    try_put(day, "health_update", health_insight_update(bundle, prev, on_date = d)$prosa)
    prev$morning_kvalitet <- "full"
    try_put(day, "health_update", health_insight_update(bundle, prev, on_date = d)$prosa)
  }
}
close(out)
