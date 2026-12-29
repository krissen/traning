# One rule on every surface: with a single readiness component there is no
# colour and no score, and the surfaces that speak use the same sentence
# (docs/dev/notify-stance.md). Computed from data, not from a mocked verdict.

today <- Sys.Date()
# Today's sleep counts at any hour, so that the suite can run at night.
local_mocked_bindings(.NIGHT_OVER_HOUR = 0L)
unjudged <- "Dagsformen kan inte bedömas än eftersom HRV/sömn/vilopuls saknas."
verdict <- "Grön|Gul|Röd|\U0001F7E2|\U0001F7E1|\U0001F534"

# 90 days of runs and health values; `present` is what has arrived today, and
# `last` replaces the last days' values of a metric.
surface_bundle <- function(present, last = list()) {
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
  if ("apple_sleeping_wrist_temperature" %in% present) {
    health <- rbind(health, data.frame(
      date = dates, metric = "apple_sleeping_wrist_temperature",
      value = rep(c(35.5, 35.7), 45)
    ))
  }
  for (metric in names(last)) {
    rows <- which(health$metric == metric)
    health$value[utils::tail(rows, length(last[[metric]]))] <- last[[metric]]
  }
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
    form_lines = health$form$lines,
    sleep_flag = health$readiness$sleep_flag[day],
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

local_surfaces <- function(present, last = list(), .env = parent.frame()) {
  withr::local_envvar(HR_MAX = "185", .local_envir = .env)
  testthat::local_mocked_bindings(
    .alcohol_notification_lines = function(...) character(), .env = .env
  )
  suppressMessages(surfaces(surface_bundle(present, last)))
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

test_that("wrist temperature and load alone are no basis on any surface", {
  # 2026-12-28 00:05: "Gr\u00f6n 82 (HRV/s\u00f6mn/vilopuls saknas \u00e4n)".
  out <- local_surfaces("apple_sleeping_wrist_temperature")
  expect_equal(out$get_form$kvalitet, "minimal")
  for (name in names(out$text)) {
    expect_true(grepl(unjudged, out$text[[name]], fixed = TRUE), info = name)
    expect_no_match(out$text[[name]], verdict, info = name)
  }
  expect_no_match(out$session, "Dagsform")
  expect_true(all(vapply(c(out$scores, out$colours), function(x) {
    is.null(x) || is.na(x)
  }, logical(1))))
  expect_equal(out$kpi$value, "\u2014")
  expect_false(format(today) %in% out$chart_days)

  # Nor does the wrist alone make an update of an unjudged morning.
  prev <- list(
    date = format(today), morning_sent = TRUE, morning_kvalitet = "minimal",
    morning_components = list(load = TRUE)
  )
  update <- suppressMessages(health_insight_update(
    surface_bundle("apple_sleeping_wrist_temperature"), prev
  ))
  expect_equal(update$trigger, "")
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
  expect_match(out$prosa, paste0("^Dagsform uppdaterad: ", out$status, " ", out$score, "\\."))
})

# "Drar ner:" and "OK:" as the surfaces that name components show them.
causes <- function(text) {
  text <- paste(text, collapse = " ")
  one <- function(label) {
    hit <- regmatches(text, regexpr(paste0(label, " .*?\\.(?= [A-Z]|$)"), text, perl = TRUE))
    if (length(hit) == 0) "" else hit
  }
  list(down = one("Drar ner:"), ok = one("OK:"))
}
expect_causes <- function(out, down, ok) {
  for (text in list(out$text$morning, out$text$get_form, out$form_lines)) {
    shown <- causes(text)
    for (word in down) expect_match(shown$down, word)
    for (word in ok) expect_match(shown$ok, word)
    for (word in down) expect_no_match(shown$ok, word)
    for (word in ok) expect_no_match(shown$down, word)
  }
}
all_present <- c("resting_heart_rate", "heart_rate_variability", "sleep_totalSleep")

test_that("a low score without a run of days or falling HRV pulls down everywhere", {
  # 2026-12-28: three hours of sleep, HRV above its baseline.
  out <- local_surfaces(all_present, list(
    resting_heart_rate = c(51, 51), heart_rate_variability = rep(47, 7),
    sleep_totalSleep = c(7.1, 3)
  ))
  expect_causes(out, "kort sömn \\(3,0 h", c("HRV", "vilopuls"))
  expect_true(out$get_form$components$sleep$flag)
  expect_false(out$get_form$components$hrv$flag)
  expect_true(out$sleep_flag)

  # 2026-11-28: one day of raised resting heart rate, still Grön.
  out <- local_surfaces(all_present, list(
    resting_heart_rate = c(51, 58), heart_rate_variability = rep(47, 7),
    sleep_totalSleep = c(8, 8)
  ))
  expect_equal(out$get_form$status, "Grön")
  expect_causes(out, "förhöjd vilopuls", c("HRV", "sömn"))
  expect_true(out$get_form$components$rhr$flag)
  expect_false(out$sleep_flag)
})

test_that("Gul without any low score names the lowest one, in neutral words", {
  out <- local_surfaces(all_present, list(
    resting_heart_rate = c(51, 53), heart_rate_variability = rep(42.5, 7),
    sleep_totalSleep = c(7.1, 6.1)
  ))
  form <- out$get_form
  expect_equal(form$status, "Gul")
  scores <- unlist(lapply(form$components, function(c) c$score))
  expect_true(all(scores >= 50))
  expect_equal(names(which.min(scores)), "sleep")
  expect_causes(out, "sömn \\(6,1 h", c("HRV", "vilopuls"))
  expect_no_match(out$text$morning, "kort sömn")
  expect_true(out$sleep_flag)
})

test_that("the update names what arrived in the words of the morning", {
  withr::local_envvar(HR_MAX = "185")
  bundle <- surface_bundle(all_present, list(
    resting_heart_rate = c(51, 51), heart_rate_variability = rep(47, 7),
    sleep_totalSleep = c(7.1, 3)
  ))
  prev <- list(
    date = format(today), morning_sent = TRUE, morning_kvalitet = "partial",
    morning_components = list(hrv = FALSE, sleep = FALSE, rhr = TRUE, load = TRUE),
    morning_status = "Grön", morning_score = 82
  )
  out <- suppressMessages(health_insight_update(bundle, prev))
  expect_match(out$prosa, "från Grön 82 .*HRV 47 ms, kort sömn \\(3,0 h, -4,2 mot veckosnittet\\)")
})

test_that("a component without a score is not called OK", {
  comps <- list(wrist_temp = list(value = 35.8, delta = NA_real_, flag = FALSE, score = NA_real_))
  expect_length(.form_lines(comps), 0)
})

test_that("a night delivered before it is over is missing on every surface", {
  local_mocked_bindings(.NIGHT_OVER_HOUR = 24L)
  out <- local_surfaces(all_present, list(sleep_totalSleep = c(7.1, 3)))
  for (name in names(out$text)) {
    expect_match(out$text[[name]], "\\(sömn saknas än\\)", info = name)
    expect_no_match(out$text[[name]], "3,0 h", info = name)
  }
})

test_that("a tier-1 change sends no update while the form cannot be judged", {
  withr::local_envvar(HR_MAX = "185")
  # 36.5 against a week of 35.5 and 35.7: well over the 0.4 threshold.
  bundle <- surface_bundle(
    "apple_sleeping_wrist_temperature",
    list(apple_sleeping_wrist_temperature = 36.5)
  )
  prev <- list(
    date = format(today), morning_sent = TRUE, morning_kvalitet = "minimal",
    morning_components = list(load = TRUE)
  )
  update <- suppressMessages(health_insight_update(bundle, prev))
  expect_equal(update$trigger, "")
  expect_equal(update$prosa, "")
})
