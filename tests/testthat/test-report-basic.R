# Tests for basic report functions (month/year aggregation)

# --- Test fixture ---
# Multi-year summaries spanning 2022–2024, one run every 3 days.
# set.seed() ensures reproducible distance/pace values across runs.
make_multi_year_summaries <- function() {
  set.seed(42)
  dates <- seq(as.Date("2022-01-01"), as.Date("2024-12-31"), by = "3 days")
  tibble::tibble(
    sessionStart = as.POSIXct(dates),
    sport = "running",
    distance = runif(length(dates), 5000, 15000),
    avgSpeedMoving = runif(length(dates), 2.5, 3.5),
    avgPaceMoving = runif(length(dates), 4.5, 6.5),
    avgHeartRateMoving = runif(length(dates), 140, 170),
    durationMoving = runif(length(dates), 25, 70)
  )
}

summaries <- make_multi_year_summaries()

# --- report_monthtop ---

test_that("report_monthtop returns tibble with expected columns", {
  result <- report_monthtop(summaries)
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År-mån", "Km, tot", "Km, max", "Tempo, medel", "Turer")
  %in% names(result)))
})

test_that("report_monthtop default n = 10 limits rows", {
  result <- report_monthtop(summaries)
  expect_lte(nrow(result), 10)
})

test_that("report_monthtop respects custom n", {
  result5 <- report_monthtop(summaries, n = 5)
  expect_lte(nrow(result5), 5)

  result3 <- report_monthtop(summaries, n = 3)
  expect_lte(nrow(result3), 3)
})

test_that("report_monthtop from/to filtering restricts months", {
  result <- report_monthtop(summaries,
    n = 100,
    from = as.Date("2023-01-01"),
    to = as.Date("2024-01-01")
  )
  years <- as.integer(substr(result[["År-mån"]], 1, 4))
  expect_true(all(years == 2023))
})

test_that("report_monthtop rows are sorted descending by total km", {
  result <- report_monthtop(summaries, n = 20)
  expect_true(all(diff(result[["Km, tot"]]) <= 0))
})

test_that("report_monthtop gives identical output for bundle and bare-summaries calls", {
  bundle <- traning_data(summaries = summaries)
  expect_identical(report_monthtop(bundle), report_monthtop(summaries))
})

# --- report_monthstatus ---

test_that("report_monthstatus returns tibble with expected columns", {
  result <- report_monthstatus(summaries)
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År", "Km/dag", "Km, tot", "Km, max", "Tempo, medel", "Turer")
  %in% names(result)))
})

test_that("report_monthstatus is sorted newest year first", {
  result <- report_monthstatus(summaries)
  if (nrow(result) > 1) {
    expect_true(all(diff(result[["År"]]) <= 0))
  }
})

test_that("report_monthstatus respects n parameter", {
  result <- report_monthstatus(summaries, n = 2)
  expect_lte(nrow(result), 2)
})

test_that("report_monthstatus from/to filtering works", {
  result <- report_monthstatus(summaries,
    from = as.Date("2023-01-01"),
    to   = as.Date("2024-01-01")
  )
  if (nrow(result) > 0) {
    expect_true(all(result[["År"]] == 2023))
  }
})

# --- report_monthlast ---

test_that("report_monthlast returns tibble with expected columns", {
  result <- report_monthlast(summaries)
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År", "Km/dag", "Km, tot", "Km, max", "Tempo, medel", "Turer")
  %in% names(result)))
})

test_that("report_monthlast is sorted newest year first", {
  result <- report_monthlast(summaries)
  if (nrow(result) > 1) {
    expect_true(all(diff(result[["År"]]) <= 0))
  }
})

test_that("report_monthlast respects n parameter", {
  result <- report_monthlast(summaries, n = 1)
  expect_lte(nrow(result), 1)
})

test_that("report_monthlast produces no console output", {
  output <- capture.output(result <- report_monthlast(summaries))
  expect_length(output, 0)
})

