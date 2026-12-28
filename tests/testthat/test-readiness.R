# Tests for R/readiness.R

# --- .piecewise_score ---------------------------------------------------------

test_that(".piecewise_score maps known values correctly", {
  bp <- c("0" = 0, "10" = 100)
  expect_equal(traning:::.piecewise_score(0, bp), 0)
  expect_equal(traning:::.piecewise_score(10, bp), 100)
  expect_equal(traning:::.piecewise_score(5, bp), 50)
})

test_that(".piecewise_score clamps outside range", {
  bp <- c("0" = 0, "10" = 100)
  expect_equal(traning:::.piecewise_score(-5, bp), 0)
  expect_equal(traning:::.piecewise_score(20, bp), 100)
})

test_that(".piecewise_score handles NA", {
  bp <- c("0" = 0, "10" = 100)
  expect_true(is.na(traning:::.piecewise_score(NA, bp)))
})

test_that(".piecewise_score handles multi-segment breakpoints", {
  bp <- c("-2" = 0, "-1" = 50, "0" = 75, "1" = 100)
  expect_equal(traning:::.piecewise_score(-2, bp), 0)
  expect_equal(traning:::.piecewise_score(-1, bp), 50)
  expect_equal(traning:::.piecewise_score(0, bp), 75)
  expect_equal(traning:::.piecewise_score(1, bp), 100)
  expect_equal(traning:::.piecewise_score(-1.5, bp), 25) # midpoint -2...-1
})

# --- Component scoring --------------------------------------------------------

test_that(".score_hrv maps z-scores correctly", {
  expect_equal(traning:::.score_hrv(0), 75)
  # In SD from the baseline; the normal zone is half an SD each way.
  expect_equal(traning:::.score_hrv(-1), 0)
  expect_equal(traning:::.score_hrv(0.5), 100)
  expect_equal(traning:::.score_hrv(-0.5), 50)
})

test_that(".score_sleep maps hours correctly", {
  expect_equal(traning:::.score_sleep(8), 100)
  expect_equal(traning:::.score_sleep(7), 75)
  expect_equal(traning:::.score_sleep(4), 0)
  expect_equal(traning:::.score_sleep(6), 50)
})

test_that(".score_sleep applies staging bonus", {
  # deep+rem = 3h out of 7h = 0.43 ratio (>= 0.35 -> +10)
  expect_equal(traning:::.score_sleep(7, deep = 1, rem = 2), 85)
})

test_that(".score_sleep applies staging penalty", {
  # deep+rem = 0.5h out of 7h = 0.07 ratio (< 0.20 -> -10)
  expect_equal(traning:::.score_sleep(7, deep = 0.2, rem = 0.3), 65)
})

test_that(".score_sleep takes the stages' shares of their own sum", {
  # The watch staged 5 of the 8 hours AutoSleep saw: 2 of 5 is 40 percent.
  expect_equal(.score_sleep(7, deep = 0.5, rem = 1.5, staged = 5), 85)
  expect_equal(.score_sleep(7, deep = 0, rem = 0, staged = 0), 75)
})

test_that(".score_sleep without staging data (NA) gives base score", {
  expect_equal(traning:::.score_sleep(7, deep = NA, rem = NA), 75)
})

test_that(".score_rhr maps deviation correctly", {
  expect_equal(traning:::.score_rhr(0), 80)
  expect_equal(traning:::.score_rhr(-3), 100)
  expect_equal(traning:::.score_rhr(8), 0)
  expect_equal(traning:::.score_rhr(5), 25)
})

test_that(".score_trimp maps ratio correctly", {
  expect_equal(traning:::.score_trimp(0), 90)
  expect_equal(traning:::.score_trimp(1), 70)
  expect_equal(traning:::.score_trimp(3), 10)
})

# --- .weighted_composite ------------------------------------------------------

test_that(".weighted_composite computes weighted mean", {
  df <- data.frame(a = 80, b = 60)
  w <- c(a = 0.5, b = 0.5)
  result <- traning:::.weighted_composite(df, w)
  expect_equal(result$score, 70)
  expect_equal(result$n_components, 2L)
})

