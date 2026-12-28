# The last day of a period is part of it, on every surface that takes an end
# date. One matrix: each surface is run on the same data with and without the
# session late on the last day (the result must differ), and with and without
# a session the morning after (the result must not).

source(testthat::test_path("..", "..", "inst", "mcp_bridge_shared.R"), local = TRUE)

FROM <- as.Date("2026-01-01")
TO <- as.Date("2026-03-31")
TZ <- "Europe/Stockholm"

# `extra` sessions are longer and faster, so that they move every aggregate.
.session <- function(day, time, extra = FALSE) {
  tibble::tibble(
    sessionStart = as.POSIXct(paste(day, time), tz = TZ),
    sport = "running",
    distance = if (extra) 21000 else 8000,
    durationMoving = if (extra) 100 else 45,
    duration = if (extra) 101 else 46,
    avgSpeedMoving = if (extra) 3.5 else 3.0,
    avgPaceMoving = if (extra) 4.8 else 5.6,
    avgHeartRateMoving = 150
  )
}

base <- .session(seq(as.Date("2025-10-01"), TO - 2, by = 3), "07:00:00")
# Three paces, or the pace tertiles are a single class.
base$avgPaceMoving <- rep_len(c(5.2, 5.6, 6.2), nrow(base))
on_last <- .session(TO, "23:30:00", extra = TRUE)
after_last <- .session(TO + 1, "08:00:00", extra = TRUE)

days <- seq(as.Date("2025-10-01"), TO + 1, by = "day")
health <- function(keep) {
  metrics <- c(
    resting_heart_rate = 50, sleep_totalSleep = 7, heart_rate_variability = 45,
    vo2_max = 48
  )
  d <- tidyr::expand_grid(date = days, metric = names(metrics))
  d$value <- unname(metrics[d$metric]) + as.integer(format(d$date, "%d")) %% 3
  d$value[d$date == TO] <- d$value[d$date == TO] + 9
  d$value[d$date == TO + 1] <- d$value[d$date == TO + 1] + 9
  d$source <- "Watch"
  d$units <- ""
  d[d$date %in% keep, ]
}

bundle <- function(sessions, health_days) {
  traning_data(
    summaries = dplyr::arrange(sessions, .data$sessionStart),
    health_daily = health(health_days)
  )
}
all_days <- days
full <- bundle(dplyr::bind_rows(base, on_last, after_last), all_days)
no_last <- bundle(dplyr::bind_rows(base, after_last), all_days[all_days != TO])
no_after <- bundle(dplyr::bind_rows(base, on_last), all_days[all_days != TO + 1])

# What a result shows: the table, or the numbers behind a plot's layers.
.shown <- function(x) {
  if (inherits(x, "patchwork")) {
    return(lapply(c(list(x), x$patches$plots), function(p) {
      class(p) <- setdiff(class(p), "patchwork")
      .shown(p)
    }))
  }
  if (inherits(x, "gg")) {
    return(lapply(ggplot2::ggplot_build(x)$data, function(d) {
      as.data.frame(d[, vapply(d, is.atomic, logical(1)), drop = FALSE])
    }))
  }
  as.data.frame(x)
}

reports <- c(
  "report_monthtop", "report_ef", "report_hre", "report_acwr",
  "report_monotony", "report_pmc", "report_readiness"
)
plots <- c(
  "plot_monthtop", "fetch.plot.ef", "fetch.plot.hre", "fetch.plot.acwr",
  "fetch.plot.monotony", "fetch.plot.pmc", "fetch.plot.pace_year",
  "fetch.plot.pace_week_delta", "fetch.plot.pace_year_ridges",
  "fetch.plot.pace_tertile_share", "fetch.plot.longest_runs_year",
  "fetch.plot.season_pace", "fetch.plot.heatmap_km",
  "fetch.plot.cumulative_km", "fetch.plot.distance_pace_era",
  "plot_sport_mix", "plot_sport_calendar", "plot_sport_ctl_overlay",
  "fetch.plot.resting_hr", "fetch.plot.hrv", "fetch.plot.sleep",
  "fetch.plot.vo2max", "fetch.plot.readiness_score"
)

surfaces <- c(
  stats::setNames(lapply(c(reports, plots), function(name) {
    force(name)
    function(td) do.call(name, list(td, from = FROM, to = TO))
  }), c(reports, plots)),
  list(
    report_datesum = function(td) report_datesum(td, FROM, TO),
    plot_datesum = function(td) plot_datesum(td, FROM, TO),
    report_metric = function(td) report_metric(td, "resting_heart_rate", from = FROM, to = TO),
    cli_before = function(td) {
      filter_by_daterange(td@summaries, build_date_range("2026-01-01", "2026-03-31"))
    },
    cli_before_month = function(td) {
      filter_by_daterange(td@summaries, build_date_range("2026-01-01", "2026-03"))
    },
    cli_span = function(td) {
      filter_by_daterange(td@summaries, build_date_range("2026-01-01", span = "3m"))
    }
  )
)

# The functions behind the Vayu tools, with arguments as the bridge gets them.
for (name in c("report_datesum", "report_ef", "report_pmc", "report_readiness")) {
  for (to in c("2026-03-31", "2026-03")) {
    surfaces[[paste("vayu", name, to)]] <- local({
      f <- name
      args <- list(from = "2026-01-01", to = to)
      function(td) suppressMessages(do.call(f, build_call_args(f, args, td)))
    })
  }
}

test_that("every surface includes the last day of the period and nothing after", {
  # Comparing plots of different sizes warns; only the verdict matters.
  wrong <- suppressWarnings(unlist(lapply(names(surfaces), function(name) {
    run <- function(td) suppressWarnings(suppressMessages(.shown(surfaces[[name]](td))))
    with_all <- run(full)
    c(
      if (isTRUE(all.equal(run(no_last), with_all))) paste(name, "leaves out the last day"),
      if (!isTRUE(all.equal(run(no_after), with_all))) paste(name, "takes the day after")
    )
  })))
  # waldo cuts long vectors, so the message names every failing cell.
  expect_true(length(wrong) == 0, label = paste(c("all cells", wrong), collapse = "\n"))
})