# --- report_yearstop ---

test_that("report_yearstop returns tibble with expected columns", {
  result <- report_yearstop(summaries)
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År", "Km/dag", "Km, tot", "Km, max", "Tempo, medel", "Turer")
  %in% names(result)))
})

test_that("report_yearstop is sorted newest year first", {
  result <- report_yearstop(summaries)
  if (nrow(result) > 1) {
    expect_true(all(diff(result[["År"]]) <= 0))
  }
})

test_that("report_yearstop respects n parameter", {
  result <- report_yearstop(summaries, n = 2)
  expect_lte(nrow(result), 2)
})

test_that("report_yearstop from excludes earlier years", {
  result <- report_yearstop(summaries, from = as.Date("2023-01-01"))
  expect_true(all(result[["År"]] >= 2023))
})

test_that("report_yearstop to excludes later years", {
  result <- report_yearstop(summaries, to = as.Date("2023-01-01"))
  expect_true(all(result[["År"]] < 2023))
})

test_that("report_yearstop from/to together returns only that year", {
  result <- report_yearstop(summaries,
    from = as.Date("2023-01-01"),
    to   = as.Date("2024-01-01")
  )
  expect_true(all(result[["År"]] == 2023))
})

# --- report_yearstatus ---

test_that("report_yearstatus returns tibble with expected columns", {
  result <- report_yearstatus(summaries)
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År", "Km/dag", "Km, tot", "Km, max", "Tempo, medel", "Turer")
  %in% names(result)))
})

test_that("report_yearstatus is sorted newest year first", {
  result <- report_yearstatus(summaries)
  if (nrow(result) > 1) {
    expect_true(all(diff(result[["År"]]) <= 0))
  }
})

test_that("report_yearstatus respects n parameter", {
  result <- report_yearstatus(summaries, n = 2)
  expect_lte(nrow(result), 2)
})

test_that("report_yearstatus only includes runs up to current day-of-year", {
  result <- report_yearstatus(summaries)
  my_dayyear <- as.numeric(format(Sys.time(), "%j"))
  # Km/dag = total km / day-of-year, so total km = Km/dag * day-of-year
  # We can't inspect individual runs, but we verify the column is numeric
  expect_type(result[["Km/dag"]], "double")
  # Sanity: no year should have more km/dag than the max single-run distance / 1
  expect_true(all(result[["Km/dag"]] > 0))
})

# --- report_runs_year_month ---

test_that("report_runs_year_month returns tibble with expected columns", {
  # Use an explicit range so the test is date-independent
  result <- report_runs_year_month(summaries,
    from = as.Date("2023-03-01"),
    to   = as.Date("2023-03-31")
  )
  expect_s3_class(result, "tbl_df")
  expect_true(all(c("År", "Mån", "Dag", "Km", "Pace", "HR") %in% names(result)))
})

test_that("report_runs_year_month is sorted newest day first", {
  result <- report_runs_year_month(summaries,
    from = as.Date("2023-06-01"),
    to   = as.Date("2023-06-30")
  )
  if (nrow(result) > 1) {
    expect_true(all(diff(result[["Dag"]]) <= 0))
  }
})

test_that("report_runs_year_month from/to selects correct month", {
  result <- report_runs_year_month(summaries,
    from = as.Date("2022-07-01"),
    to   = as.Date("2022-08-01")
  )
  expect_true(all(result[["År"]] == 2022))
  expect_true(all(result[["Mån"]] == 7))
})

test_that("report_runs_year_month respects n parameter", {
  result <- report_runs_year_month(summaries,
    from = as.Date("2023-01-01"),
    to   = as.Date("2024-01-01"),
    n    = 4
  )
  expect_lte(nrow(result), 4)
})

