# R/day_summary.R
#
# End-of-day qualitative summary across ALL sports for a given date.
# Triggered by a systemd timer at ~21:30 on kailash; produces Swedish
# prose suitable for a single push notification.
#
# In contrast to session_prose() (per-pass, running only), day_summary
# aggregates Garmin + HAE workouts (already merged into `summaries` by
# import_hae_workouts()) and frames the day's stimulus in week context.
#
# Tone: funktion/bidrag + roll i veckan. No mechanism-level language.
#
# Sources for prose claims:
#   - Seiler 2010 ("two HIT/week sufficient" verbatim)
#     research/_analys/adaptive-signal-per-zone__primer.md §2
#   - Esteve-Lanao 2007 (>20% Z2 = no further benefit)
#     research/_analys/session-taxonomy__primer.md §4
#   - Treff 2019 (Polarization Index formula PI = log10((Z1/Z2)*Z3*100))
#     research/_analys/hr-zone-distribution__primer.md §5
#   - TSB / CTL narrative bands → tsb-narrative__primer.md
#   - Carrard 2021 (overreaching is duration-dependent — leading-indicator
#     wording for deep-negative TSB) → tsb-narrative__implications.md §Caveats #4

# ---- Helpers ---------------------------------------------------------------

# ---- Canonical sport-day unit ----------------------------------------------
#
# The one place that decides what "a session" is: one calendar day of
# one sport, however many auto-pause segments the source split it into.
# Every surface — the "Dagens pass" inventory, the dominant-effort
# class, the weekly stats, and the per-pass "Tidigare i dag" line — reads
# its sessions from here, so n_segments, km and min can never disagree
# between them (the 5-pass-vs-3-pass and 3x15-min bugs were four
# aggregations giving four answers).
#
# `classify = TRUE` additionally attaches the intensity / duration /
# recovery-cost verdict from .classify_alt_unit(): intensity comes from
# the hardest qualifying segment, not a day-average, so a hard block
# inside an easy day is never smoothed away.
#
# Filtering is the caller's job and happens AFTER aggregation (min on
# the unit total, never on a raw segment), so the same outing counts the
# same everywhere.
.day_sport_units <- function(sessions, hr_max = NULL, classify = FALSE,
                             seg_floor = 10) {
  empty <- tibble::tibble(
    date = as.Date(character(0)), sport = character(0),
    n_segments = integer(0), km = numeric(0), min = numeric(0)
  )
  if (classify) {
    empty <- empty %>% dplyr::mutate(
      intensity = character(0), duration_band = character(0),
      recovery_cost = character(0), class = character(0),
      modality = character(0), hr_reliability = character(0),
      confidence = character(0), hard = logical(0)
    )
  }
  if (is.null(sessions) || !inherits(sessions, "data.frame") ||
    nrow(sessions) == 0) {
    return(empty)
  }

  # avgHeartRateMoving and distance are optional measurement columns: a
  # legacy or manual summaries frame can carry sessionStart / duration /
  # sport without them. The classifier already treats a missing HR value
  # as NA, so a missing HR *column* must degrade the same way rather than
  # crash the whole summary (same class as the n_running NA guard). Add
  # them as NA up front so the mutate below never looks up an absent
  # column.
  if (!"avgHeartRateMoving" %in% names(sessions)) {
    sessions$avgHeartRateMoving <- NA_real_
  }
  if (!"distance" %in% names(sessions)) {
    sessions$distance <- NA_real_
  }
  # sport may arrive as a factor (read.csv without stringsAsFactors, an
  # older cache, a hand-built frame). Coerce to character before the
  # coalesce below: ifelse() on a factor strips the levels and carries
  # the underlying integer codes for the non-missing rows — so sessions
  # would group and render as "1"/"2" instead of "running"/"cycling" —
  # and nzchar() rejects a factor outright. as.character() on a factor
  # yields the level labels.
  if ("sport" %in% names(sessions)) {
    sessions$sport <- as.character(sessions$sport)
  }

  df <- sessions %>%
    dplyr::mutate(
      .date = as.Date(.data$sessionStart),
      .km = as.numeric(.data$distance) / 1000,
      .min = as.numeric(.data$durationMoving, units = "mins"),
      .hr = as.numeric(.data$avgHeartRateMoving),
      # A missing sport is coalesced to "" rather than dropped: the
      # session still happened, so it belongs in the inventory. The ""
      # key groups cleanly (unlike NA) and .sport_label_sv("") renders
      # the honest generic "Aktivitet" — hiding the row behind "Vilodag"
      # would be the worse error.
      sport = ifelse(is.na(.data$sport) | !nzchar(.data$sport), "",
        .data$sport
      )
    ) %>%
    dplyr::filter(is.finite(.data$.min), .data$.min > 0)
  if (nrow(df) == 0) {
    return(empty)
  }

  agg <- df %>%
    dplyr::group_by(date = .data$.date, sport = .data$sport) %>%
    dplyr::summarise(
      n_segments = dplyr::n(),
      km = sum(.data$.km, na.rm = TRUE),
      min = sum(.data$.min),
      .groups = "drop"
    ) %>%
    dplyr::arrange(dplyr::desc(.data$km), dplyr::desc(.data$min))

  if (!classify) {
    return(agg)
  }

  verdicts <- lapply(seq_len(nrow(agg)), function(i) {
    seg <- df[df$.date == agg$date[i] & df$sport == agg$sport[i], ]
    .classify_alt_unit(seg$.min, seg$.hr, agg$sport[i],
      hr_max = hr_max,
      seg_floor = seg_floor
    )
  })
  agg %>% dplyr::mutate(
    intensity = vapply(
      verdicts, function(v) v$intensity %||% NA_character_,
      character(1)
    ),
    duration_band = vapply(verdicts, function(v) v$duration_band, character(1)),
    recovery_cost = vapply(verdicts, function(v) {
      v$recovery_cost %||%
        NA_character_
    }, character(1)),
    class = vapply(
      verdicts, function(v) v$class %||% NA_character_,
      character(1)
    ),
    modality = vapply(verdicts, function(v) v$modality, character(1)),
    hr_reliability = vapply(
      verdicts, function(v) v$hr_reliability,
      character(1)
    ),
    confidence = vapply(verdicts, function(v) v$confidence, character(1)),
    hard = vapply(
      verdicts, function(v) identical(v$intensity, "hard"),
      logical(1)
    )
  )
}

