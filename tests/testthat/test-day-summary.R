test_that("day_summary_prose returns 'Vilodag.' on empty summaries", {
  expect_match(
    day_summary_prose(NULL, date = "2026-05-08"),
    "^Vilodag\\."
  )
  empty <- tibble::tibble(
    sessionStart = as.POSIXct(character(0), tz = "UTC"),
    sport = character(0), distance = numeric(0),
    avgPaceMoving = numeric(0), avgHeartRateMoving = numeric(0),
    durationMoving = as.difftime(numeric(0), units = "mins")
  )
  expect_match(day_summary_prose(empty, date = "2026-05-08"), "^Vilodag\\.")
})

test_that("day_summary_prose includes sport mix and dominant type", {
  d <- as.Date("2026-05-08")
  s <- function(date_str, sport, km, min, hr = NA_real_, pace = NA_real_,
                z1 = NA_real_, z2 = NA_real_, z3 = NA_real_,
                z4 = NA_real_, z5 = NA_real_, rpe = NA_real_) {
    tibble::tibble(
      sessionStart = as.POSIXct(date_str, tz = "UTC"),
      sport = sport, distance = km * 1000,
      avgPaceMoving = pace, avgHeartRateMoving = hr,
      durationMoving = as.difftime(min, units = "mins"),
      garmin_directWorkoutRpe = rpe,
      garmin_hrTimeInZone_1 = z1, garmin_hrTimeInZone_2 = z2,
      garmin_hrTimeInZone_3 = z3, garmin_hrTimeInZone_4 = z4,
      garmin_hrTimeInZone_5 = z5
    )
  }

  # One Z1 endurance run + one cycling commute + a walk on the same day.
  summaries <- dplyr::bind_rows(
    s("2026-05-08 07:30", "running", 8.0, 50,
      hr = 130, pace = 6.0,
      z1 = 1200, z2 = 1800, z3 = 0, z4 = 0, z5 = 0, rpe = 30
    ),
    s("2026-05-08 12:15", "cycling", 6.5, 25, hr = 120),
    s("2026-05-08 18:45", "walking", 1.5, 18, hr = 95)
  )

  # Anchors passed explicitly: without them the fixture (no garmin_maxHR,
  # no TRANING_DATA) makes every HRmax and HRrest lookup warn.
  txt <- day_summary_prose(summaries, date = d, hr_max = 185, hr_rest = 50)
  # Sport mix line present
  expect_match(txt, "Dagens pass")
  expect_match(txt, "löpning 8,0 km")
  expect_match(txt, "cykling 6,5 km")
  expect_match(txt, "gång 1,5 km")
  # Endurance label (RPE 30 → endurance per classify_session)
  expect_match(txt, "Distanspass")
})

test_that("day_summary_prose annotates pass-count for repeat sports", {
  d <- as.Date("2026-05-08")
  mk <- function(time_str, sport, km, min) {
    tibble::tibble(
      sessionStart = as.POSIXct(time_str, tz = "UTC"),
      sport = sport, distance = km * 1000,
      avgPaceMoving = NA_real_, avgHeartRateMoving = NA_real_,
      durationMoving = as.difftime(min, units = "mins")
    )
  }
  # Two cycling segments (HAE-style auto-pause split)
  summaries <- dplyr::bind_rows(
    mk("2026-05-08 08:00", "cycling", 4.0, 20),
    mk("2026-05-08 17:30", "cycling", 5.5, 30)
  )
  # Anchors passed explicitly: without them the fixture (no garmin_maxHR,
  # no TRANING_DATA) makes every HRmax and HRrest lookup warn.
  txt <- day_summary_prose(summaries, date = d, hr_max = 185, hr_rest = 50)
  # "(2 pass)" annotation, total km summed (9.5 km)
  expect_match(txt, "cykling 9,5 km \\(2 pass\\)")
})