test_that(".weighted_composite redistributes on NA", {
  df <- data.frame(a = 80, b = NA_real_)
  w <- c(a = 0.5, b = 0.5)
  result <- traning:::.weighted_composite(df, w)
  expect_equal(result$score, 80) # only 'a' contributes, gets full weight
  expect_equal(result$n_components, 1L)
})

test_that(".weighted_composite returns NA when all NA", {
  df <- data.frame(a = NA_real_, b = NA_real_)
  w <- c(a = 0.5, b = 0.5)
  result <- traning:::.weighted_composite(df, w)
  expect_true(is.na(result$score))
  expect_equal(result$n_components, 0L)
})

# --- .pulls_down --------------------------------------------------------------

test_that(".pulls_down goes by the score, and Gul and Röd always have a cause", {
  scores <- data.frame(
    hrv   = c(90, 49.9, 51, 55, 60, NA, 20),
    sleep = c(0, 50, 60, 55, 60, 65, NA),
    trimp = c(95, 80, 75, 90, 90, 80, NA)
  )
  status <- c("Gul", "Grön", "Gul", "Röd", "Grön", "Gul", NA)
  expect_equal(unname(.pulls_down(scores, status)), rbind(
    c(FALSE, TRUE, FALSE), # low score
    c(TRUE, FALSE, FALSE), # also on a Grön day; 50 is not low
    c(TRUE, FALSE, FALSE), # nothing is low: the lowest one
    c(TRUE, TRUE, FALSE), # shared lowest
    c(FALSE, FALSE, FALSE), # Grön needs no cause
    c(FALSE, TRUE, FALSE), # missing score
    c(TRUE, FALSE, FALSE) # no verdict: only the low ones
  ))
})

# --- compute_readiness integration --------------------------------------------

# Helper: build minimal test data
make_test_health <- function(n = 30) {
  dates <- seq(Sys.Date() - n, Sys.Date() - 1, by = "day")
  dplyr::bind_rows(
    tibble::tibble(
      date = dates, metric = "heart_rate_variability",
      value = rnorm(n, 50, 10), source = "AW"
    ),
    tibble::tibble(
      date = dates, metric = "resting_heart_rate",
      value = rnorm(n, 52, 3), source = "AW"
    ),
    tibble::tibble(
      date = dates, metric = "sleep_totalSleep",
      value = rnorm(n, 7.2, 0.8), source = "AW"
    ),
    tibble::tibble(
      date = dates, metric = "sleep_deep",
      value = pmax(0, rnorm(n, 0.8, 0.2)), source = "AW"
    ),
    tibble::tibble(
      date = dates, metric = "sleep_rem",
      value = pmax(0, rnorm(n, 1.5, 0.3)), source = "AW"
    )
  )
}

make_test_summaries <- function(n = 20) {
  dates <- seq(Sys.Date() - 30, Sys.Date() - 1, by = "day")
  run_dates <- sort(sample(dates, n))
  tibble::tibble(
    sessionStart = as.POSIXct(run_dates),
    sport = "running",
    distance = runif(n, 5000, 15000),
    durationMoving = runif(n, 1800, 5400),
    avgPaceMoving = runif(n, 5, 7),
    avgSpeedMoving = runif(n, 2.5, 3.5),
    avgHeartRateMoving = runif(n, 130, 160),
    file = paste0("test_", seq_len(n), ".tcx"),
    year = format(run_dates, "%Y"),
    month = format(run_dates, "%m"),
    total_elevation_gain = runif(n, 20, 100)
  )
}

test_that("compute_readiness returns expected columns", {
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  result <- suppressWarnings(compute_readiness(hd, s))

  expected_cols <- c(
    "date", "readiness_score", "readiness_status",
    "hrv_measure", "hrv_ms", "hrv_7d", "hrv_low", "hrv_high", "hrv_z",
    "hrv_score", "hrv_flag",
    "resting_hr", "rhr_deviation", "rhr_score", "rhr_flag",
    "sleep_total", "sleep_score", "sleep_flag",
    "daily_trimp", "atl", "ctl", "tsb", "trimp_score",
    "load_flag", "data_quality"
  )
  for (col in expected_cols) {
    expect_true(col %in% names(result), info = paste("Missing column:", col))
  }
})

test_that("compute_readiness scores are 0-100", {
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  result <- suppressWarnings(compute_readiness(hd, s))

  scores <- result$readiness_score[!is.na(result$readiness_score)]
  expect_true(all(scores >= 0 & scores <= 100))
})

