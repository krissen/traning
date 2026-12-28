# One rule on every surface: with a single readiness component there is no
# colour and no score, and the surfaces that speak use the same sentence
# (docs/dev/notify-stance.md). Computed from data, not from a mocked verdict.

today <- Sys.Date()
unjudged <- "Dagsformen kan inte bedömas än — HRV/sömn/vilopuls saknas."
verdict <- "Grön|Gul|Röd|\U0001F7E2|\U0001F7E1|\U0001F534"

# 90 days of runs and health values; `present` is what has arrived today.
surface_bundle <- function(present) {
  dates <- seq(today - 89, today, by = "day")
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")),
    sport = "running", distance = 10000, avgSpeedMoving = 3,
    avgPaceMoving = 5.5, avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(50, 90), units = "mins"),
    garmin_matched = TRUE
  )
  # Values that give Gul or Röd, so that a leaked verdict shows.
  health <- rbind(
    data.frame(date = dates, metric = "resting_heart_rate", value = c(rep(c(50, 52), 44), 58, 59)),
    data.frame(date = dates, metric = "heart_rate_variability", value = c(rep(c(40, 45), 44), 20, 18)),
    data.frame(date = dates, metric = "sleep_totalSleep", value = c(rep(c(7.5, 7), 44), 4, 4.5))
  )
  health$source <- "test"
  health <- health[health$date < today | health$metric %in% present, ]
  traning_data(summaries = summaries, health_daily = health)
}

# What each surface shows for today.
surfaces <- function(td) {
  s <- td@summaries
  h <- td@health_daily
  bridge <- new.env(parent = globalenv())
  source(system.file("mcp_bridge_shared.R", package = "traning"), local = bridge)
  form <- jsonlite::fromJSON(jsonlite::toJSON(
    bridge$run_dispatch("health_insight_readiness", list(data = td), FALSE, NULL),
    auto_unbox = TRUE, null = "null", Date = "ISO8601"
  ))$data
  readiness <- compute_readiness(h, s)
  file <- withr::local_tempfile(fileext = ".json")
  .write_json(.dashboard_health(td, readiness), file)
  health <- jsonlite::fromJSON(file)
  overview <- .dashboard_overview(s, list(readiness = readiness))
  report <- report_readiness(td, n = 1)
  day <- length(health$readiness$date)
  list(
    text = list(
      morning = health_insight_readiness(td)$prosa,
      evening = day_summary_prose(s, today, health_daily = h),
      get_form = form$prosa,
      dashboard = health$form$title
    ),
    session = session_prose(s, health_daily = h),
    get_form = form,
    scores = list(
      get_form = form$score, health = health$readiness$score[day],
      report = report$Beredskap
    ),
    colours = list(
      get_form = form$status, form_card = health$form$status,
      health = health$readiness$status[day], report = report$Status
    ),
    kpi = overview$kpi[[1]],
    chart_days = overview$readiness$date
  )
}

local_surfaces <- function(present, .env = parent.frame()) {
  withr::local_envvar(HR_MAX = "185", .local_envir = .env)
  testthat::local_mocked_bindings(
    .alcohol_notification_lines = function(...) character(), .env = .env
  )
  suppressMessages(surfaces(surface_bundle(present)))
}

test_that("minimal quality: no surface shows a colour or a score", {
  out <- local_surfaces(character())
  expect_equal(out$get_form$kvalitet, "minimal")
  for (name in names(out$text)) {
    expect_true(grepl(unjudged, out$text[[name]], fixed = TRUE), info = name)
    expect_no_match(out$text[[name]], verdict, info = name)
    expect_no_match(out$text[[name]], "Dagsform [^ ]*[0-9]", info = name)
  }
  # The session notification leaves the subject out altogether.
  expect_no_match(out$session, "Dagsform")
  expect_no_match(out$session, verdict)
  for (name in names(out$scores)) {
    expect_true(is.null(out$scores[[name]]) || is.na(out$scores[[name]]), info = name)
  }
  for (name in names(out$colours)) {
    expect_true(is.null(out$colours[[name]]) || is.na(out$colours[[name]]), info = name)
  }
  expect_equal(out$kpi$value, "—")
  expect_equal(out$kpi$status, "neutral")
  expect_false(format(today) %in% out$chart_days)
})

test_that("full and partial quality: every surface shows the same verdict", {
  for (present in list(
    c("resting_heart_rate", "heart_rate_variability", "sleep_totalSleep"),
    "heart_rate_variability"
  )) {
    out <- local_surfaces(present)
    partial <- length(present) == 1
    expect_equal(out$get_form$kvalitet, if (partial) "partial" else "full")
    status <- out$get_form$status
    score <- out$get_form$score
    expect_true(status %in% c("Gul", "Röd"))
    shown <- paste0(
      status, " ", score, if (partial) " (sömn/vilopuls saknas än)"
    )
    for (name in names(out$text)) {
      expect_true(grepl(shown, out$text[[name]], fixed = TRUE), info = name)
      expect_no_match(out$text[[name]], "kan inte bedömas", info = name)
    }
    expect_true(grepl(shown, out$session, fixed = TRUE))
    expect_true(all(unlist(out$scores) == score))
    expect_true(all(unlist(out$colours) == status))
    expect_equal(out$kpi$value, as.character(score))
    expect_equal(out$kpi$status, c("Gul" = "yellow", "Röd" = "red")[[status]])
    expect_true(format(today) %in% out$chart_days)
  }
})

test_that("the first component after an unjudged morning gives the verdict", {
  withr::local_envvar(HR_MAX = "185")
  prev <- list(
    date = format(today), morning_sent = TRUE, morning_kvalitet = "minimal",
    morning_components = list(hrv = FALSE, sleep = FALSE, rhr = FALSE, load = TRUE),
    morning_status = NULL, morning_score = NULL
  )
  out <- suppressMessages(
    health_insight_update(surface_bundle("heart_rate_variability"), prev)
  )
  expect_equal(out$trigger, "rerender")
  expect_match(out$prosa, paste0("\\. ", out$status, " ", out$score, "\\.$"))
})