test_that(".day_state_line: Röd readiness overrides TSB form claim", {
  local_resting_hr()
  # Regression: 2026-05-09 morning notification flagged Röd
  # (HRV 32 ms, -56 vs 7d) but day-summary said "Form på topp"
  # because TSB was +11. Readiness must override the TSB phrasing.
  d <- as.Date("2026-05-08")
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-05-06 18:00", tz = "UTC"),
    sport = "running", distance = 8000,
    avgPaceMoving = 5.5, avgHeartRateMoving = 140,
    durationMoving = as.difftime(45, units = "mins")
  )
  # Inject a Red readiness verdict directly to bypass the
  # readiness-computation pipeline (tested elsewhere).
  red <- list(
    status = "Röd", score = 40,
    kvalitet = "full", components = list(),
    components_present = list()
  )
  txt <- .day_state_line(s,
    health_daily = NULL, on_date = d,
    readiness = red
  )
  expect_false(grepl("Form på topp", txt %||% ""),
    info = paste("Got:", txt)
  )
  expect_match(txt %||% "", "Röd 40")
  expect_match(txt %||% "", "Vila eller ta det lugnt i morgon")
})

test_that(".day_state_line: Gul readiness prepends to TSB text", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-05-06 18:00", tz = "UTC"),
    sport = "running", distance = 8000,
    avgPaceMoving = 5.5, avgHeartRateMoving = 140,
    durationMoving = as.difftime(45, units = "mins")
  )
  yellow <- list(
    status = "Gul", score = 55, kvalitet = "full",
    components = list(), components_present = list()
  )
  txt <- .day_state_line(s,
    health_daily = NULL, on_date = d,
    readiness = yellow
  )
  expect_match(txt %||% "", "Gul 55")
})

test_that(".day_state_line: Grön readiness keeps TSB phrasing", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-05-06 18:00", tz = "UTC"),
    sport = "running", distance = 8000,
    avgPaceMoving = 5.5, avgHeartRateMoving = 140,
    durationMoving = as.difftime(45, units = "mins")
  )
  green <- list(
    status = "Grön", score = 85, kvalitet = "full",
    components = list(), components_present = list()
  )
  txt <- .day_state_line(s,
    health_daily = NULL, on_date = d,
    readiness = green
  )
  # Grön means TSB phrasing represents the day fine — Dagsform
  # text not added.
  expect_false(grepl("Dagsform", txt %||% ""))
})

# --- Readiness data quality --------------------------------------------------
# Regression: the evening push on 2026-07-21 read "Dagsform 🔴 Röd 21 —
# Vila eller ta det lugnt i morgon." on a
# one-component verdict. Once the health gap was backfilled the same
# day's actual readiness was 85 Grön — the verdict was inverted, and it
# carried training advice.

readiness_at <- function(status, score, kvalitet, present = character()) {
  comp <- function(name) {
    list(
      value = if (name %in% present) 1 else NA_real_,
      delta = NA_real_, flag = FALSE, score = NA_real_
    )
  }
  list(
    status = status, score = score, kvalitet = kvalitet,
    components = list(
      hrv = comp("hrv"), sleep = comp("sleep"),
      rhr = comp("rhr"), load = comp("load")
    ),
    components_present = list()
  )
}

quality_summaries <- function() {
  tibble::tibble(
    sessionStart = as.POSIXct("2026-05-06 18:00", tz = "UTC"),
    sport = "running", distance = 8000,
    avgPaceMoving = 5.5, avgHeartRateMoving = 140,
    durationMoving = as.difftime(45, units = "mins")
  )
}

test_that("full quality leaves the verdict phrased exactly as before", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  full <- readiness_at("Röd", 40, "full",
    present = c("hrv", "sleep", "rhr", "load")
  )
  txt <- .day_state_line(quality_summaries(),
    health_daily = NULL,
    on_date = d, readiness = full
  )
  expect_equal(
    txt,
    "Dagsform \U0001F534 Röd 40. Vila eller ta det lugnt i morgon."
  )
})

test_that("partial quality keeps the verdict but says what is missing", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  partial <- readiness_at("Gul", 55, "partial",
    present = c("hrv", "rhr", "load")
  )
  txt <- .day_state_line(quality_summaries(),
    health_daily = NULL,
    on_date = d, readiness = partial
  )
  expect_match(txt, "Dagsform \U0001F7E1 Gul 55 \\(sömn saknas än\\)")
})