# Aggregate today's sessions per sport for the "Dagens pass" inventory.
# Thin wrapper over .day_sport_units() (no classification, no filter):
# the inventory lists everything the user did, so it never drops a unit.
.day_per_sport <- function(todays) {
  u <- .day_sport_units(todays, classify = FALSE)
  tibble::tibble(sport = u$sport, n = u$n_segments, km = u$km, min = u$min)
}

# One sport's contribution to a day: "löpning 12.2 km",
# "paddling 26.0 km / 6 h 5 min", "styrketräning 45 min",
# "cykling 9.5 km (2 pass)".
#
# Long efforts get both figures: distance alone told the reader nothing
# about a six-hour paddle, and for a 2.5-hour long run the time is just
# as informative. Sports without a distance (strength, yoga) only ever
# had the time. The 90-minute gate is the same `long` threshold the
# session classifiers use.
#
# Shared by the day summary and the "Tidigare i dag" line in
# session_prose(), so the two notifications describe the same session
# the same way.
.per_sport_fragment <- function(label, n, km, mn) {
  label <- tolower(label)
  dur <- .fmt_duration_sv(mn)
  base <- if (is.finite(km) && km >= 1) {
    if (is.finite(mn) && mn >= .ALT_DUR_LONG && !is.na(dur)) {
      sprintf("%s %s km / %s", label, fmt_dec_sv(km), dur)
    } else {
      sprintf("%s %s km", label, fmt_dec_sv(km))
    }
  } else if (is.finite(mn) && mn > 0 && !is.na(dur)) {
    sprintf("%s %s", label, dur)
  } else {
    label
  }
  # Annotate with pass-count only when more than one session of the
  # same sport was logged that day. Use parenthetical to avoid the
  # ambiguous "Nx Y km" reading (which could be parsed as "N sessions
  # of Y km each" rather than "N sessions totalling Y km").
  if (n > 1) sprintf("%s (%d pass)", base, n) else base
}

# Format the per-sport line: "Löpning 12.2 km + cykling 9.2 km + gång 2.5 km."
.day_sports_line <- function(per_sport) {
  if (nrow(per_sport) == 0) {
    return(NULL)
  }
  parts <- vapply(seq_len(nrow(per_sport)), function(i) {
    .per_sport_fragment(
      .sport_label_sv(per_sport$sport[i]),
      per_sport$n[i], per_sport$km[i], per_sport$min[i]
    )
  }, character(1))
  paste0("Dagens pass: ", paste(parts, collapse = " + "), ".")
}

# The inventory when the full line does not fit.
.day_sports_short <- function(per_sport) {
  if (nrow(per_sport) > 0) {
    sprintf(
      "I dag: %d pass, %s totalt.",
      sum(per_sport$n), .fmt_duration_sv(sum(per_sport$min))
    )
  }
}

# Classify the dominant running session of the day, if any. Returns NULL
# when no running session was performed.
.day_running_class <- function(todays, summaries, hr_max = NULL) {
  runs <- todays %>%
    dplyr::filter(stringr::str_detect(tolower(.data$sport), "running"))
  if (nrow(runs) == 0) {
    return(NULL)
  }
  # If multiple running sessions, take the highest recovery-cost one
  # (high beats moderate beats low) — matches user intuition that a
  # quality session "owns the day" even if a recovery jog followed.
  classes <- lapply(seq_len(nrow(runs)), function(i) {
    classify_session(runs[i, , drop = FALSE],
      hr_max = hr_max,
      summaries = summaries
    )
  })
  costs <- vapply(classes, function(c) {
    .recovery_cost_rank(c$recovery_cost)
  }, integer(1))
  classes[[which.max(costs)]]
}

# Format a duration the way the prose reads it out: "45 min", "2 h 15
# min", "6 h". Durations within five minutes of a whole hour — on
# either side — are read as that whole hour, so a six-hour paddle is
# announced as "6 h" rather than "5 h 58 min".
.fmt_duration_sv <- function(min) {
  if (!is.finite(min)) {
    return(NA_character_)
  }
  if (min < 90) {
    return(sprintf("%d min", round(min)))
  }
  h <- floor(min / 60)
  m <- round(min - h * 60)
  if (m > 55) {
    h <- h + 1
    m <- 0
  }
  if (m < 5) sprintf("%d h", h) else sprintf("%d h %d min", h, m)
}

# Non-running units of a session set, classified, sorted so the
# dominant effort is first: highest recovery cost, ties to longest.
# Shared by .day_alt_class() (today) and .alt_week_stats() (the week) so
# both count and classify the same units.
.alt_units <- function(sessions, summaries = NULL, hr_max = NULL,
                       min_minutes = 20) {
  if (is.null(hr_max)) {
    hr_max <- tryCatch(get_hr_max(summaries, sport = "all"),
      error = function(e) NULL
    )
  }
  u <- .day_sport_units(sessions, hr_max = hr_max, classify = TRUE)
  if (nrow(u) == 0) {
    return(u)
  }
  is_run <- stringr::str_detect(tolower(u$sport), "running")
  is_run[is.na(is_run)] <- FALSE
  u <- u[!is_run & u$min >= min_minutes, , drop = FALSE]
  if (nrow(u) == 0) {
    return(u)
  }
  # Highest recovery cost owns the day; ties go to the longest effort —
  # same rule .day_running_class() applies to running.
  rank <- vapply(u$recovery_cost, .recovery_cost_rank, integer(1))
  u[order(-rank, -u$min), , drop = FALSE]
}