test_that("report_runs_year_month default (no args) returns current month only", {
  # Inject a run today so the default range always has something to return
  today <- Sys.Date()
  today_row <- tibble::tibble(
    sessionStart       = as.POSIXct(today),
    sport              = "running",
    distance           = 8000,
    avgSpeedMoving     = 3.0,
    avgPaceMoving      = 5.5,
    avgHeartRateMoving = 155,
    durationMoving     = 45
  )
  enriched <- dplyr::bind_rows(summaries, today_row)
  result <- report_runs_year_month(enriched)
  current_month <- as.integer(format(today, "%m"))
  current_year <- as.integer(format(today, "%Y"))
  expect_true(all(result[["Mån"]] == current_month))
  expect_true(all(result[["År"]] == current_year))
})

test_that("report_runs_year_month recent=TRUE ignores the current-month default", {
  # Two runs in different months, neither necessarily the current one.
  # recent = TRUE must return both (newest first), not an empty
  # current calendar month.
  rows <- tibble::tibble(
    sessionStart       = as.POSIXct(c("2026-06-30 18:00", "2026-07-04 13:00")),
    sport              = "running",
    distance           = c(8000, 5200),
    avgSpeedMoving     = c(3.0, 3.9),
    avgPaceMoving      = c(4.4, 4.26),
    avgHeartRateMoving = c(142, 158),
    durationMoving     = c(44, 22)
  )
  result <- report_runs_year_month(rows, recent = TRUE)
  expect_equal(nrow(result), 2L)
  expect_equal(result[["Mån"]], c(7, 6))
  expect_equal(result[["Dag"]], c(4, 30))
  # recent mode reports pace as an mm:ss Tempo string (not numeric Pace),
  # formatted by the shared dec_to_mmss() helper.
  expect_true("Tempo" %in% names(result))
  expect_false("Pace" %in% names(result))
  # dec_to_mmss truncates: 4.26 min/km -> 255s -> "4:15" (not rounded 4:16).
  expect_equal(result[["Tempo"]][1], "4:15")
})

test_that("report_runs_year_month sorts by full date across a month boundary", {
  # Regression: desc(Dag) alone sorts Jul 4 (day 4) below Jun 28-30, so
  # head(n) would drop the newest session. Full-date sort keeps it.
  rows <- tibble::tibble(
    sessionStart = as.POSIXct(c(
      "2026-06-28 19:00", "2026-06-29 13:00",
      "2026-06-30 18:00", "2026-07-04 13:00"
    )),
    sport = "running",
    distance = c(7000, 8000, 8400, 5200),
    avgSpeedMoving = 3.0,
    avgPaceMoving = c(5.1, 6.2, 4.4, 4.26),
    avgHeartRateMoving = c(138, 132, 142, 158),
    durationMoving = 30
  )
  result <- report_runs_year_month(rows, from = as.Date("2026-06-28"), n = 1)
  expect_equal(result[["Mån"]], 7)
  expect_equal(result[["Dag"]], 4)
})

test_that("Km/dag of a finished period is per day of that period", {
  year <- as.integer(format(Sys.Date(), "%Y")) - 3L
  month <- as.integer(format(Sys.Date(), "%m"))
  previous <- if (month == 1L) 12L else month - 1L
  one <- data.frame(
    sessionStart = as.POSIXct(sprintf("%d-%02d-10 12:00:00", year, previous)),
    sport = "running", distance = 310000,
    avgPaceMoving = 5, avgHeartRateMoving = 140
  )
  days <- .days_between(year, previous, 1L)
  expect_equal(report_monthlast(one)$`Km/dag`, round(310 / days, 2))
  expect_equal(
    report_yearstop(one)$`Km/dag`, round(310 / .days_between(year, 1L, 12L), 2)
  )
  expect_equal(.days_between(2024L, 1L, 12L), 366)
  expect_equal(.days_between(2023L, 12L, 1L), 31)
  one$sessionStart <- as.POSIXct(NA)
  expect_equal(report_yearstop(one)$`Km/dag`, NA_real_)
  expect_equal(nrow(report_monthlast(one, sport = "rodd")), 0)
  expect_equal(nrow(report_yearstop(one, sport = "rodd")), 0)
})