test_that("partial quality still carries the Röd advice", {
  local_resting_hr()
  # Partial is thin, not untrustworthy — the advice stands.
  d <- as.Date("2026-05-08")
  partial <- readiness_at("Röd", 35, "partial",
    present = c("hrv", "rhr", "load")
  )
  txt <- .day_state_line(quality_summaries(),
    health_daily = NULL,
    on_date = d, readiness = partial
  )
  expect_match(txt, "\\(sömn saknas än\\)")
  expect_match(txt, "Vila eller ta det lugnt i morgon")
})

test_that("minimal quality withholds the verdict, the score and the advice", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  minimal <- readiness_at("Röd", 21, "minimal", present = "load")
  txt <- .day_state_line(quality_summaries(),
    health_daily = NULL,
    on_date = d, readiness = minimal
  )
  expect_match(
    txt, "^Dagsformen kan inte bedömas än eftersom HRV/sömn/vilopuls saknas\\."
  )
  expect_no_match(txt, "Röd")
  expect_no_match(txt, "21")
  expect_no_match(txt, "Vila eller ta det lugnt i morgon")
})

test_that("minimal quality keeps the TSB narrative it falls back on", {
  local_resting_hr()
  d <- as.Date("2026-05-08")
  minimal <- readiness_at("Röd", 21, "minimal", present = "load")
  txt <- .day_state_line(quality_summaries(),
    health_daily = NULL,
    on_date = d, readiness = minimal
  )
  # A TSB line is computable from these summaries, so the state line
  # keeps saying something useful rather than going silent.
  expect_gt(nchar(txt), nchar("Dagsformen kan inte bedömas än eftersom HRV/sömn/vilopuls saknas."))
})

test_that(".readiness_quality_note tolerates an empty component list", {
  # is.na(NULL) is logical(0), which would abort an if-clause.
  note <- .readiness_quality_note("full", list())
  expect_equal(note$suffix, "")
  expect_null(note$unjudged)
  expect_setequal(note$missing, c("HRV", "sömn", "vilopuls"))
})

test_that(".readiness_quality_note withholds the verdict by quality alone", {
  expect_null(.readiness_quality_note("full", list())$unjudged)
  expect_null(.readiness_quality_note("partial", list())$unjudged)
  expect_match(.readiness_quality_note("minimal", list())$unjudged, "HRV/sömn")
  expect_null(.readiness_quality_note(NA_character_, list())$unjudged)
})

# --- Freshness guard ---------------------------------------------------------
# Regression: 2026-07-21 said "Vilodag. Dagsform 🔴 Röd 21 …" on a day
# with a six-hour paddling session, because the HAE workout feed had
# been dead since 2026-06-02 and nothing checked data age.

# The guard only fires for the current day, so these cases have to be
# anchored to today rather than to a fixed calendar date. The exact
# Swedish wording is locked in test-freshness.R; what matters here is
# that day_summary_prose reaches for the workout flow's verdict.
DAY_NOW <- as.POSIXct(paste(Sys.Date(), "21:30:00"), tz = "")

# A canonical inbox whose newest write is `hours` before `now` — models
# a metric push landing on disk, the metric evidence the guard reads
# (last_received is no longer metric arrival evidence).
canon_at_hours <- function(hours, now = DAY_NOW) {
  dir <- tempfile()
  dir.create(dir)
  f <- file.path(dir, "m.json")
  writeLines("{}", f)
  ts <- now - as.difftime(hours, units = "hours")
  Sys.setFileTime(f, ts)
  Sys.setFileTime(dir, ts)
  dir
}

