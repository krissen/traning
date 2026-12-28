# Invariant matrix for the shared state line (docs/dev/notify-stance.md):
# status x quality x TSB band x CTL trend x day type.

go_cue <- "bra läge|tävling|[Ff]orm på topp|skarpare"
hold_cue <- paste0(
  "Gul|Röd|[Vv]ila eller|överväg vila|lugnt i morgon|avvakta|",
  "kan inte bedömas"
)
leak <- "\\bpartial\\b|\\bminimal\\b|\\bfull\\b|\\bNA\\b|CTL|TSB"

test_that(".day_stance: go only on a rested Grön rest day", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA), tsb = c(20, 0, -10, -30, NA),
    rest_day = c(TRUE, FALSE), stringsAsFactors = FALSE
  )
  g$stance <- mapply(.day_stance, g$status, g$tsb, g$rest_day)
  expect_true(all(g$stance %in% c("gasa", "håll", "lugnt", "okänt")))
  go <- g[g$stance == "gasa", ]
  expect_equal(nrow(go), 1)
  expect_equal(c(go$status, go$tsb, go$rest_day), c("Grön", "20", "TRUE"))
  expect_true(all(g$stance[g$status %in% "Röd" | g$tsb %in% -30] == "lugnt"))
})

test_that("no state line mixes hold-back and go-hard cues or leaks jargon", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA),
    quality = c("full", "partial", "minimal", NA),
    tsb = c(20, 0, -10, -30, NA), ctl_rising = c(TRUE, FALSE),
    ctl_held = c(TRUE, FALSE), rest_day = c(TRUE, FALSE), stringsAsFactors = FALSE
  )
  for (i in seq_len(nrow(g))) {
    x <- g[i, ]
    local_mocked_bindings(.day_load = function(...) {
      list(tsb = x$tsb, ctl_rising = x$ctl_rising, ctl_held = x$ctl_held)
    })
    txt <- .day_state_line(NULL, NULL, as.Date("2026-05-08"),
      readiness = list(status = x$status, score = 43, kvalitet = x$quality),
      rest_day = x$rest_day
    ) %||% ""
    cell <- paste(c(unlist(x), txt), collapse = " | ")
    go <- grepl(go_cue, txt)
    expect_false(go && grepl(hold_cue, txt), info = cell)
    expect_false(grepl(leak, txt), info = cell)
    if (x$status %in% c("Gul", "Röd")) expect_false(go, info = cell)
    if (!x$rest_day || !x$ctl_held) expect_false(go, info = cell)
  }
})

test_that("one rest day in a build-up still reads as building", {
  today <- as.Date("2026-05-08")
  # Six weeks of steadily longer daily runs, then a rest day.
  days <- today - (42:1)
  s <- tibble::tibble(
    sessionStart = as.POSIXct(paste(days, "12:00"), tz = "UTC"),
    sport = "running", distance = 8000,
    avgHeartRateMoving = 145,
    durationMoving = as.difftime(seq(20, 110, length.out = 42), units = "mins")
  )
  load <- .day_load(s, NULL, today, hr_max = 185, hr_rest = 50)
  expect_true(load$tsb < -5 && load$tsb >= -20)
  expect_true(load$ctl_rising)
  expect_true(load$ctl_held)
  expect_identical(
    .day_state_line(s, NULL, today,
      hr_max = 185, hr_rest = 50,
      rest_day = TRUE
    ),
    "Träningen bygger upp formen."
  )
})

test_that("CTL held allows a fall of two points, no more", {
  expect_true(.ctl_held(-2))
  expect_false(.ctl_held(-2.1))
})

test_that("the Z2 line never urges hard work", {
  expect_no_match(.line_z2_trap(0.4), go_cue)
})

# Morning push: status x quality x ACWR band x acute-volume flag.
recovery_claim <- "bra återhämtning|utvilad|inte sämre än vanligt"

test_that("the whole morning push keeps the same invariants", {
  today <- as.Date("2026-05-11")
  hd <- tibble::tibble(
    metric = "heart_rate_variability", date = today - (6:0),
    value = 70:64, source = "AW"
  )
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-05-09 10:00", tz = "UTC"),
    sport = "cycling", distance = 5000
  )
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA),
    quality = c("full", "partial", "minimal", NA),
    acwr = c(0.7, 1.0, 1.4, 1.7), load_flag = c(TRUE, FALSE),
    stringsAsFactors = FALSE
  )
  local_mocked_bindings(.alcohol_notification_lines = function(...) character())
  for (i in seq_len(nrow(g))) {
    x <- g[i, ]
    local_mocked_bindings(
      compute_acwr = function(...) tibble::tibble(date = today, acwr = x$acwr),
      .readiness_for_insight = function(...) {
        list(
          row = data.frame(
            date = today, readiness_status = x$status, readiness_score = 55,
            data_quality = x$quality, sleep_total = 6, resting_hr = 55,
            rhr_deviation = 0, hrv_ms = 64, hrv_7d = 60, hrv_base = 67,
            hrv_low = 62, hrv_high = 72, hrv_score = 50, sleep_score = 50,
            rhr_score = 50, trimp_score = 50, tsb = 12,
            load_flag = x$load_flag, trimp_yesterday = 156, atl = 55
          ),
          sleep_7d = 7
        )
      }
    )
    txt <- health_insight_readiness(traning_data(s, health_daily = hd),
      on_date = today
    )$prosa
    cell <- paste(c(unlist(x), txt), collapse = " | ")
    expect_false(grepl(go_cue, txt), info = cell)
    expect_false(grepl("\\bpartial\\b|\\bminimal\\b|\\bNA\\b", txt), info = cell)
    expect_false(grepl("ACWR|TRIMP|ATL|TSB|CTL", txt), info = cell)
    expect_false(grepl(recovery_claim, txt), info = cell)
    if (!x$status %in% c("Gul", "Röd")) {
      expect_false(grepl("ta det lugnt", txt), info = cell)
    }
    if (x$load_flag) expect_no_match(txt, "% av fyraveckorssnittet\\.")
  }
})

test_that("the alcohol all-clear is dropped beside Gul and Röd", {
  local_mocked_bindings(compute_alcohol_deviation = function(...) {
    data.frame(label = "HRV", value = 60, flagged = FALSE)
  })
  night <- data.frame(
    date = as.Date("2026-05-11"), alcohol_share = 0.1,
    alcohol_logging_active = TRUE, alcohol_night_units = 2,
    alcohol_standardglas = 2, alcohol_kcal = 200,
    alcohol_kcal_estimated = FALSE
  )
  line <- function(status) {
    .insight_alcohol_line(night, NULL, "2026-05-11", status = status)
  }
  expect_match(line("Grön"), "inte sämre än vanligt")
  expect_no_match(line("Gul"), "inte sämre")
  expect_no_match(line("Röd"), "inte sämre")
})
