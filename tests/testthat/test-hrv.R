# Tests for R/hrv.R: one HRV value per night, two measures that never mix.

.hrv_file <- function(dir, date, times, ms) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  samples <- Map(function(t, x) list(date = t, qty = x, source = "AW"), times, ms)
  jsonlite::write_json(
    list(metric = basename(dir), date = date, units = "ms", samples = unname(samples)),
    file.path(dir, paste0(date, ".json")),
    auto_unbox = TRUE
  )
}

.sleep_hours <- function(date, start, end) {
  day <- as.Date(date)
  dplyr::bind_rows(
    tibble::tibble(date = day, metric = "sleep_sleepStart", value = start),
    tibble::tibble(date = day, metric = "sleep_sleepEnd", value = end)
  )
}

# The night values of one directory of files.
.nights <- function(dir, sleep, ...) {
  v <- .hrv_night_values(.read_hrv_samples(dir), .sleep_windows(sleep), ...)
  stats::setNames(round(v$value, 1), v$date)
}

.no_sleep <- .sleep_hours(character(), numeric(), numeric())

test_that("only measurements between falling asleep and waking count", {
  dir <- withr::local_tempdir()
  .hrv_file(
    dir, "2026-11-05",
    paste("2026-11-05", c("00:10:00", "03:00:00", "05:00:00", "07:30:00"), "+0100"),
    c(500, 40, 90, 500)
  )
  # The mean is taken on the log scale: sqrt(40 * 90).
  expect_identical(
    .nights(dir, .sleep_hours("2026-11-05", 0.5, 7)), c("2026-11-05" = 60)
  )
})

test_that("a night over midnight takes measurements from two files", {
  dir <- withr::local_tempdir()
  .hrv_file(
    dir, "2026-11-04", paste("2026-11-04", c("22:00:00", "23:30:00"), "+0100"),
    c(500, 40)
  )
  .hrv_file(dir, "2026-11-05", "2026-11-05 02:00:00 +0100", 90)
  expect_identical(
    .nights(dir, .sleep_hours("2026-11-05", 23, 7)), c("2026-11-05" = 60)
  )
})

test_that("a night without sleep data uses 01-05 once it has passed", {
  dir <- withr::local_tempdir()
  .hrv_file(
    dir, "2026-11-05",
    paste("2026-11-05", c("00:30:00", "02:00:00", "04:00:00", "06:00:00"), "+0100"),
    c(500, 40, 90, 500)
  )
  # The last measurement of all is from before 05:00.
  .hrv_file(dir, "2026-11-06", "2026-11-06 02:00:00 +0100", 40)
  at <- function(time) as.POSIXct(paste("2026-11-06", time), tz = .hrv_tz)
  expect_identical(
    .nights(dir, .no_sleep, now = at("04:30")), c("2026-11-05" = 60)
  )
  both <- c("2026-11-05" = 60, "2026-11-06" = 40)
  expect_identical(.nights(dir, .no_sleep, now = at("08:00")), both)
  # Long afterwards, when nothing more was ever measured.
  expect_identical(.nights(dir, .no_sleep), both)
})

test_that("the nights when the clocks change keep their clock times", {
  dir <- withr::local_tempdir()
  # Forward 2026-03-29 at 02:00, back 2026-10-25 at 03:00. Awake at 06:30.
  .hrv_file(
    dir, "2026-03-29",
    c(
      "2026-03-29 00:30:00 +0100", "2026-03-29 05:30:00 +0200",
      "2026-03-29 06:30:00 +0200"
    ),
    c(40, 90, 500)
  )
  .hrv_file(
    dir, "2026-10-25",
    c(
      "2026-10-25 02:30:00 +0200", "2026-10-25 05:30:00 +0100",
      "2026-10-25 06:30:00 +0100"
    ),
    c(40, 90, 500)
  )
  sleep <- .sleep_hours(c("2026-03-29", "2026-10-25"), 0, 6)
  expect_identical(
    .nights(dir, sleep), c("2026-03-29" = 60, "2026-10-25" = 60)
  )
})