# Build a freshness verdict without touching the network or disk, with
# each flow's last arrival given in hours before DAY_NOW. `received`
# (metric freshness) is modelled as a canonical write on disk, since the
# guard reads metric evidence there, not from last_received. `workouts`
# is the last successful workout import; `import_ok` overrides it when a
# test needs success and attempt to diverge (a wedge).
day_freshness <- function(received = NULL, workouts = NULL, now = DAY_NOW,
                          pending_workouts = 0, import_ok = workouts) {
  iso <- function(h) {
    if (is.null(h)) {
      return(NULL)
    }
    format(now - as.difftime(h, units = "hours"), "%Y-%m-%dT%H:%M:%S")
  }
  canonical_dir <- if (is.null(received)) {
    tempfile()
  } else {
    canon_at_hours(received, now)
  }
  data_freshness(
    now = now, data_dir = "",
    metrics_dir = tempfile(), canonical_dir = canonical_dir,
    workouts_dir = tempfile(),
    status_payload = list(
      last_received = iso(received),
      last_workouts_import = iso(workouts),
      last_workouts_import_ok = iso(import_ok),
      pending_workouts = pending_workouts
    )
  )
}

rest_day_summaries <- function() {
  tibble::tibble(
    sessionStart = as.POSIXct(paste(Sys.Date() - 15, "10:00"), tz = ""),
    sport = "running", distance = 5000,
    avgPaceMoving = 5.0, avgHeartRateMoving = 140,
    durationMoving = as.difftime(28, units = "mins")
  )
}

# Synthetic active_energy history ending `end`, encoding the real shape:
# a low rest baseline against a higher workout distribution, so the
# trailing q90 sits at workout level. `today` sets the day under test.
# `n` days of history (set < 14 to exercise the insufficient branch).
energy_series <- function(today, n = 40, rest = 1900, workout = 4000,
                          end = Sys.Date()) {
  hist <- tibble::tibble(
    date = end - (n:1),
    metric = "active_energy",
    value = rep(c(rest, workout, workout, workout), length.out = n),
    source = "hae"
  )
  if (is.null(today)) {
    return(hist)
  }
  dplyr::bind_rows(hist, tibble::tibble(
    date = end, metric = "active_energy", value = today, source = "hae"
  ))
}

test_that("a fresh workout feed does not make today a rest day", {
  local_resting_hr()
  fresh <- day_freshness(received = 2, workouts = 3)
  expect_true(fresh$ok)
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    freshness = fresh
  )
  expect_match(txt, "^Inga pass har kommit in ännu\\.")
})

# Rest-level energy plus the resting pulse the load is computed on.
rest_day_health <- function() {
  dplyr::bind_rows(energy_series(today = 1900), tibble::tibble(
    date = Sys.Date() - 60:0, metric = "resting_heart_rate", value = 50,
    source = "test"
  ))
}

test_that("a day that is not over is never called a rest day", {
  local_resting_hr()
  say <- function(hours, day = Sys.Date(), summaries = rest_day_summaries()) {
    day_summary_prose(summaries,
      date = day, health_daily = rest_day_health(),
      freshness = day_freshness(received = 2, workouts = hours)
    )
  }
  none_yet <- "^Inga pass har kommit in ännu\\."
  # Sessions have come in after 21:30 (2026-12-02 to 12-04 and 12-11).
  for (hours in c(0.5, 3.5, 14.5, 24 * 49)) expect_match(say(hours), none_yet)
  expect_match(say(14.5, summaries = NULL), none_yet)
  # Yesterday is over: a delivery since 18:00 that day makes its silence rest.
  expect_match(say(14.5, Sys.Date() - 1), "^Vilodag\\.")
  expect_match(say(30, Sys.Date() - 1), none_yet)
})

test_that("a day that may lack sessions never urges quality or racing", {
  local_resting_hr()
  s <- tibble::tibble(
    sessionStart = as.POSIXct(paste(Sys.Date() - 40:3, "12:00"), tz = ""),
    sport = "running", distance = 9000,
    avgPaceMoving = 5.2, avgHeartRateMoving = 155,
    durationMoving = as.difftime(48, units = "mins")
  )
  green <- list(status = "Grön", score = 90, kvalitet = "full", components = list())
  local_mocked_bindings(health_insight_readiness = function(...) green)
  txt <- day_summary_prose(s,
    date = Sys.Date(), health_daily = rest_day_health(),
    freshness = day_freshness(received = 2, workouts = 2)
  )
  expect_match(txt, "ännu\\. Låg träningsbelastning på sistone\\.$")
})

