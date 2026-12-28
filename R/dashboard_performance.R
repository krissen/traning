# Prestation: one file per sport with the whole history. The rows are those of
# report_*(), newest first; the browser applies the date range.

# Columns as arrays under the given names; dates as text.
.dashboard_columns <- function(df, names) {
  df <- as.data.frame(df)
  stats::setNames(
    lapply(df, function(x) I(if (inherits(x, "Date")) format(x) else x)),
    names
  )
}

# The decoupling of a sport. Each sport has its own cache, keyed per session,
# so a build only computes the sessions it has not seen. `myruns` is a promise:
# the recordings are read only when there is something to compute.
.dashboard_decoupling <- function(summaries, myruns, sport, data_dir) {
  load_decoupling(summaries, myruns,
    sport = sport,
    cache_path = file.path(data_dir, "cache", paste0("decoupling_", sport, ".RData"))
  )
}

# `decoupling` is the value of .dashboard_decoupling().
.dashboard_performance <- function(sport, td, decoupling) {
  summaries <- td@summaries
  td@sport <- sport
  td@decoupling_data <- decoupling
  # compute_*() sorts oldest first; report_*() turns that round, stably.
  newest <- function(df) dplyr::arrange(df, dplyr::desc(.data$sessionStart))
  from_report <- function(report, names) {
    .dashboard_columns(report(td, n = Inf, sport = sport), names)
  }

  dc <- from_report(
    report_decoupling,
    c("date", "km", "pace", "hr", "pct", "pct28", "temp")
  )
  dc$capped <- I(as.logical(newest(decoupling)$capped))

  zones <- zone_months <- NULL
  if (.has_garmin_zones(summaries)) {
    td@zone_data <- compute_zone_distribution(summaries, sport = sport)
    zones <- .dashboard_columns(
      td@zone_data$per_activity[c("sessionStart", "z1_sec", "z2_sec", "z3_sec")],
      c("date", "z1", "z2", "z3")
    )
    zone_months <- from_report(
      report_hr_zones,
      c("date", "z1", "z2", "z3", "pi", "runs", "minutes")
    )
  }

  recovery <- NULL
  if ("garmin_recoveryHeartRate" %in% names(summaries)) {
    all <- compute_recovery_hr(summaries, sport = sport)
    recovery <- .dashboard_columns(
      .recovery_hr_table(all, n = Inf), c("date", "km", "hr", "hr28")
    )
    if ("avg_hr" %in% names(all)) recovery$avg_hr <- I(newest(all)$avg_hr)
  }

  weekly <- compute_acwr(summaries, sport = sport, mode = "km")
  list(
    devices = .dashboard_devices("garmin"),
    ef = from_report(report_ef, c("date", "km", "ef", "ef28")),
    hre = from_report(report_hre, c("date", "km", "hre", "hre28")),
    decoupling = dc,
    cap_pct = formals(load_decoupling)$cap_pct,
    zones = zones,
    zone_months = zone_months,
    recovery = recovery,
    weekly = .dashboard_columns(
      data.frame(date = weekly$date, km = round(weekly$weekly_km, 1)),
      c("date", "km")
    )
  )
}
