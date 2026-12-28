# Invariant matrix for every notification R builds (docs/dev/notify-stance.md):
# notification type x state. Each cell is within the length limit and passes a
# mechanical language check. The check does not replace reading the texts.

limit <- 255
phone_length <- function(x) {
  p <- utf8ToInt(enc2utf8(x))
  length(p) + sum(p > 0xFFFF)
}
# Em dash, spaced en dash, glued percent sign, two spaces, leaked enum values,
# load abbreviations and the home-made terms this replaced.
defect <- paste0(
  "\u2014|\\s\u2013\\s|[0-9]%|  |\\b(partial|minimal|NA|NaN|NULL)\\b|",
  "\\b(CTL|TSB|ACWR|TRIMP|ATL)\\b|\\bvs\\b|baseline|\\b7d\\b|\u21d2|",
  "Mellanzon-andel|Alternativt:|Race-pace|Tyngdpunkt|",
  # Time adverbs are written as two words.
  "\\b(?i:idag|imorgon|imorron|ig\u00e5r|ikv\u00e4ll|imorse|inatt)\\b"
)
expect_clean <- function(txt, cell) {
  if (length(txt) == 0 || !nzchar(txt)) {
    return(invisible())
  }
  info <- paste(c(unlist(cell), txt), collapse = " | ")
  expect_lte(phone_length(txt), limit, label = info)
  expect_false(grepl(defect, txt, perl = TRUE), info = info)
}

day <- as.Date("2026-05-11") # a Monday, so the weekly recap is in

session <- function(date, sport, km, mins, hr = 150, hour = 8) {
  tibble::tibble(
    sessionStart = as.POSIXct(sprintf("%s %02d:00", date, hour), tz = "UTC"),
    sport = sport, distance = km * 1000,
    avgHeartRateMoving = hr, avgPaceMoving = 5.5,
    durationMoving = as.difftime(mins, units = "mins"),
    garmin_hrTimeInZone_1 = 600, garmin_hrTimeInZone_2 = 600,
    garmin_hrTimeInZone_3 = 2400, garmin_hrTimeInZone_4 = 100,
    garmin_hrTimeInZone_5 = 0
  )
}
# A day with as much in it as a day can have, on top of a hard week.
heavy <- dplyr::bind_rows(
  session(day, "running", 24.4, 150, 172, 7),
  session(day, "cycling", 45.2, 130, 140, 11),
  session(day, "paddelsporter", 26.0, 365, 130, 13),
  session(day, "walking", 12.3, 180, 105, 20),
  session(day, "strength", 0, 55, 120, 21),
  session(day - 1:6, "running", 14, 75, 172),
  session(day - 8:13, "cycling", 30, 90, 160)
)
light <- session(day, "walking", 1.8, 25, 100)

verdicts <- expand.grid(
  status = c("Grön", "Gul", "Röd", NA),
  quality = c("full", "partial", "minimal"),
  tsb = c(20, 0, -10, -30, NA), stringsAsFactors = FALSE
)
fake_load <- function(tsb) {
  function(...) list(tsb = tsb, ctl_rising = FALSE, ctl_held = TRUE)
}
fake_readiness <- function(x) {
  function(...) {
    list(
      status = x$status, score = 43, kvalitet = x$quality, components = list()
    )
  }
}

test_that("day summary: every day type and verdict", {
  hd <- tibble::tibble(metric = "x", date = day, value = 1)
  for (i in seq_len(nrow(verdicts))) {
    x <- verdicts[i, ]
    local_mocked_bindings(
      .day_load = fake_load(x$tsb),
      health_insight_readiness = fake_readiness(x)
    )
    for (s in list(heavy = heavy, light = light, run = heavy[1, ])) {
      for (correction in c(FALSE, TRUE)) {
        args <- list(s,
          date = day, hr_max = 185, hr_rest = 50, health_daily = hd
        )
        if (correction) args$correction <- TRUE
        txt <- suppressMessages(do.call(day_summary_prose, args))
        expect_clean(txt, x)
        if (correction) expect_match(txt, "^Rättad summering\\.")
      }
    }
    # A day without sessions.
    txt <- suppressMessages(day_summary_prose(heavy,
      date = day + 3, hr_max = 185, hr_rest = 50, health_daily = hd
    ))
    expect_clean(txt, x)
  }
})

test_that("day summary: a day that may lack sessions", {
  long <- paste(
    "Passdata från Apple Health har inte kommit in sedan 30 september,",
    "medan hälsodata fortsätter komma in, troligen på grund av en trasig",
    "automation. Passdata från Apple Health går inte att verifiera, så",
    "underlaget kan vara ofullständigt."
  )
  local_mocked_bindings(.day_freshness_guard = function(...) list(prose = long))
  txt <- suppressMessages(day_summary_prose(light,
    date = Sys.Date(), health_daily = tibble::tibble()
  ))
  expect_clean(txt, "hedge")
  expect_match(txt, "^Inga registrerade pass")
})

test_that("session: every run type and verdict", {
  types <- c(
    "recovery", "endurance", "long", "tempo", "threshold_intervals",
    "vo2max", "race_pace", "race", "fartlek", "hill"
  )
  for (type in types) {
    for (i in seq_len(nrow(verdicts))) {
      x <- verdicts[i, ]
      for (zone in c("Z1", "Z2", "Z3")) {
        local_mocked_bindings(
          .day_load = fake_load(x$tsb),
          classify_session = function(...) list(type = type, zone = zone)
        )
        txt <- suppressMessages(session_prose(heavy,
          on_date = day, hr_max = 185, hr_rest = 50,
          readiness = fake_readiness(x)()
        ))
        expect_clean(txt, c(type, zone, unlist(x)))
      }
    }
  }
})