test_that(".day_session_count agrees with the text on what is an empty day", {
  s <- tibble::tibble(
    sessionStart = as.POSIXct(paste(Sys.Date(), c("08:00", "12:00", "17:00")), tz = ""),
    sport = c("walking", "walking", "running"), distance = c(900, 1200, 8000),
    avgPaceMoving = 9, avgHeartRateMoving = 100,
    durationMoving = as.difftime(c(12, 15, 45), units = "mins")
  )
  expect_equal(.day_session_count(s, Sys.Date()), 3)
  expect_equal(.day_session_count(s, Sys.Date() - 1), 0)
  expect_equal(.day_session_count(NULL, Sys.Date()), 0)
  s$durationMoving <- as.difftime(c(0.2, 0.3, 0), units = "mins")
  expect_equal(.day_session_count(s, Sys.Date()), 0)
})

test_that("a stale metric feed alone does not rewrite a genuine rest day", {
  local_resting_hr()
  # Metrics degrade the readiness half of the summary, but they say
  # nothing about whether a session happened.
  fr <- day_freshness(received = 24 * 10, workouts = 3)
  expect_equal(fr$flows$metrics$status, "fail")
  expect_equal(fr$flows$workouts$status, "ok")
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    freshness = fr
  )
  expect_match(txt, "^Inga pass har kommit in ännu\\.")
})

test_that("a queued import stops the day being called rest", {
  # The flow is alive — that is what the queue proves — but the very
  # sessions sitting in it are the ones missing from `summaries`.
  # Health and completeness are different questions.
  pending <- day_freshness(
    received = 2, workouts = 2, import_ok = 1,
    pending_workouts = 12
  )
  expect_true(pending$flows$workouts$ok)
  expect_true(pending$flows$workouts$in_flight)
  # Rest-level energy: the in_flight branch must hedge before the energy
  # check even gets a chance — positive evidence outranks the tie-break.
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    health_daily = energy_series(today = 1900),
    freshness = pending
  )
  expect_no_match(txt, "^Vilodag\\.")
  expect_match(txt, "^Inga registrerade pass\\.")
  expect_match(txt, "håller fortfarande på att läsas in")
})

test_that("a wedged import surfaces as data-came-in-but-unread, not rest", {
  # The poison-message wedge: fresh arrivals, a growing queue, but no
  # successful import in days. The day is not rest, and the prose must
  # point at the importer rather than claim nothing arrived.
  stuck <- day_freshness(
    received = 2, workouts = 2, import_ok = 24 * 6,
    pending_workouts = 12
  )
  expect_equal(stuck$flows$workouts$queue_state, "stuck")
  # Rest-level energy: stuck is positive evidence and must hedge before
  # the energy tie-break.
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    health_daily = energy_series(today = 1900),
    freshness = stuck
  )
  expect_no_match(txt, "^Vilodag\\.")
  expect_match(txt, "^Inga registrerade pass\\.")
  expect_match(txt, "kommer in men har inte kunnat läsas in")
})

test_that("a stale workout flow drops the TSB state line — no advice beside incomplete data", {
  # The original contradiction, sneaking back one class over: with the
  # workout flow stale, `summaries` is the incomplete cache, and its TSB
  # verdict here is literally "Form på topp — bra läge för kvalitet
  # eller tävling." Appending that put a confident training cue right
  # after "underlaget är ofullständigt". No state line may follow the
  # stale prose.
  s <- tibble::tibble(
    sessionStart = as.POSIXct(
      paste(Sys.Date() - c(1, 2, 3, 4, 6, 8, 10, 12, 14), "18:00"),
      tz = ""
    ),
    sport = "running", distance = 9000,
    avgPaceMoving = 5.2, avgHeartRateMoving = 155,
    durationMoving = as.difftime(48, units = "mins")
  )
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  expect_equal(stale$flows$workouts$status, "fail")
  txt <- day_summary_prose(s,
    date = Sys.Date(),
    health_daily = tibble::tibble(), freshness = stale
  )
  # Exactly the stale line, nothing appended.
  expect_equal(txt, paste0(
    "Inga registrerade pass. ",
    stale$flows$workouts$prose
  ))
  expect_no_match(txt, "Form på topp")
  expect_no_match(txt, "kvalitet")
  expect_no_match(txt, "CTL")
})