# Turn one row of .alt_units() back into the classify_alt_session()-shape
# list the prose helpers expect.
.alt_unit_to_class <- function(u_row) {
  list(
    class = u_row$class, intensity = u_row$intensity,
    duration_band = u_row$duration_band, duration_min = u_row$min,
    recovery_cost = u_row$recovery_cost, confidence = u_row$confidence,
    modality = u_row$modality, hr_reliability = u_row$hr_reliability,
    sport = u_row$sport
  )
}

# Classify the dominant non-running effort of the day, if any. Returns
# NULL when nothing alternative was done (or nothing long enough).
.day_alt_class <- function(todays, summaries, hr_max = NULL,
                           min_minutes = 20) {
  u <- .alt_units(todays,
    summaries = summaries, hr_max = hr_max,
    min_minutes = min_minutes
  )
  if (nrow(u) == 0) {
    return(NULL)
  }
  .alt_unit_to_class(u[1, , drop = FALSE])
}

# ---- Alternative-training prose fragments ----------------------------------
#
# Composed from a functional fragment plus an optional recovery
# fragment rather than 12 hard-coded sentences, so every claim only has
# to be sourced once.

# Every alternative line opens with the sport, so that it can never be read as
# a second verdict on the run.
#
# Family `aerobic`. "Bygger aerob bas" / "stor aerob volym" rest on
# Stöggl & Sperlich 2014's HVT description (improved fat and glucose
# utilisation, beneficial for long-lasting endurance events) — the same
# source that already carries the endurance and long-run lines in
# .session_line_functional(). "Räknas som veckans kvalitet" is Seiler 2010's
# HIT-frequency rule.
.alt_text_aerobic <- function(class, label, dur) {
  switch(class,
    low_short = ,
    low_medium = sprintf("%s: lugnt pass som är lätt att återhämta sig från.", label),
    low_long = sprintf("%s %s: lugnt och långt, bygger aerob bas.", label, dur),
    low_very_long =
      sprintf("%s %s: lugnt och mycket långt, stor aerob volym.", label, dur),
    moderate_short = sprintf("%s: kort pass i mellanzonen.", label),
    moderate_medium = ,
    moderate_long =
      sprintf("%s i mellanzonen kräver återhämtning även utan löpning.", label),
    moderate_very_long =
      sprintf("%s %s i mellanzonen ger hög belastning.", label, dur),
    hard_short = ,
    hard_medium = sprintf("%s: hårt pass som räknas som ett av veckans kvalitetspass.", label),
    hard_long = ,
    hard_very_long = sprintf("%s: långt och hårt pass, tungt för veckan.", label),
    NULL
  )
}

# Family `other` — strength, studio work, ball sports. No adaptation
# claims: the library holds no read source on strength training, yoga
# or ball sports, so the text only describes the session's role in our
# own bookkeeping.
#
# The low_* branch is currently unreachable (every `other` sport is
# also `intermittent`, which is handled by the neutral wording above);
# it is kept so a continuous non-aerobic modality wouldn't fall through
# to NULL.
.alt_text_other <- function(class, label) {
  base <- switch(class,
    low_short = ,
    low_medium = ,
    low_long = ,
    low_very_long = ,
    moderate_short = sprintf("%s räknas in i veckans belastning.", label),
    moderate_medium = ,
    moderate_long = ,
    moderate_very_long =
      sprintf("%s i mellanzonen kräver återhämtning.", label),
    hard_short = ,
    hard_medium = ,
    hard_long = ,
    hard_very_long =
      sprintf("%s på hög puls räknas som ett av veckans kvalitetspass.", label),
    NULL
  )
  if (is.null(base)) {
    return(NULL)
  }
  if (class %in% c("low_long", "low_very_long")) {
    base <- paste(base, "Längden märks också.")
  }
  base
}

# Functional fragment for the dominant alternative session.
.alt_line_functional <- function(alt, label, dur) {
  cls <- alt$class
  if (is.null(cls) || is.na(cls)) {
    return(NULL)
  }

  # No HR: state what the session was and how long it lasted, nothing
  # else. "Mycket träningstid" is a claim about the dose, not the
  # intensity, so the volume rule survives.
  if (startsWith(cls, "nohr_")) {
    if (alt$duration_min >= .ALT_DUR_LONG) {
      return(sprintf("%s %s ger mycket träningstid i veckan.", label, dur))
    }
    return(sprintf("%s %s.", label, dur))
  }

  # Mean HR underestimates intermittent work, so a low verdict is not
  # evidence of a low load. Never call such a session "lugnt".
  if (identical(alt$hr_reliability, "intermittent") &&
    identical(alt$intensity, "low")) {
    return(sprintf("%s %s räknas in i veckans belastning.", label, dur))
  }

  if (identical(alt$modality, "aerobic")) {
    return(.alt_text_aerobic(cls, label, dur))
  }
  .alt_text_other(cls, label)
}

# Recovery fragment. Wording is lifted from .session_line_recovery() so
# the per-pass and the end-of-day notification sound the same for the
# same physiological situation.
.alt_line_recovery <- function(alt) {
  cost <- alt$recovery_cost
  if (is.null(cost) || is.na(cost)) {
    return(NULL)
  }
  # Without HR there is no intensity claim to make, and every recovery
  # wording contains one.
  if (identical(alt$confidence, "none")) {
    return(NULL)
  }
  if (identical(cost, "high")) {
    return(.RECOVERY_HIGH)
  }
  if (identical(cost, "moderate")) {
    if (identical(alt$intensity, "low")) {
      return(.RECOVERY_VOLUME)
    }
    return(.RECOVERY_MODERATE)
  }
  NULL
}

# Compose the alternative-training line. `run_recovery_cost` is the cost
# the day's running already claimed — when it matches or exceeds the
# alternative one the recovery fragment is dropped, so the notification
# doesn't say the same thing twice.
.day_alt_purpose_line <- function(alt, run_recovery_cost = NULL) {
  if (is.null(alt)) {
    return(NULL)
  }
  label <- .sport_label_sv(alt$sport)
  dur <- .fmt_duration_sv(alt$duration_min)
  if (is.na(dur)) {
    return(NULL)
  }

  functional <- .alt_line_functional(alt, label, dur)
  if (is.null(functional)) {
    return(NULL)
  }

  rec <- .alt_line_recovery(alt)
  if (!is.null(rec) &&
    .recovery_cost_rank(run_recovery_cost) >=
      .recovery_cost_rank(alt$recovery_cost)) {
    rec <- NULL
  }
  unique(c(paste(c(functional, rec), collapse = " "), functional))
}