test_that("the day's mean that some exports added is not a measurement", {
  dir <- withr::local_tempdir()
  at <- paste("2026-02-05", c("00:00:00", "02:00:00", "04:00:00"), "+0100")
  .hrv_file(dir, "2026-02-05", at, c(65, 40, 90))
  expect_equal(nrow(.read_hrv_samples(dir)), 2)
  # A real measurement can fall at midnight too.
  .hrv_file(dir, "2026-02-05", at, c(30, 40, 90))
  expect_equal(nrow(.read_hrv_samples(dir)), 3)
  # Not when the others are timed to the second.
  .hrv_file(dir, "2026-02-05", sub("02:00:00", "02:00:17", at), c(30, 40, 90))
  expect_equal(nrow(.read_hrv_samples(dir)), 2)
  # An export of daily means holds nothing else.
  .hrv_file(dir, "2026-02-05", at[1], 65)
  expect_equal(nrow(.read_hrv_samples(dir)), 0)
})

# --- The series and the judgement ---------------------------------------------

.rows <- function(measure, dates, value) {
  tibble::tibble(
    date = dates, metric = .hrv_metrics[[measure]], value = value, source = "AW"
  )
}
.switch <- as.Date("2026-09-26")

# SDNN all along at one level, RMSSD from the change at another.
.two_measures <- function(sdnn = 80, rmssd = 40, days = 40) {
  before <- seq(.switch - 60, .switch - 1, by = "day")
  after <- seq(.switch, by = "day", length.out = days)
  wobble <- function(dates) exp(0.1 * (-1)^as.integer(dates))
  dplyr::bind_rows(
    .rows("SDNN", c(before, after), sdnn * wobble(c(before, after))),
    .rows("RMSSD", after, rmssd * wobble(after))
  )
}

test_that("RMSSD is used from its first night and SDNN only before it", {
  hd <- .two_measures()
  hd <- hd[!(hd$metric == .hrv_metrics[["RMSSD"]] & hd$date == .switch + 5), ]
  s <- .hrv_series(hd)
  expect_identical(s$measure == "RMSSD", s$date >= .switch)
  expect_false((.switch + 5) %in% s$date) # missing, not filled with SDNN
  expect_equal(anyDuplicated(s$date), 0)
  expect_true(all(.hrv_series(hd[0, ])$measure == "RMSSD"))
})

test_that("no window mixes the two measures", {
  a <- .hrv_assessment(.two_measures())
  # Levels a factor two apart: any mixture would leave its measure's band.
  level <- ifelse(a$hrv_measure == "RMSSD", 40, 80)
  for (col in c("hrv_7d", "hrv_base", "hrv_low", "hrv_high")) {
    ok <- is.na(a[[col]]) | abs(log(a[[col]] / level)) < 0.15
    expect_true(all(ok), info = col)
  }
  # And the values of one measure do not depend on the other at all.
  b <- .hrv_assessment(.two_measures(sdnn = 200))
  after <- a$date >= .switch
  expect_equal(a[after, ], b[after, ])
})

test_that("HRV is not judged until the new measure has a baseline", {
  a <- .hrv_assessment(.two_measures())
  judged <- a$date[a$date >= .switch & !is.na(a$hrv_z)]
  # 14 nights of baseline and then the 7 days that are judged.
  expect_identical(min(judged), .switch + 20)
  expect_false(is.na(a$hrv_z[a$date == .switch - 1]))
})

test_that("a week needs four nights", {
  hd <- .two_measures()
  today <- .switch + 39
  gone <- function(n) {
    hd[!(hd$metric == .hrv_metrics[["RMSSD"]] & hd$date < today &
      hd$date >= today - n), ]
  }
  z <- function(d) {
    a <- .hrv_assessment(d)
    a$hrv_z[a$date == today]
  }
  expect_false(is.na(z(gone(3))))
  expect_true(is.na(z(gone(4))))
})

test_that("one bad night is not a flag, a bad week is", {
  hd <- .two_measures()
  today <- .switch + 39
  drop <- function(nights, factor) {
    low <- hd$metric == .hrv_metrics[["RMSSD"]] & hd$date > today - nights
    hd$value[low] <- hd$value[low] * factor
    a <- .hrv_assessment(hd)
    a$hrv_z[a$date == today]
  }
  expect_gt(drop(1, 0.8), -.hrv_zone_sd)
  expect_lt(drop(7, 0.8), -.hrv_zone_sd)
  expect_equal(.score_hrv(c(-1, -0.5, 0, 0.5)), c(0, 50, 75, 100))
})