test_that("an emptied queue leaves a genuine rest day alone", {
  local_resting_hr()
  # The distinction is undelivered work *now*, not a flush that
  # recently completed — otherwise every rest day after an import
  # would read as suspect.
  flushed <- day_freshness(received = 2, workouts = 2, pending_workouts = 0)
  expect_false(flushed$flows$workouts$in_flight)
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    freshness = flushed
  )
  expect_match(txt, "^Inga pass har kommit in ännu\\.")
})

test_that("a genuine rest day still keeps its TSB state line", {
  # The fix must not strip the state line from a real rest day (stale
  # NULL) — only when the workout flow is stale. Fresh flow, sessions in
  # recent days but none today: the TSB line stays.
  s <- tibble::tibble(
    sessionStart = as.POSIXct(
      paste(Sys.Date() - c(1, 2, 3, 4, 6, 8, 10, 12, 14), "18:00"),
      tz = ""
    ),
    sport = "running", distance = 9000,
    avgPaceMoving = 5.2, avgHeartRateMoving = 155,
    durationMoving = as.difftime(48, units = "mins")
  )
  fresh <- day_freshness(received = 2, workouts = 2)
  expect_true(fresh$flows$workouts$ok)
  # No health data at all, so the load is computed on the fallback pulse.
  expect_warning(
    txt <- day_summary_prose(s,
      date = Sys.Date(),
      health_daily = tibble::tibble(), freshness = fresh
    ),
    "Vilopuls saknas"
  )
  expect_match(txt, "^Inga pass har kommit in ännu\\.")
  expect_match(txt, "Låg träningsbelastning") # no dagsform: no push to race
})

test_that("an armed import timer also blocks the rest-day claim", {
  pending <- day_freshness(received = 2, workouts = 2)
  pending$flows$workouts$in_flight <- TRUE
  pending$flows$workouts$prose_pending <- "test-vokabulär"
  guard <- .day_freshness_guard(Sys.Date(), NULL, NULL, freshness = pending)
  expect_false(is.null(guard))
  expect_equal(guard$prose, "test-vokabulär")
})

test_that("day_summary_prose flags a dead workout feed instead of claiming rest", {
  # The real 2026-07-21 outage: metrics still arriving, workouts silent
  # for weeks, and the session-less day carries a workout-sized energy
  # spike (the unsynced paddling). The energy imprint breaks the tie.
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  expect_equal(stale$flows$workouts$status, "fail")
  txt <- day_summary_prose(rest_day_summaries(),
    date = Sys.Date(),
    health_daily = energy_series(today = 7800),
    freshness = stale
  )
  expect_no_match(txt, "^Vilodag\\.")
  expect_match(txt, "^Inga registrerade pass\\.")
  expect_true(grepl(stale$flows$workouts$prose, txt, fixed = TRUE))
})

test_that("day_summary_prose flags a dead workout feed on empty summaries too", {
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  txt <- day_summary_prose(NULL,
    date = Sys.Date(),
    health_daily = energy_series(today = 7800),
    freshness = stale
  )
  expect_match(txt, "^Inga registrerade pass\\.")
})

test_that("day_summary_prose leaves an actual training day untouched", {
  local_resting_hr()
  # The guard only applies to zero-session days — a stale feed must
  # not rewrite a day that does have sessions.
  s <- tibble::tibble(
    sessionStart = as.POSIXct(paste(Sys.Date(), "08:00"), tz = ""),
    sport = "running", distance = 8000,
    avgPaceMoving = 5.5, avgHeartRateMoving = 140,
    durationMoving = as.difftime(45, units = "mins")
  )
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  txt <- day_summary_prose(s, date = Sys.Date(), freshness = stale)
  expect_match(txt, "Dagens pass")
  expect_no_match(txt, "Inga registrerade pass")
})