# Weekly alternative-training dose. Hours are what the athlete
# recognises and the only figure that survives a missing HR reading;
# the TRIMP share is what decides whether the running-specific numbers
# still describe the week.
#
# health_daily is deliberately NULL in both TRIMP calls — everyday
# movement must not enter the denominator, or a step-heavy week drowns
# both running and alternative training.
.alt_week_stats <- function(summaries, on_date, days = 7, hr_max = NULL,
                            hr_rest = NULL, min_minutes = 20) {
  empty <- list(
    hours = 0, share = NA_real_, hard_count = 0L,
    nohr_fraction = NA_real_, n = 0L
  )
  if (is.null(summaries) || nrow(summaries) == 0) {
    return(empty)
  }

  on_date <- as.Date(on_date)
  start <- on_date - (days - 1)
  win <- summaries %>%
    dplyr::filter(
      as.Date(.data$sessionStart) >= start,
      as.Date(.data$sessionStart) <= on_date
    )
  if (nrow(win) == 0) {
    return(empty)
  }

  if (is.null(hr_max)) {
    hr_max <- tryCatch(get_hr_max(summaries, sport = "all"),
      error = function(e) NULL
    )
  }

  # Hours, hard-count and the no-HR share are unit quantities: a sport-
  # day is one session however many segments it holds, so a segmented
  # six-hour paddle is one unit (never four hard passes), and a
  # 3x15-min day is one 45-min unit that clears the 20-min gate (the
  # gate is applied after aggregation, never per segment).
  u <- .alt_units(win,
    summaries = summaries, hr_max = hr_max,
    min_minutes = min_minutes
  )
  if (nrow(u) == 0) {
    return(empty)
  }

  # The TRIMP share is deliberately row-based: compute_trimp() already
  # aggregates per day and applies its own 10-min floor, so it is a
  # separate quantity, not a fifth definition of a session. It answers
  # "what fraction of the week's load was non-running", which is a load
  # ratio, not a session count.
  is_run <- stringr::str_detect(tolower(win$sport), "running")
  is_run[is.na(is_run)] <- FALSE
  alt_rows <- win[!is_run, , drop = FALSE]
  trimp_sum <- function(df) {
    res <- tryCatch(
      compute_trimp(df,
        hr_max = hr_max, hr_rest = hr_rest,
        sport = "all", health_daily = NULL
      ),
      error = function(e) NULL
    )
    if (is.null(res) || nrow(res) == 0) {
      return(NA_real_)
    }
    sum(res$daily_trimp, na.rm = TRUE)
  }
  t_alt <- trimp_sum(alt_rows)
  t_tot <- trimp_sum(win)
  share <- if (is.finite(t_alt) && is.finite(t_tot) && t_tot > 0) {
    t_alt / t_tot
  } else {
    NA_real_
  }

  total_min <- sum(u$min)
  nohr_min <- sum(u$min[u$confidence == "none"])
  list(
    hours = total_min / 60,
    share = share,
    hard_count = as.integer(sum(u$hard)),
    nohr_fraction = if (total_min > 0) nohr_min / total_min else NA_real_,
    n = nrow(u)
  )
}

# Format the weekly alternative-dose line. Returns NULL below the
# mention threshold.
#
# The 25% / 3 h gate is pragmatic, not research-backed: 25% is the
# point where a quarter of the week's load sits outside running and the
# running-specific numbers stop describing the week, and 3 h is the
# reserve gate for weeks where HR is missing and the share can't be
# trusted.
.alt_week_dose_line <- function(alt_week) {
  hours <- alt_week$hours
  share <- alt_week$share
  if (!is.finite(hours) || hours <= 0) {
    return(NULL)
  }
  mention <- (is.finite(share) && share >= 0.25) || hours >= 3
  if (!mention) {
    return(NULL)
  }

  nohr <- alt_week$nohr_fraction
  share_trustworthy <- is.finite(share) &&
    (!is.finite(nohr) || nohr < 0.25)
  opening <- sprintf(
    "Annan träning senaste 7 dagarna: %s h", fmt_dec_sv(hours)
  )
  if (!share_trustworthy) {
    return(paste0(opening, "."))
  }
  sprintf("%s, %d %% av belastningen.", opening, round(share * 100))
}

# Compose the dominant-purpose line, "Tröskelpass.", or NULL when no running
# was done.
.day_purpose_line <- function(running_class, n_running) {
  if (is.null(running_class) || running_class$type == "unknown") {
    return(NULL)
  }
  type_sv <- switch(running_class$type,
    recovery = "lugnt löppass",
    endurance = "distanspass",
    long = "långpass",
    tempo = "tröskelpass",
    threshold_intervals = "tröskelintervaller",
    vo2max = "kvalitetspass",
    race_pace = "pass i tävlingsfart",
    race = "pass i tävlingsfart",
    fartlek = "fartlek",
    hill = "backintervaller",
    NULL
  )
  if (is.null(type_sv)) {
    return(NULL)
  }
  if (n_running > 1) {
    sprintf("Viktigast i löpningen: %s.", type_sv)
  } else {
    sprintf(
      "%s%s.", toupper(substr(type_sv, 1, 1)),
      substr(type_sv, 2, nchar(type_sv))
    )
  }
}

