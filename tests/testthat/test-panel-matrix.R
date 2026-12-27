# Every panel x date range x sport must draw something or say that there is
# no data. An R error, or a chart without a single mark in it, is a failure.

.matrix_sessions <- function() {
  today <- Sys.Date()
  session <- function(days_ago, sport, km, hr = NA_real_) {
    tibble::tibble(
      sessionStart = as.POSIXct(paste(today - days_ago, "08:00:00"), tz = "UTC"),
      sport = sport, distance = km * 1000,
      durationMoving = as.difftime(ifelse(km > 0, km * 6, 45), units = "mins"),
      avgPaceMoving = ifelse(km > 0, 6, NA_real_),
      avgHeartRateMoving = hr
    )
  }
  s <- dplyr::bind_rows(
    # Running: steady for two years, up to yesterday.
    session(seq(1, 730, by = 6), "running", 8 + seq_len(122) %% 7, hr = 145),
    # Cycling: a few sessions with heart rate, none in the last year.
    session(c(800, 810, 900), "cycling", 30, hr = 130),
    # Walking: this month only, without heart rate.
    session(c(2, 4), "walking", 4),
    # Strength: one session, no distance and no heart rate.
    session(3, "strength", 0)
    # Swimming: none at all.
  )
  s <- s[order(s$sessionStart), ]
  s$avgPaceMoving <- s$avgPaceMoving + seq_len(nrow(s)) %% 5 / 10
  s$duration <- s$durationMoving
  s$avgSpeedMoving <- ifelse(s$distance > 0, 1000 / 360, NA_real_)
  s$avgSpeed <- s$avgSpeedMoving
  s$file <- paste0("s", seq_len(nrow(s)), ".tcx")
  s$source <- "tcx"
  s$year <- format(s$sessionStart, "%Y")
  s$month <- format(s$sessionStart, "%m")
  has_hr <- !is.na(s$avgHeartRateMoving)
  s$garmin_matched <- has_hr
  s$garmin_maxHR <- ifelse(has_hr, 175, NA)
  s$garmin_vO2MaxValue <- ifelse(s$sport == "running", 50, NA)
  s$garmin_recoveryHeartRate <- ifelse(has_hr, 110, NA)
  for (z in 1:5) {
    s[[paste0("garmin_hrTimeInZone_", z)]] <- ifelse(has_hr, 600, NA)
  }
  s
}

.matrix_health <- function() {
  days <- Sys.Date() - 0:400
  dplyr::bind_rows(lapply(
    c(
      resting_heart_rate = 52, heart_rate_variability = 60, vo2_max = 50,
      sleep_totalSleep = 7.5, sleep_deep = 1, sleep_rem = 1.5,
      sleep_core = 5, sleep_awake = 0.3, step_count = 9000
    ),
    function(v) tibble::tibble(date = days, value = v + as.integer(days) %% 5 / 10)
  ), .id = "metric") |>
    dplyr::mutate(source = "Apple Watch")
}

.matrix_ranges <- function() {
  today <- Sys.Date()
  list(
    all = list(NULL, NULL),
    `7d` = list(today - 7, today),
    `12m` = list(today - 365, today),
    # Between two running sessions, and long before the first.
    `1d` = list(today - 4, today - 3),
    before = list(as.Date("2001-01-01"), as.Date("2001-12-31"))
  )
}

# Panels that take a bundle, a range and a sport.
.matrix_sport_panels <- c(
  "fetch.plot.pmc", "fetch.plot.acwr", "fetch.plot.monotony",
  "fetch.plot.pace_week_delta", "fetch.plot.decoupling", "fetch.plot.ef",
  "fetch.plot.hre", "fetch.plot.hr_zones", "fetch.plot.recovery_hr",
  "plot_monthstatus", "plot_monthlast", "plot_monthtop", "plot_yearstop",
  "plot_runs_month", "fetch.plot.cumulative_km", "fetch.plot.pace_year",
  "fetch.plot.pace_year_ridges", "fetch.plot.pace_tertile_share",
  "fetch.plot.longest_runs_year", "fetch.plot.season_pace",
  "fetch.plot.heatmap_km", "fetch.plot.distance_pace_era",
  "plot_sport_mix", "plot_sport_calendar"
)
.matrix_health_panels <- c(
  "fetch.plot.readiness_score", "fetch.plot.resting_hr", "fetch.plot.hrv",
  "fetch.plot.sleep", "fetch.plot.vo2max"
)