# --- active_energy discriminator (issue-010) ---------------------------------
# When metrics are fresh but the workout flow is stale, the day's energy
# breaks the "rest vs missed sync" tie: a session-less day above the
# personal trailing-30d q90 almost certainly means a workout that never
# synced. Validated on the live cache (21 Jul 7804 → hedge; 14 Jun / 16
# Jul rest → Vilodag); these mirror that shape hermetically.

test_that("high energy on a session-less day hedges (a workout went unsynced)", {
  stale <- day_freshness(received = 2, workouts = 24 * 49) # metrics ok, workouts stale
  expect_true(stale$flows$metrics$ok)
  expect_false(stale$flows$workouts$ok)
  guard <- .day_freshness_guard(Sys.Date(), NULL,
    energy_series(today = 7800),
    freshness = stale
  )
  expect_false(is.null(guard))
})

test_that("rest-level energy on a session-less day is a genuine rest day", {
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  guard <- .day_freshness_guard(Sys.Date(), NULL,
    energy_series(today = 1900),
    freshness = stale
  )
  expect_null(guard)
})

test_that("too little energy history hedges (cannot rule out a missed sync)", {
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  guard <- .day_freshness_guard(Sys.Date(), NULL,
    energy_series(today = 1900, n = 8),
    freshness = stale
  )
  expect_false(is.null(guard))
})

test_that("a stale metric feed hedges regardless of energy", {
  # Both flows silent is an unambiguous outage; even rest-level energy
  # must not produce a confident Vilodag.
  both <- day_freshness(received = 24 * 10, workouts = 24 * 49)
  expect_false(both$flows$metrics$ok)
  guard <- .day_freshness_guard(Sys.Date(), NULL,
    energy_series(today = 1900),
    freshness = both
  )
  expect_false(is.null(guard))
})

test_that("in_flight and stuck hedge even when energy is at rest level", {
  # Positive evidence outranks the energy tie-break: the cache is
  # provably incomplete, so rest-level energy cannot argue it away.
  in_flight <- day_freshness(
    received = 2, workouts = 2, import_ok = 1,
    pending_workouts = 12
  )
  stuck <- day_freshness(
    received = 2, workouts = 2, import_ok = 24 * 6,
    pending_workouts = 12
  )
  rest_energy <- energy_series(today = 1900)
  expect_false(is.null(.day_freshness_guard(Sys.Date(), NULL, rest_energy,
    freshness = in_flight
  )))
  expect_false(is.null(.day_freshness_guard(Sys.Date(), NULL, rest_energy,
    freshness = stuck
  )))
})

test_that(".day_energy_verdict classifies high, rest and insufficient", {
  expect_equal(
    .day_energy_verdict(energy_series(today = 7800), Sys.Date()),
    "high"
  )
  expect_equal(
    .day_energy_verdict(energy_series(today = 1900), Sys.Date()),
    "rest"
  )
  expect_equal(
    .day_energy_verdict(
      energy_series(today = 1900, n = 8),
      Sys.Date()
    ),
    "insufficient"
  )
  # No reading for the day itself → cannot tell.
  expect_equal(
    .day_energy_verdict(energy_series(today = NULL), Sys.Date()),
    "insufficient"
  )
  expect_equal(
    .day_energy_verdict(tibble::tibble(), Sys.Date()),
    "insufficient"
  )
})

test_that("an injected verdict does not escape the historical date gate", {
  local_resting_hr()
  # The gate is unconditional: a supplied freshness list is a test
  # seam, not a way past the invariant that only today is guarded.
  stale <- day_freshness(received = 2, workouts = 24 * 49)
  expect_null(.day_freshness_guard(Sys.Date() - 30, NULL, NULL,
    freshness = stale
  ))
  txt <- day_summary_prose(rest_day_summaries(),
    date = "2026-05-08",
    freshness = stale
  )
  expect_match(txt, "^Vilodag\\.")
})

test_that(".day_freshness_guard leaves historical rest days alone", {
  # Without the date gate, today's dead feed would retro-flag every
  # rest day in the archive.
  expect_null(.day_freshness_guard(Sys.Date() - 30, NULL, NULL))
})

