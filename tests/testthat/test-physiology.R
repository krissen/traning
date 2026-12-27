# Tests for R/physiology.R.

test_that("get_hr_rest returns one value per requested date", {
  rhr <- tibble::tibble(
    date = seq(as.Date("2026-01-01"), as.Date("2026-03-31"), by = "day"),
    rhr  = 50 + sin(seq_len(90) / 10) * 3
  )
  dates <- as.Date(c("2026-02-15", "2026-02-15", "2026-02-16", "2026-02-15"))
  out <- get_hr_rest(dates, rhr_data = rhr)
  expect_length(out, length(dates))
  # Duplicate dates resolve to the same value
  expect_equal(out[1], out[2])
  expect_equal(out[1], out[4])
  # Different date resolves to a different (very-close) window mean
  expect_false(identical(out[1], out[3]))
})

test_that("get_hr_rest matches a per-date reference implementation", {
  # Reference: the old vapply-per-element shape. The new code dedupes
  # over unique dates and maps back — must produce bit-identical
  # results for both unique and repeated date vectors.
  rhr <- tibble::tibble(
    date = seq(as.Date("2026-01-01"), as.Date("2026-04-30"), by = "day"),
    rhr  = 48 + cumsum(stats::runif(120, -0.1, 0.1))
  )
  reference <- function(date, rhr_data) {
    date <- as.Date(date)
    rhr_min <- min(rhr_data$date)
    rhr_max <- max(rhr_data$date)
    vapply(date, function(d) {
      if (d < rhr_min || d > rhr_max + 1) {
        return(50)
      }
      w <- rhr_data$rhr[rhr_data$date >= d - 30 & rhr_data$date <= d - 1]
      if (length(w) == 0) 50 else mean(w, na.rm = TRUE)
    }, numeric(1))
  }

  set.seed(7)
  dates <- sample(seq(as.Date("2026-01-15"), as.Date("2026-04-30"),
    by = "day"
  ), 200, replace = TRUE)
  withr::with_envvar(c("HR_REST" = ""), {
    expect_identical(
      get_hr_rest(dates, rhr_data = rhr),
      reference(dates, rhr)
    )
  })
})

.no_rhr <- tibble::tibble(date = as.Date(character(0)), rhr = numeric(0))

.rhr_daily <- function(dates, value, source = "Apple Watch") {
  tibble::tibble(
    date = dates, metric = "resting_heart_rate", value = value, source = source
  )
}

test_that("get_hr_rest warns and returns the fallback without any measurement", {
  withr::with_envvar(c("HR_REST" = ""), {
    expect_warning(
      out <- get_hr_rest(as.Date(c("2026-01-01", "2026-01-02")), rhr_data = .no_rhr),
      "reservvärdet 50 .* 2 datum"
    )
    expect_equal(out, c(50, 50))
  })
})

test_that("get_hr_rest honours HR_REST env override for missing data", {
  withr::with_envvar(c("HR_REST" = "55"), {
    expect_warning(
      out <- get_hr_rest(as.Date("2020-01-01"), rhr_data = .no_rhr),
      "reservvärdet 55"
    )
    expect_equal(out, 55)
  })
})

test_that("get_hr_rest takes its series from health_daily, with the old export before it", {
  td <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = td, HR_REST = "")
  days <- function(from) seq(as.Date(from), by = "day", length.out = 40)
  suppressMessages(save_resting_hr(
    tibble::tibble(date = days("2020-01-01"), rhr = 44, source = "kankad")
  ))
  daily <- .rhr_daily(days("2026-01-01"), 56)
  at <- as.Date(c("2019-01-01", "2020-02-09", "2023-01-01", "2026-02-09"))
  expected <- c(50, 44, 50, 56)

  # Dates before the first measurement and in an old gap are not news.
  expect_no_warning(out <- get_hr_rest(at, health_daily = daily))
  expect_equal(out, expected)

  # A caller without health data gets the same series from the cache.
  save_health_data(daily)
  expect_equal(get_hr_rest(at), expected)
})

test_that("get_hr_rest bridges a short delivery gap and warns when the series has ended", {
  withr::local_envvar(HR_REST = "")
  rhr <- tibble::tibble(
    date = seq(as.Date("2026-01-01"), as.Date("2026-01-31"), by = "day"), rhr = 56
  )
  expect_no_warning(out <- get_hr_rest(as.Date("2026-02-10"), rhr_data = rhr))
  expect_equal(out, 56)
  expect_warning(out <- get_hr_rest(as.Date("2026-04-01"), rhr_data = rhr), "1 datum")
  expect_equal(out, 50)
})

test_that("Connect values and impossible values stay out of the baseline", {
  withr::local_envvar(TRANING_DATA = withr::local_tempdir())
  d <- as.Date("2026-01-01") + 0:3
  daily <- .rhr_daily(
    d, c(52, 133, 77, 150),
    c("Apple Watch", "Connect", "Apple Watch | Connect", "Apple Watch")
  )
  expect_equal(get_hr_rest(as.Date("2026-01-10"), health_daily = daily), 52)
})

test_that("training load and readiness use the measured baseline", {
  withr::local_envvar(TRANING_DATA = withr::local_tempdir(), HR_REST = "")
  start <- as.Date("2026-01-01")
  daily <- .rhr_daily(start + 0:59, 60)
  session <- data.frame(
    sessionStart = as.POSIXct("2026-02-15 08:00", tz = "UTC"), sport = "running",
    avgHeartRateMoving = 150, durationMoving = as.difftime(60, units = "mins"),
    distance = 10000
  )
  trimp <- function(...) compute_trimp(session, hr_max = 180, sport = "running", ...)$daily_trimp
  expect_equal(trimp(health_daily = daily), trimp(hr_rest = 60))

  # The paths without a health_daily argument read the cache.
  save_health_data(daily)
  expect_equal(trimp(), trimp(hr_rest = 60))
  expect_equal(.session_trimp(session, hr_max = 180), trimp(hr_rest = 60))
})