test_that("compute_readiness status is one of three values", {
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  result <- suppressWarnings(compute_readiness(hd, s))

  statuses <- result$readiness_status[!is.na(result$readiness_status)]
  expect_true(all(statuses %in% c("Gr\u00f6n", "Gul", "R\u00f6d")))
})

test_that("compute_readiness data_quality reflects component availability", {
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  result <- suppressWarnings(compute_readiness(hd, s))

  full_rows <- result[result$data_quality == "full" & !is.na(result$data_quality), ]
  if (nrow(full_rows) > 0) {
    # Full quality means all 4 component scores are non-NA
    expect_true(all(!is.na(full_rows$hrv_score)))
    expect_true(all(!is.na(full_rows$sleep_score)))
    expect_true(all(!is.na(full_rows$rhr_score)))
    expect_true(all(!is.na(full_rows$trimp_score)))
  }
})

test_that("compute_readiness respects after/before filtering", {
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  cutoff <- Sys.Date() - 10
  result <- suppressWarnings(
    compute_readiness(hd, s, after = cutoff)
  )
  expect_true(all(result$date >= cutoff))
})

test_that("compute_readiness(pmc=) returns identical results to the default path", {
  # The pmc= injection lets load_overview_metrics() reuse a single compute_pmc
  # for both the overview KPIs and the readiness panel. The
  # contract is bit-identical output — anything else means the
  # internal compute_pmc was doing extra work beyond what's exposed.
  set.seed(42)
  hd <- make_test_health(30)
  s <- make_test_summaries(15)
  pmc <- suppressWarnings(compute_pmc(s, health_daily = hd))
  r_default <- suppressWarnings(compute_readiness(hd, s))
  r_injected <- suppressWarnings(compute_readiness(hd, s, pmc = pmc))
  expect_identical(r_default, r_injected)
})

test_that("compute_readiness scores the rest when a metric was never measured", {
  days <- seq(as.Date("2026-04-01"), as.Date("2026-04-20"), by = "day")
  hd <- tibble::tibble(
    date = rep(days, 2),
    metric = rep(c("resting_heart_rate", "heart_rate_variability"), each = 20),
    value = c(50 + seq_len(20) %% 3, 60 + seq_len(20) %% 7), source = "test"
  )
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-04-10 08:00:00", tz = "UTC"),
    sport = "running", distance = 8000, avgHeartRateMoving = 145,
    durationMoving = as.difftime(48, units = "mins")
  )
  r <- compute_readiness(hd, s, before = as.Date("2026-04-20"))
  last <- r[r$date == as.Date("2026-04-20"), ]
  expect_true(is.na(last$sleep_score))
  expect_false(is.na(last$readiness_score))
})

test_that("compute_readiness works when a metric has no data at all", {
  withr::local_envvar(HR_MAX = "185")
  dates <- seq(Sys.Date() - 20, Sys.Date() - 1, by = "day")
  health_daily <- data.frame(
    date = dates, metric = "resting_heart_rate", value = 50, source = "test"
  )
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")), sport = "running",
    distance = 10000, avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(50, 20), units = "mins")
  )
  out <- suppressMessages(compute_readiness(health_daily, summaries))
  expect_true(all(is.na(out$hrv_z)))
  expect_true(any(!is.na(out$readiness_score)))
})

test_that("today's sleep is missing until six, and other days are untouched", {
  set.seed(42)
  s <- make_test_summaries(15)
  hd <- make_test_health(30)
  hd$date <- hd$date + 1 # the last day is today
  today <- Sys.Date()
  at <- function(time) {
    now <- as.POSIXct(paste(today, time), tz = "Europe/Stockholm")
    r <- suppressMessages(suppressWarnings(compute_readiness(hd, s, now = now)))
    r[r$date >= today - 1, c("sleep_total", "sleep_score", "data_quality")]
  }
  early <- at("04:47:00")
  late <- at("06:00:00")
  expect_true(is.na(early$sleep_total[2]) && is.na(early$sleep_score[2]))
  expect_equal(early$data_quality[2], "partial")
  expect_false(is.na(late$sleep_total[2]))
  expect_equal(late$data_quality[2], "full")
  expect_equal(early[1, ], late[1, ])
})