test_that(".day_freshness_guard never signals when the probe blows up", {
  # The 21:30 notification matters more than the watchdog.
  local_mocked_bindings(
    data_freshness = function(...) stop("boom"),
    .package = "traning"
  )
  expect_null(.day_freshness_guard(Sys.Date(), NULL, NULL))
})

test_that("day_summary_prose returns 'Vilodag.' when no sessions on the date", {
  local_resting_hr()
  # Sessions exist on other days but not on the requested date.
  s <- tibble::tibble(
    sessionStart = as.POSIXct("2026-05-06 10:00", tz = "UTC"),
    sport = "running", distance = 5000,
    avgPaceMoving = 5.0, avgHeartRateMoving = 140,
    durationMoving = as.difftime(28, units = "mins")
  )
  txt <- day_summary_prose(s, date = "2026-05-08")
  expect_match(txt, "^Vilodag\\.")
})

# Days of running up to four weeks ago, then walks only: fresh and rested.
rested_summaries <- function(today_sport, minutes, hr) {
  dates <- c(Sys.Date() - 40:10, rep(Sys.Date(), length(minutes)))
  tibble::tibble(
    sessionStart = as.POSIXct(paste(dates, "12:00"), tz = ""),
    sport = c(rep("running", 31), today_sport),
    distance = 3000, avgPaceMoving = 9,
    avgHeartRateMoving = c(rep(155, 31), hr),
    durationMoving = as.difftime(c(rep(48, 31), minutes), units = "mins")
  )
}

test_that("a day with only easy walking is a rest day", {
  local_resting_hr()
  rest <- function(...) .is_rest_day(rested_summaries(...), Sys.Date(), hr_max = 185)
  expect_true(rest("walking", 40, 80))
  expect_true(rest(c("walking", "walking"), c(30, 30), c(80, 90)))
  expect_false(rest("walking", 180, 120)) # too much load
  expect_false(rest("running", 20, 110))
  expect_false(rest(c("walking", "cycling"), c(30, 30), c(80, 90)))
  expect_false(rest("walking", 40, NA))
  expect_false(rest(NA_character_, 40, 80))
  expect_true(.is_rest_day(NULL, Sys.Date()))
})

test_that("the limit for easy walking is a load of 20, inclusive", {
  is_rest <- function(load) {
    local_mocked_bindings(.walk_day_trimp = function(...) load)
    .is_rest_day(NULL, Sys.Date())
  }
  expect_true(is_rest(20))
  expect_false(is_rest(20.1))
  expect_false(is_rest(NA_real_))
})

test_that("an easy walk day with a delivery that evening can urge quality", {
  local_resting_hr()
  green <- list(status = "Grön", score = 90, kvalitet = "full", components = list())
  local_mocked_bindings(health_insight_readiness = function(...) green)
  say <- function(sport, minutes, hr, delivered) {
    day_summary_prose(rested_summaries(sport, minutes, hr),
      date = Sys.Date(), hr_max = 185, health_daily = rest_day_health(),
      freshness = day_freshness(received = 2, workouts = delivered)
    )
  }
  urge <- "Utvilad"
  walk <- say("walking", 40, 80, 2)
  expect_match(walk, "^Dagens pass: gång")
  expect_match(walk, urge)
  # No delivery since the morning: a run may still be on the phone.
  expect_no_match(say("walking", 40, 80, 14.5), urge)
  expect_no_match(say("walking", 180, 120, 2), urge)
  expect_no_match(say("running", 40, 120, 2), urge)
})

test_that("a walk without a pulse to read leaves the load unknown", {
  local_resting_hr()
  s <- rested_summaries("walking", 40, 80)
  s$avgHeartRateMoving <- NULL
  expect_identical(.walk_day_trimp(s, Sys.Date(), hr_max = 185), NA_real_)
  txt <- day_summary_prose(s,
    date = Sys.Date(), hr_max = 185, health_daily = rest_day_health(),
    freshness = day_freshness(received = 2, workouts = 2)
  )
  expect_match(txt, "^Dagens pass: gång")
  expect_no_match(txt, "Utvilad")
})