test_that("a reader of one day gets that day's measure", {
  hd <- .two_measures()
  level <- function(on) {
    h <- .with_one_hrv(hd, on)
    round(exp(mean(log(h$value[h$metric == "hrv"]))))
  }
  expect_equal(level(.switch - 1), 80)
  expect_equal(level(.switch), 40)
  expect_equal(level(NULL), 40)
  expect_equal(nrow(.with_one_hrv(hd, .switch - 1)), 60)
})

test_that("report_metric names the measure on every row", {
  data <- traning_data(
    summaries = tibble::tibble(sessionStart = as.POSIXct(character())),
    health_daily = .two_measures()
  )
  r <- report_metric(data, "hrv", n = 41)
  expect_named(r, c("Datum", "Värde", "Mått"))
  expect_identical(unique(r$`Mått`), c("RMSSD", "SDNN"))
})

test_that("the import computes whole series of night values", {
  root <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = root)
  dir.create(file.path(root, "cache"))
  canonical <- file.path(root, "kristian", "health_export", "canonical")
  sdnn <- file.path(canonical, "heart_rate_variability")
  rmssd <- file.path(canonical, "heart_rate_variability_rmssd")
  at <- function(d) paste(d, c("02:00:00", "04:00:00", "12:00:00"), "+0100")
  .hrv_file(sdnn, "2026-11-04", at("2026-11-04"), c(40, 90, 500))
  .hrv_file(rmssd, "2026-11-05", at("2026-11-05"), c(20, 45, 500))
  # An old cache where a day holds its first measurement.
  health_daily <- .rows("SDNN", as.Date(c("2026-11-03", "2026-11-04")), 500)
  save(health_daily, file = file.path(root, "cache", "health_daily.RData"))

  suppressMessages(import_health_export(
    path = file.path(rmssd, "2026-11-05.json"), verbose = FALSE
  ))
  h <- load_health_data()
  expect_equal(h$value, c(60, 30))
  expect_identical(h$metric, unname(.hrv_metrics[c("SDNN", "RMSSD")]))
})

.hrv_export <- function(path, times, ms, name = "heart_rate_variability") {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  samples <- Map(function(t, x) list(date = t, qty = x, source = "AW"), times, ms)
  metric <- list(name = name, units = "ms", data = unname(samples))
  jsonlite::write_json(
    list(data = list(metrics = list(metric))), path,
    auto_unbox = TRUE
  )
}

test_that("an export without canonical files gives night values", {
  root <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = root)
  dir.create(file.path(root, "cache"))
  hae <- file.path(root, "kristian", "health_export")
  import <- function(...) {
    suppressMessages(import_health_export(..., verbose = FALSE))
    h <- load_health_data()
    stats::setNames(h$value, h$date)
  }
  at <- function(d) paste(d, c("02:00:00", "04:00:00", "12:00:00"), "+0100")

  .hrv_export(
    file.path(hae, "metrics", "heart_rate_variability_a.json"),
    at("2026-11-04"), c(40, 90, 500)
  )
  expect_equal(import(), c("2026-11-04" = 60))

  # A later import of another day keeps the night, a second export of the
  # same measurements changes nothing, and the canonical file wins its day.
  .hrv_export(
    file.path(hae, "metrics", "HealthAutoExport-b.json"),
    c(at("2026-11-04")[1], at("2026-11-05")), c(40, 1, 1, 1)
  )
  .hrv_file(
    file.path(hae, "canonical", "heart_rate_variability"), "2026-11-05",
    at("2026-11-05"), c(20, 45, 500)
  )
  expect_equal(import(), c("2026-11-04" = 60, "2026-11-05" = 30))

  # A file given by path need not lie in metrics/.
  elsewhere <- file.path(root, "old.json")
  .hrv_export(elsewhere, at("2026-11-06"), c(40, 90, 500))
  expect_equal(import(path = elsewhere)[["2026-11-06"]], 60)
})