# Compose the week-context line. Combines:
#   - Z3-count-this-week (Seiler 2010 "two HIT/week" rule)
#   - rolling 28-day Z2 fraction (Esteve-Lanao 2007 / Stoggl 2014)
#   - the week's alternative-training dose
# Returns NULL when nothing notable to say.
# The 28-day window is the implications-doc default
# (adaptive-signal-per-zone__implications.md §Open questions #1).
#
# session_z3_count() and session_z2_fraction() are running-only and stay
# that way — session_prose() uses the former for per-pass text, and
# quietly widening it would move the meaning of two notifications at
# once. The lines they feed are therefore labelled "(löpning)" instead:
# a week with three hard paddling sessions and no running used to
# produce no week line at all, while the text it did produce claimed to
# describe the whole week.
#
# The overload warning is the exception: Seiler 2010's conclusion is
# about the number of high-intensity endurance sessions, not the number
# of runs, so the combined count drives it. Because mean HR
# underestimates intermittent work, the alternative count can only miss
# a hard session — it can't invent one, so the warning may fail to fire
# but will never fire falsely.
#
# Two HRmax arguments on purpose. When both are NULL each metric
# auto-detects its own anchor — `hr_max` the running one for the
# running-only counters, `hr_max_alt` the all-sport one for the
# alternative figures and compute_trimp() — so an auto-detected run
# doesn't get scored against an all-sport ceiling or vice versa. An
# *explicit* hr_max, by contrast, is a global override the caller has
# chosen for the whole summary (same contract as compute_trimp()'s
# hr_max), and day_summary_prose() passes it to both; overriding the
# denominator everywhere at once is the caller's intent, not a mix-up.
.day_week_line <- function(...) {
  parts <- .day_week_parts(...)
  if (length(parts) > 0) paste(parts, collapse = " ")
}

# The same as separate sentences, named by kind for the priority order.
.day_week_parts <- function(summaries, on_date, hr_max = NULL,
                            hr_rest = NULL, hr_max_alt = NULL) {
  z3_run <- session_z3_count(summaries,
    on_date = on_date, days = 7,
    hr_max = hr_max
  )
  z2_28 <- session_z2_fraction(summaries, on_date = on_date, days = 28)
  alt_week <- .alt_week_stats(summaries, on_date,
    days = 7,
    hr_max = hr_max_alt, hr_rest = hr_rest
  )
  z3_alt <- alt_week$hard_count
  z3_tot <- z3_run + z3_alt

  parts <- character()
  if (z3_tot >= 3) {
    parts["warning"] <- sprintf(
      paste(
        "Hårda pass senaste 7 dagarna: %d (löpning %d, annan träning %d).",
        "Håll koll på återhämtningen."
      ),
      z3_tot, z3_run, z3_alt
    )
  } else {
    if (z3_run == 2) {
      parts["count"] <- "Två kvalitetspass i löpningen på 7 dagar, det är lagom."
    } else if (z3_run == 1) {
      parts["count"] <- "Ett kvalitetspass i löpningen på 7 dagar."
    }
    if (z3_alt >= 1) {
      parts["hard_alt"] <- paste(
        "Dessutom",
        if (z3_alt == 1) "ett hårt pass" else paste(z3_alt, "hårda pass"),
        "i annan träning."
      )
    }
  }

  if (is.finite(z2_28) && z2_28 > 0.20) {
    parts["z2"] <- .z2_sentence(z2_28, 28)
  }

  dose <- .alt_week_dose_line(alt_week)
  if (!is.null(dose)) parts["dose"] <- dose

  parts
}

# Today's TSB (NA when not computable), whether CTL is higher than a week ago
# (day to day it falls on every rest day) and whether it held over four weeks.
.day_load <- function(summaries, health_daily, on_date, hr_max, hr_rest) {
  pmc <- compute_pmc(summaries,
    hr_max = hr_max, hr_rest = hr_rest,
    health_daily = health_daily
  )
  today <- pmc[pmc$date == on_date, ]
  if (nrow(today) == 0 || !is.finite(today$ctl[1])) {
    return(NULL)
  }
  list(
    tsb = today$tsb[1],
    ctl_rising = isTRUE(today$ctl[1] > .ctl_near(pmc, on_date - 7)),
    ctl_held = isTRUE(.ctl_held(today$ctl[1] - .ctl_near(pmc, on_date - 28)))
  )
}

# Daily state line — combines TSB / CTL form context with the morning
# readiness verdict (HRV, sleep, RHR, load, wrist temp). Without this
# blend the day-summary can claim "form på topp" while the morning
# notification flagged Röd, because TSB and readiness use disjoint
# signal sources (training-load vs autonomic / sleep). Real example
# from logs/notifications.jsonl on 2026-05-09:
#   07:41  Dagsform 🟡 Gul 43 (HRV 32 ms, -56 vs 7d). TSB +11.3.
#   11:49  Dagsform uppdaterad: ⇒ 🔴 Röd 40.
#   21:30  "Vilodag. Form på topp — bra läge för kvalitet eller tävling."
# That last line contradicted the day's readiness verdict. Fixed by
# letting Gul/Röd readiness override or qualify the TSB phrasing.
#
# say_unjudged = FALSE leaves out "Dagsformen kan inte bedömas än": the
# session notification is about the session, not about missing health data.
.day_state_line <- function(...) {
  parts <- .day_state_parts(...)
  if (length(parts) > 0) paste(parts, collapse = " ")
}