test_that("every alternative-training and week sentence is clean", {
  classes <- paste(
    rep(c("low", "moderate", "hard", "nohr"), each = 4),
    c("short", "medium", "long", "very_long"),
    sep = "_"
  )
  for (cls in classes) {
    for (modality in c("aerobic", "other")) {
      for (cost in c("low", "moderate", "high")) {
        for (sport in c("walking", "strength", "paddelsporter")) {
          alt <- list(
            class = cls, modality = modality, sport = sport,
            duration_min = 365, recovery_cost = cost,
            intensity = sub("_.*", "", cls), confidence = "high",
            hr_reliability = "continuous"
          )
          txt <- .day_alt_purpose_line(alt)
          for (wording in txt) expect_clean(wording, c(cls, modality, cost))
        }
      }
    }
  }
})

# Morning push: everything at once, long lines and all.
full_row <- function(x) {
  data.frame(
    date = day, readiness_status = x$status, readiness_score = 100,
    data_quality = x$quality, sleep_total = 5.1, resting_hr = 97,
    rhr_deviation = 43, hrv_ms = 121, hrv_7d = 141, hrv_base = 167,
    hrv_low = 162, hrv_high = 172, hrv_score = 20, sleep_score = 20,
    rhr_score = 20, trimp_score = 20, tsb = -32.4, hrv_flag = x$flag,
    sleep_flag = x$flag, rhr_flag = x$flag, load_flag = x$flag,
    trimp_yesterday = 1256, atl = 155, wrist_temp = 37.9,
    wrist_temp_deviation = 1.55, wrist_temp_flag = x$flag,
    wrist_temp_score = 20
  )
}
night <- c(
  paste(
    "I går: 12,3 glas (10,2 standardglas), 1 436 kcal från alkoholen",
    "(beräknat). Det motsvarar 45 procent av din genomsnittliga",
    "dygnsförbrukning. I dag: vilopuls 12 bpm högre, sömn 2 h kortare,",
    "HRV 38 ms mot 61 på alkoholfria nätter."
  ),
  paste(
    "Alkohol förra veckan: 11 101 kcal, fördelat på 4 kvällar. Det motsvarar",
    "25 procent av veckans energiförbrukning. 3 alkoholfria dagar."
  )
)
weekly <- paste(
  "Förra veckan: 185 km över 4 sporter (cykling 100, löpning 54, gång 21,",
  "paddling 10). Belastningen var 115 % högre än vecka 50."
)

test_that("morning push: status x quality x flags x ACWR band", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA),
    quality = c("full", "partial", "minimal"),
    flag = c(TRUE, FALSE), acwr = c(0.7, 1.0, 1.4, 1.7),
    stringsAsFactors = FALSE
  )
  local_mocked_bindings(
    .alcohol_notification_lines = function(...) night,
    .weekly_line_for_date = function(...) weekly
  )
  for (i in seq_len(nrow(g))) {
    x <- g[i, ]
    local_mocked_bindings(
      compute_acwr = function(...) tibble::tibble(date = day, acwr = x$acwr),
      .readiness_for_insight = function(...) {
        list(row = full_row(x), sleep_7d = 7)
      }
    )
    res <- health_insight_readiness(
      traning_data(heavy, health_daily = tibble::tibble()),
      on_date = day
    )
    expect_clean(res$prosa, x)
    # The form, or why there is none, and last night are always in.
    expect_match(res$prosa, "^Dagsform")
    expect_match(res$prosa, "I går: 12,3 glas.*1 436 kcal")
    if (x$flag) expect_match(res$prosa, "Drar ner: ")
  }
})

test_that("update push: re-render of everything, and each tier-1 metric", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA), before = c("Grön", "Röd", NA),
    flag = c(TRUE, FALSE), stringsAsFactors = FALSE
  )
  comps <- function(flag) {
    .readiness_component_summary(list(
      row = full_row(list(status = "Gul", quality = "full", flag = flag)),
      sleep_7d = 7
    ))
  }
  for (i in seq_len(nrow(g))) {
    x <- g[i, ]
    local_mocked_bindings(health_insight_readiness = function(...) {
      list(
        prosa = "", datum = day, status = x$status, score = 100,
        components = comps(x$flag),
        components_present = list(
          hrv = TRUE, sleep = TRUE, rhr = TRUE, load = TRUE, wrist_temp = TRUE
        )
      )
    })
    prev <- list(
      date = format(day), morning_kvalitet = "minimal",
      morning_status = x$before, morning_score = 100,
      morning_components = list()
    )
    res <- health_insight_update(traning_data(heavy), prev, on_date = day)
    expect_clean(res$prosa, x)
  }
  for (m in names(.tier1_update_thresholds)) {
    hd <- tibble::tibble(metric = m, date = day - 3:0, value = c(50, 50, 50, 99))
    update <- .readiness_tier1_update(list(datum = day), hd, character())
    expect_clean(update$prosa, m)
  }
})

test_that("fitting leaves out whole sentences by priority and keeps the order", {
  parts <- list(
    .part(3, "Tredje."), NULL, .part(1, "Första."),
    .part(2, "En mycket lång andra mening.", "Andra.")
  )
  expect_identical(
    .fit_notification(parts, 100),
    "Tredje. Första. En mycket lång andra mening."
  )
  expect_identical(.fit_notification(parts, 23), "Tredje. Första. Andra.")
  expect_identical(.fit_notification(parts, 15), "Första. Andra.")
  expect_identical(.fit_notification(parts, 5), "")
  expect_null(.part(1, NULL, NA, ""))
  expect_equal(.notify_length("å\U0001F534"), 3)
})
