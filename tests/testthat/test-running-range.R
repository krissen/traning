# Tests för .filter_running_range: halvöppet [from, to) på sessionStart, så att
# en pågående löprunda exkluderas tills dagen är slut.

test_that(".filter_running_range avgränsar via sessionStart (halvöppet)", {
  base <- as.POSIXct("2026-05-16 06:00:00", tz = "UTC")
  s <- data.frame(
    sessionStart = base - as.difftime(0:19, units = "days"),
    sport        = rep("running", 20),
    distance     = rep(10000, 20)
  )
  today <- as.Date(base)

  # [today-7, today) ger 7 dagar — today exkluderas
  out <- traning:::.filter_running_range(s, from = today - 7, to = today)
  expect_equal(nrow(out), 7)
  expect_false(today %in% as.Date(out$sessionStart))

  # NULL/NULL = inget filter
  out <- traning:::.filter_running_range(s, from = NULL, to = NULL)
  expect_equal(nrow(out), nrow(s))

  # [today-14, today-7) ger 7 dagar — today-7 exkluderas
  out <- traning:::.filter_running_range(s, from = today - 14, to = today - 7)
  expect_equal(nrow(out), 7)
  expect_false((today - 7) %in% as.Date(out$sessionStart))
})

test_that(".filter_running_range hanterar tom/NULL input", {
  expect_null(traning:::.filter_running_range(NULL))
  empty <- data.frame(sessionStart = as.POSIXct(character()), sport = character())
  expect_equal(
    nrow(traning:::.filter_running_range(empty,
      from = as.Date("2026-05-01"),
      to   = as.Date("2026-05-16")
    )),
    0
  )
})

test_that(".filter_running_range hanterar NA-gränser och NA-datum", {
  s <- data.frame(
    sessionStart = c(
      as.POSIXct("2026-05-15 06:00:00", tz = "UTC"),
      NA,
      as.POSIXct("2026-05-10 06:00:00", tz = "UTC")
    ),
    sport = rep("running", 3),
    distance = c(10000, 5000, 8000)
  )
  # NA-gräns är samma sak som ingen gräns; NA-datum droppas alltid.
  for (bound in list(NULL, NA)) {
    out <- traning:::.filter_running_range(s, from = bound, to = bound)
    expect_equal(nrow(out), 2)
    expect_false(any(is.na(out$sessionStart)))
  }
})

test_that("compute_readiness inkluderar today när before = Sys.Date()", {
  set.seed(7)
  today <- Sys.Date()
  # Bygg hälsodata som explicit inkluderar today (make_test_health genererar
  # bara till Sys.Date() - 1, så vi konstruerar manuellt)
  dates <- seq(today - 13, today, by = "day")
  n <- length(dates)
  hd <- dplyr::bind_rows(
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
  run_dates <- seq(today - 13, today - 1, by = "day")
  s <- tibble::tibble(
    sessionStart = as.POSIXct(run_dates),
    sport = "running",
    distance = runif(length(run_dates), 5000, 15000),
    durationMoving = runif(length(run_dates), 1800, 5400),
    avgPaceMoving = runif(length(run_dates), 5, 7),
    avgSpeedMoving = runif(length(run_dates), 2.5, 3.5),
    avgHeartRateMoving = runif(length(run_dates), 130, 160),
    file = paste0("test_", seq_len(length(run_dates)), ".tcx"),
    year = format(run_dates, "%Y"),
    month = format(run_dates, "%m"),
    total_elevation_gain = runif(length(run_dates), 20, 100)
  )
  result <- suppressWarnings(compute_readiness(hd, s, before = today))
  # compute_readiness ska inkludera today i resultatet när before = today
  if (nrow(result) > 0) {
    expect_true(today %in% result$date,
      info = "compute_readiness ska inkludera today när before = today"
    )
  }
})