# A data directory of the matrix's own, holding only a device log with watch
# changes, so that the device annotations are drawn whatever TRANING_DATA has.
.local_matrix_data <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  dir.create(file.path(root, "kristian"))
  writeLines(c(
    "valid_from,platform,model,os_version,certainty,origin,note",
    paste(
      Sys.Date() - c(3, 100, 500, 3, 100, 500),
      rep(c("apple_watch", "garmin"), each = 3),
      paste("Watch", 1:6), "", "exact", "manual", "",
      sep = ","
    )
  ), file.path(root, "kristian", "devices.csv"))
  withr::local_envvar(TRANING_DATA = root, .local_envir = env)
}

# NULL when the cell is fine, otherwise what is wrong with it.
.matrix_problem <- function(expr) {
  tryCatch(
    suppressWarnings(suppressMessages({
      p <- expr
      if (length(p$layers) == 0) {
        title <- p$labels$title %||% ""
        return(if (!grepl("ingen|inget|inga|^f\u00f6r (f\u00e5|kort|liten)", title, ignore.case = TRUE)) "tom utan text")
      }
      built <- ggplot2::ggplot_build(p)
      # The app converts these; plotly fails on some plots ggplot2 accepts.
      if (requireNamespace("plotly", quietly = TRUE)) plotly::ggplotly(p)
      guides <- c("GeomHline", "GeomVline", "GeomAbline", "GeomRect")
      marks <- !vapply(p$layers, function(l) {
        class(l$geom)[1] %in% guides
      }, logical(1))
      drawn <- vapply(built$data[marks], function(d) {
        y <- d[[intersect(c("y", "ymax"), names(d))[1]]]
        sum(!is.na(y))
      }, integer(1))
      if (sum(drawn) == 0) "inga data ritade"
    })),
    error = function(e) paste("fel:", conditionMessage(e))
  )
}

.run_panel_matrix <- function(sport_panels = .matrix_sport_panels) {
  s <- .matrix_sessions()
  health <- .matrix_health()
  problems <- character()
  check <- function(cell, expr) {
    problem <- .matrix_problem(expr)
    if (!is.null(problem)) problems <<- c(problems, paste0(cell, ": ", problem))
  }
  ranges <- .matrix_ranges()
  sports <- c("running", "cycling", "walking", "strength", "swimming", "all")
  for (r in names(ranges)) {
    from <- ranges[[r]][[1]]
    to <- ranges[[r]][[2]]
    for (sport in sports) {
      td <- traning_data(summaries = s, health_daily = health, sport = sport)
      for (panel in sport_panels) {
        check(
          paste(panel, r, sport),
          get(panel)(td, from = from, to = to, sport = sport)
        )
      }
      check(
        paste("plot_sport_ctl_overlay", r, sport),
        plot_sport_ctl_overlay(td, sports = sport, from = from, to = to)
      )
      if (!is.null(from)) {
        check(
          paste("plot_datesum", r, sport),
          plot_datesum(td, from, to, sport = sport)
        )
      }
    }
    td <- traning_data(summaries = s, health_daily = health)
    for (panel in .matrix_health_panels) {
      check(paste(panel, r), get(panel)(td, from = from, to = to))
    }
    check(
      paste("fetch.plot.polarization", r),
      fetch.plot.polarization(s, from = from, to = to)
    )
  }
  problems
}

test_that("every panel draws or says there is no data, for any range and sport", {
  .local_matrix_data()
  expect_identical(.run_panel_matrix(), character())
})