# The same as separate sentences: "verdict" (the form, or that it cannot be
# judged) and "load" (what TSB says).
.day_state_parts <- function(summaries, health_daily, on_date,
                             hr_max = NULL, hr_rest = NULL,
                             readiness = NULL, rest_day = FALSE,
                             say_unjudged = TRUE) {
  load <- tryCatch(
    .day_load(summaries, health_daily, on_date, hr_max, hr_rest),
    error = function(e) NULL
  ) %||% list(tsb = NA_real_, ctl_rising = FALSE, ctl_held = FALSE)

  # `readiness` is normally derived inside this function; tests can
  # inject a pre-built list directly.
  if (is.null(readiness) && !is.null(health_daily) &&
    inherits(health_daily, "data.frame") &&
    nrow(health_daily) > 0) {
    readiness <- tryCatch(
      health_insight_readiness(
        traning_data(summaries = summaries, health_daily = health_daily),
        hr_max = hr_max, hr_rest = hr_rest,
        on_date = on_date
      ),
      error = function(e) NULL
    )
  }

  status <- readiness$status %||% NA_character_
  if (!status %in% c("Grön", "Gul", "Röd")) {
    status <- NA_character_
  }

  quality <- .readiness_quality_note(
    readiness$kvalitet,
    readiness$components %||% list()
  )

  # At minimal quality there is no verdict and no advice, on any surface.
  # On 2026-07-21 the one-component verdict was not merely thin but
  # inverted — Röd 21 against an actual 85 Grön once the gap was
  # backfilled — and it carried advice.
  if (!is.null(quality$unjudged)) {
    status <- NA_character_
  }

  stance <- .day_stance(status, load$tsb, rest_day)
  tsb_text <- .line_tsb_context(
    stance, load$tsb, load$ctl_rising, load$ctl_held
  )

  # Grön and no verdict: the load sentence says it all.
  if (is.na(status) || status == "Grön") {
    return(c(
      verdict = if (say_unjudged) quality$unjudged, load = tsb_text
    ))
  }

  score <- readiness$score
  ball <- if (status == "Röd") "\U0001F534" else "\U0001F7E1"
  score_str <- if (is.finite(score)) sprintf(" %.0f", score) else ""
  prefix <- paste0(
    "Dagsform ", ball, " ", status, score_str, quality$suffix
  )

  if (status == "Röd") {
    # Hard override — TSB form claim could actively mislead
    # the user when autonomic/sleep signals are degraded.
    return(c(
      verdict = paste0(prefix, ". Vila eller ta det lugnt i morgon.")
    ))
  }
  # A deep-load sentence already carries the advice.
  advice <- if (stance == "håll") ", så avvakta med hårda pass." else "."
  c(verdict = paste0(prefix, advice), load = tsb_text)
}

# Does the day's active_energy look like a workout happened, even though
# none was logged? Metrics carry a shadow of training: a substantial
# session that never synced still leaves an unmistakable energy imprint.
# Measured 2026-05..07: rest days median ~1900 kJ (max 2589), workout
# days ~4000, and 2026-07-21 (the paddling that never synced) 7804 — four
# times the rest baseline.
#
# The test is personal and self-calibrating: today's active_energy above
# the 90th percentile of the trailing 30 days — the top tenth of one's
# own recent daily energy. A fixed multiple of a rest baseline drifts
# with season and fitness and needs a hand-picked number; the percentile
# does not. Validated on the live cache: 21 Jul (7804) is above its
# window q90 → "high"; 14 Jun (1248) and 16 Jul (2589) are not → "rest";
# zero false positives on real rest days.
#
# Returns "high", "rest", or "insufficient" (too little history, or no
# reading for the day). Callers hedge on "high" and "insufficient" and
# only trust a genuine rest day on "rest".
#
# Deliberate blind spot: a light missed session (~2100 kJ) is
# indistinguishable from an active rest day (~2600) and reads "rest".
# That is the accepted small harm — a quiet degradation, not a false
# claim — and walks are logged as workouts (Utomhus_Gang), so a big walk
# arrives as a session rather than only as energy, which caps the NEAT
# false-positive rate.
.day_energy_verdict <- function(health_daily, date,
                                window_days = 30, min_days = 14) {
  if (is.null(health_daily) || !inherits(health_daily, "data.frame") ||
    nrow(health_daily) == 0 ||
    !all(c("date", "metric", "value") %in% names(health_daily))) {
    return("insufficient")
  }
  ae <- health_daily[
    health_daily$metric == "active_energy",
    c("date", "value")
  ]
  ae <- ae[!is.na(ae$value), ]
  if (nrow(ae) == 0) {
    return("insufficient")
  }
  ae$date <- as.Date(ae$date)
  today <- ae$value[ae$date == date]
  if (length(today) == 0) {
    return("insufficient")
  }
  today <- max(today)
  win <- ae$value[ae$date < date & ae$date >= date - window_days]
  if (length(win) < min_days) {
    return("insufficient")
  }
  q90 <- as.numeric(stats::quantile(win, 0.90, names = FALSE))
  if (today > q90) "high" else "rest"
}

# Rest-day guard: zero sessions can mean "rested" or "the workout feed
# died". Returns the workout flow from data_freshness() when the day's
# emptiness is not trustworthy, NULL when "Vilodag." stands.
#
# Decision tree, in order:
#   1. Positive evidence the cache is incomplete — a queue in flight, or
#      a stuck import — hedges regardless of energy: the data provably
#      has not landed.
#   2. Otherwise, if the workout flow is fresh, nothing to hedge.
#   3. Workout flow stale. If metrics are ALSO stale (or there is too
#      little energy history to judge), both sources are silent — an
#      unambiguous outage — so hedge.
#   4. Metrics fresh but workouts stale: the ambiguous case. Let the
#      day's active_energy break the tie — a session-less day carrying a
#      workout-sized energy imprint almost certainly means a session
#      that did not sync (hedge); rest-level energy means genuine rest
#      (NULL).
#
# A stale metric feed on its own never turns a genuine rest day into a
# data-missing claim — it only escalates the ambiguous case to "can't
# rule out a missed sync".
#
# Only current-day summaries are guarded. A summary for a day well in
# the past is computed from an archive that has long since been
# completed, so a feed that is quiet *today* says nothing about it —
# and measuring against Sys.time() there would retro-flag every
# historical rest day.
.day_freshness_guard <- function(date, summaries, health_daily,
                                 freshness = NULL) {
  # The date gate is unconditional. Conjoining it with `is.null(freshness)`
  # would let an injected verdict reach a historical day, which is the
  # one case the gate exists to prevent — an injection seam must not
  # double as an escape hatch from an invariant.
  if (date < Sys.Date() - 1) {
    return(NULL)
  }
  fresh <- freshness %||% .day_freshness(summaries, health_daily)
  workouts <- fresh$flows$workouts
  if (is.null(workouts)) {
    return(NULL)
  }

  # 1a. A queue the receiver has taken in but not yet imported makes the
  # flow demonstrably alive — and the day's material demonstrably
  # incomplete. The doctor check reads the first meaning; here we need
  # the second, because sessions sitting in that queue are exactly the
  # ones missing from `summaries` when we would otherwise say "Vilodag."
  if (isTRUE(workouts$in_flight)) {
    workouts$prose <- workouts$prose_pending
    return(workouts)
  }
  # 1b. A stuck import is positive proof the cache is incomplete.
  if (identical(workouts$queue_state, "stuck")) {
    return(workouts)
  }

  # 2. Workout flow fresh — a genuine rest day.
  if (isTRUE(workouts$ok)) {
    return(NULL)
  }

  # 3. Both flows silent — an unambiguous outage, or too little energy
  # history to judge. Hedge.
  metrics <- fresh$flows$metrics
  if (is.null(metrics) || !isTRUE(metrics$ok)) {
    return(workouts)
  }
  verdict <- .day_energy_verdict(health_daily, date)
  if (verdict == "insufficient") {
    return(workouts)
  }

  # 4. Metrics fresh: the energy imprint breaks the tie.
  if (verdict == "high") {
    return(workouts)
  }
  NULL
}

# The probe must never delay or break the 21:30 notification: it is wrapped
# in tryCatch and the HTTP timeout is short.
.day_freshness <- function(summaries, health_daily) {
  tryCatch(
    data_freshness(
      health_daily = health_daily, summaries = summaries,
      status_fetch = function() .receiver_status(timeout = 3L)
    ),
    error = function(e) NULL
  )
}

# A day without sessions is a rest day only if workouts have been delivered
# at this hour or later. Measured on the 90 evenings 2026-09-28 to 12-26
# (scripts/analysis/notify_stance/evening.R): all 20 "Vilodag." were wrong,
# and 18 is the lowest limit that catches every one of them.
.EVENING_DELIVERY_HOUR <- 18L

# Has the phone delivered workouts late enough on `date` for silence to mean
# rest? A Garmin import is no evidence: one with a session from today would
# not leave the day empty. Older days are complete.
.workouts_delivered <- function(freshness, date) {
  if (date < Sys.Date() - 1) {
    return(TRUE)
  }
  limit <- as.POSIXct(sprintf("%s %02d:00", date, .EVENING_DELIVERY_HOUR))
  isTRUE(freshness$flows$workouts$last_data >= limit)
}

# The summary of a day without registered sessions.
.day_without_sessions <- function(date, summaries, health_daily, freshness,
                                  hr_max, hr_rest, lead = NULL) {
  if (is.null(freshness) && date >= Sys.Date() - 1) {
    freshness <- .day_freshness(summaries, health_daily)
  }
  stale <- .day_freshness_guard(date, summaries, health_daily, freshness)
  if (!is.null(stale)) {
    # No state line in the hedge case. The guard fires here only when
    # the cache is missing sessions — a stuck/interrupted sync, or a
    # session-less day whose energy imprint says a workout went
    # unsynced — so .day_state_line()'s TSB half, computed from that
    # incomplete `summaries`, is unreliable *here specifically*.
    # Appending it in the hedge case revived the original contradiction
    # one class over: "underlaget är ofullständigt. Form på topp — bra
    # läge för kvalitet eller tävling.", a confident training cue built
    # on data we just called incomplete (cf. the 2026-05-09 note on
    # .day_state_line). The readiness half can be fresh, but it travels
    # with the unreliable TSB half through one function, so the honest
    # move is to drop the whole line.
    return(.fit_notification(list(
      .part(0, lead),
      .part(
        1, paste("Inga registrerade pass.", stale$prose),
        "Inga registrerade pass, och underlaget är ofullständigt."
      )
    )))
  }
  # Sessions of a day that is not over may still come in, so its silence is
  # never called rest: they have arrived later the same evening.
  rest_day <- date < Sys.Date() && .workouts_delivered(freshness, date)
  opening <- if (rest_day) "Vilodag." else "Inga pass har kommit in ännu."
  if (is.null(summaries) || nrow(summaries) == 0) {
    return(.fit_notification(list(.part(0, lead), .part(1, opening))))
  }
  # Not a known rest day: the state line then never urges quality or racing.
  state <- .day_state_parts(summaries, health_daily, date, hr_max, hr_rest,
    rest_day = rest_day
  )
  .fit_notification(list(
    .part(0, lead),
    .part(1, opening),
    .part(2, unname(state["verdict"])),
    .part(3, unname(state["load"]))
  ))
}

# A day with only easy walking is a rest day. "Easy" is the day's training load
# (TRIMP) from the walks. Measured on 2025-12-29 to 2026-12-28
# (scripts/analysis/notify_stance/restday.R): the lightest day with a run had
# 28, and 68 of 76 walk-only days were at or under 20.
.EASY_WALK_MAX_TRIMP <- 20

# TRIMP of a day whose sessions are all walks, 0 without sessions. NA when the
# day has another sport, or a walk whose load cannot be computed.
.walk_day_trimp <- function(summaries, date, health_daily = NULL,
                            hr_max = NULL, hr_rest = NULL) {
  if (.day_session_count(summaries, date) == 0L) {
    return(0)
  }
  todays <- summaries[which(as.Date(summaries$sessionStart) == date), ]
  hr <- as.numeric(todays[["avgHeartRateMoving"]])
  # A summaries frame without the pulse column gives no value at all.
  if (!all(tolower(todays$sport) %in% "walking") ||
    length(hr) != nrow(todays) || !isTRUE(all(hr > 0))) {
    return(NA_real_)
  }
  load <- compute_trimp(todays,
    hr_max = hr_max %||% get_hr_max(summaries, sport = "all"),
    hr_rest = hr_rest %||% get_hr_rest(date, health_daily = health_daily)
  )
  sum(load$daily_trimp)
}

# The one definition of a rest day, over the sessions that are known.
.is_rest_day <- function(summaries, date, ...) {
  isTRUE(.walk_day_trimp(summaries, date, ...) <= .EASY_WALK_MAX_TRIMP)
}

# A walk-only day counts as rest once its sessions can be trusted to be in:
# nothing queued or stuck, and a delivery that evening. A run that comes in
# later sends a corrected summary.
.walk_rest_confirmed <- function(summaries, date, health_daily, freshness,
                                 hr_max, hr_rest) {
  if (!.is_rest_day(summaries, date,
    health_daily = health_daily, hr_max = hr_max, hr_rest = hr_rest
  )) {
    return(FALSE)
  }
  if (is.null(freshness) && date >= Sys.Date() - 1) {
    freshness <- .day_freshness(summaries, health_daily)
  }
  is.null(.day_freshness_guard(date, summaries, health_daily, freshness)) &&
    .workouts_delivered(freshness, date)
}

# Number of sessions the summary of a day rests on, 0 when it calls the day
# empty. The receiver compares it to decide whether a correction is due.
.day_session_count <- function(summaries, date) {
  if (is.null(summaries) || nrow(summaries) == 0) {
    return(0L)
  }
  per_sport <- .day_per_sport(
    dplyr::filter(summaries, as.Date(.data$sessionStart) == date)
  )
  if (sum(per_sport$min) < 1) 0L else sum(per_sport$n)
}

# ---- Main entry ------------------------------------------------------------

#' Generate end-of-day qualitative summary prose
#'
#' Aggregates Garmin + HAE sessions for a date and frames the day's
#' stimulus in week and form context. Returns Swedish prose suitable
#' for a single push notification (1--3 short sentences). A day without
#' sessions gives "Inga pass har kommit in ännu." plus an optional form-context
#' line; "Vilodag." is only said of a day that is over.
#'
#' Triggered by a systemd timer at ~21:30 on kailash; see
#' \code{python/traning_cli/server/deploy/traning-daysummary.timer}.
#'
#' @param summaries Garmin summaries data frame from \code{my_dbs_load()}.
#'   Must already include HAE workouts (i.e., post
#'   \code{import_hae_workouts()}).
#' @param date Date of interest (default today).
#' @param hr_max Optional HRmax. NULL = auto-detect.
#' @param hr_rest Optional HRrest.
#' @param health_daily Optional long-format tibble from
#'   \code{load_health_data()}. NULL = auto-load. The day-summary uses
#'   this to align its form-narrative with the morning readiness
#'   verdict (Grön / Gul / Röd) — without it, TSB-only phrasing can
#'   contradict the day's autonomic/sleep state.
#' @param freshness Optional pre-computed \code{data_freshness()} list.
#'   NULL = probe the receiver (current-day summaries only). Supply
#'   this in tests to avoid network access.
#' @param correction TRUE when a summary already sent is sent again; the
#'   text then opens with "Rättad summering.".
#' @return Character string. Always non-empty and within the notification
#'   length limit, or a data-is-missing line when the feed has gone quiet.
#' @export
day_summary_prose <- function(summaries, date = Sys.Date(),
                              hr_max = NULL, hr_rest = NULL,
                              health_daily = NULL,
                              freshness = NULL,
                              correction = FALSE) {
  date <- as.Date(date)
  lead <- if (correction) "Rättad summering."

  # Loaded before the empty-summaries branch: the freshness guard uses
  # the newest health-metric day as fallback when the receiver does not
  # answer, and that branch is exactly where the guard matters most.
  if (is.null(health_daily)) {
    health_daily <- tryCatch(load_health_data(),
      error = function(e) NULL
    )
  }

  if (.day_session_count(summaries, date) == 0L) {
    return(.day_without_sessions(
      date, summaries, health_daily, freshness, hr_max, hr_rest, lead
    ))
  }

  todays <- summaries %>%
    dplyr::filter(as.Date(.data$sessionStart) == date)
  per_sport <- .day_per_sport(todays)

  cls <- .day_running_class(todays, summaries, hr_max = hr_max)
  # na.rm: str_detect() returns NA for an NA sport, and without this the
  # sum is NA and the `n_running > 1` test in .day_purpose_line() errors,
  # dropping the whole summary. A day with a run plus an unmapped
  # (NA-sport) session would otherwise get no prose at all — the same
  # hidden-activity failure as the NANA case, via a different path.
  n_running <- sum(stringr::str_detect(tolower(todays$sport), "running"),
    na.rm = TRUE
  )
  # One all-sport HRmax anchor for every alternative-training figure in
  # this summary — the same denominator compute_trimp() uses — resolved
  # once so the day line and the week line can't disagree.
  hr_max_alt <- hr_max
  if (is.null(hr_max_alt)) {
    hr_max_alt <- tryCatch(get_hr_max(summaries, sport = "all"),
      error = function(e) NULL
    )
  }

  # Alternative training gets its own line, after the running one —
  # running is the main form, so it speaks first. On a day without
  # running this line takes the running line's place.
  alt <- .day_alt_class(todays, summaries, hr_max = hr_max_alt)
  l_alt <- .day_alt_purpose_line(
    alt,
    run_recovery_cost = if (is.null(cls)) NULL else cls$recovery_cost
  )

  state <- .day_state_parts(summaries, health_daily, date, hr_max, hr_rest,
    rest_day = .walk_rest_confirmed(
      summaries, date, health_daily, freshness, hr_max, hr_rest
    )
  )
  week <- .day_week_parts(summaries, date,
    hr_max = hr_max,
    hr_rest = hr_rest, hr_max_alt = hr_max_alt
  )

  # Priority order: docs/dev/notify-stance.md, "Längd".
  .fit_notification(list(
    .part(0, lead),
    .part(1, .day_sports_line(per_sport), .day_sports_short(per_sport)),
    .part(5, .day_purpose_line(cls, n_running)),
    .part(if (isTRUE(alt$recovery_cost == "high")) 4 else 7, l_alt),
    .part(2, unname(state["verdict"])),
    .part(6, unname(state["load"])),
    .part(3, unname(week["warning"])),
    .part(8, unname(week["count"])),
    .part(8, unname(week["hard_alt"])),
    .part(9, unname(week["z2"])),
    .part(10, unname(week["dose"]))
  ))
}
