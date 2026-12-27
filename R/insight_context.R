# Insight context line — adds one prioritized "trend" sentence to the
# daily readiness notification. Picks at most one of:
#
#   1. "Comeback" streak: today had a run AND the previous run was at
#      least `threshold_days` calendar days ago (default 3). The day
#      count matches Swedish usage — "Första löpningen på 3 dagar"
#      means today minus last-run-date == 3, i.e. 2 rest days in
#      between.
#   2. ACWR commentary: low (< 0.8) or elevated (> 1.3).
#
# HRV has no line here: its component in the push already judges the week
# against the normal zone (docs/dev/hrv-definition.md).
#
# The alcohol line is deliberately NOT a candidate here. It is additive
# and composed in health_insight_readiness(), because the product
# decision is an energy line after every logged evening — as a candidate
# it would fall silent whenever a training-state line had something to
# say, which is most days.
#
# The first match wins; later helpers are only consulted if the
# higher-priority one is silent. Keeps the notification readable —
# no chance of several trend lines piling onto the morning push.
#
# Opt-out: TRANING_NOTIFY_CONTEXT=false in .Renviron.

.notify_context_enabled <- function() {
  v <- tolower(Sys.getenv("TRANING_NOTIFY_CONTEXT", unset = "true"))
  !v %in% c("false", "0", "no", "off")
}


# --- Comeback / streak ------------------------------------------------------

#' Generate a streak-comeback line when today is the first run after a layoff
#'
#' Triggers when today contains a run and the previous run was
#' \code{threshold_days} or more calendar days ago. The day count
#' equals \code{on_date - max(prior_run_dates)} (so 3 = 2 rest days
#' between the two runs); the wording on the Swedish side reads
#' "Första löpningen på N dagar." which matches that arithmetic.
#'
#' @keywords internal
.insight_streak_line <- function(summaries, on_date,
                                 threshold_days = 3L) {
  on_date <- as.Date(on_date)
  if (is.null(summaries) || nrow(summaries) == 0L) {
    return(NULL)
  }
  runs <- .filter_sport(summaries, "running")
  if (nrow(runs) == 0L) {
    return(NULL)
  }

  # Drop sessions whose sessionStart didn't parse — otherwise an NA
  # propagates through max(prior) and the comparison below errors
  # ("missing value where TRUE/FALSE needed").
  run_dates <- unique(as.Date(runs$sessionStart))
  run_dates <- run_dates[!is.na(run_dates)]
  if (length(run_dates) == 0L) {
    return(NULL)
  }
  if (!(on_date %in% run_dates)) {
    return(NULL)
  }

  prior <- run_dates[run_dates < on_date]
  if (length(prior) == 0L) {
    return(NULL)
  }

  days_since_last_run <- as.integer(on_date - max(prior))
  if (days_since_last_run >= threshold_days) {
    return(sprintf(
      "Första löpningen på %d dagar.",
      days_since_last_run
    ))
  }
  NULL
}


# --- ACWR commentary --------------------------------------------------------

#' Generate an ACWR commentary line when the ratio sits in a noteworthy band
#'
#' Uses whole-system ACWR (\code{sport="all"}, auto-mode "trimp") so the
#' commentary in the morning push reflects the same scope as the rest of
#' the daily picture — vandring och cykling räknas också. The km-based
#' running ACWR is still available via \code{report_acwr()}.
#'
#' @keywords internal
.insight_acwr_line <- function(summaries, on_date, health_daily = NULL,
                               load_flag = FALSE) {
  if (is.null(summaries) || nrow(summaries) == 0L) {
    return(NULL)
  }
  acwr_tbl <- tryCatch(
    compute_acwr(summaries, sport = "all", health_daily = health_daily),
    error = function(e) NULL
  )
  if (is.null(acwr_tbl) || nrow(acwr_tbl) == 0L) {
    return(NULL)
  }
  row <- acwr_tbl[acwr_tbl$date == as.Date(on_date), , drop = FALSE]
  if (nrow(row) == 0L) {
    return(NULL)
  }

  acwr <- row$acwr[[1]]
  if (!is.finite(acwr) || acwr <= 0) {
    return(NULL)
  }

  # Facts only, no recovery claim or instruction: the line is appended
  # whatever today's verdict is (docs/dev/notify-stance.md).
  # Limits and words are those of the dashboard chart (.ACWR_BANDS).
  low <- .ACWR_BANDS[[1]]
  high <- .ACWR_BANDS[[3]]
  top <- .ACWR_BANDS[[4]]
  note <- if (acwr < low$high) {
    # A flagged "hög akut volym" yesterday would read as the opposite.
    if (load_flag) {
      return(NULL)
    }
    ""
  } else if (acwr > top$low) {
    paste0(", ", top$label)
  } else if (acwr > high$low) {
    paste0(", ", high$label)
  } else {
    return(NULL)
  }
  sprintf(
    "Senaste veckans träningsbelastning är %.0f %% av fyraveckorssnittet%s.",
    acwr * 100, note
  )
}


# --- Composer ---------------------------------------------------------------

#' Pick at most one insight-context line, by priority
#'
#' Priority order is fixed:
#' \enumerate{
#'   \item Comeback streak (\code{.insight_streak_line}).
#'   \item ACWR commentary (\code{.insight_acwr_line}).
#' }
#'
#' The alcohol line is not among them. It carries an energy figure that
#' is due after every logged evening, so it is attached additively by
#' \code{health_insight_readiness()} rather than competing for this one
#' slot.
#'
#' Returns \code{NULL} when no helper has anything to say.
#'
#' @keywords internal
.insight_context_line <- function(summaries, health_daily, on_date,
                                  load_flag = FALSE) {
  candidates <- list(
    function() .insight_streak_line(summaries, on_date),
    function() {
      .insight_acwr_line(summaries, on_date,
        health_daily = health_daily, load_flag = load_flag
      )
    }
  )
  for (fn in candidates) {
    line <- tryCatch(fn(), error = function(e) NULL)
    if (!is.null(line) && length(line) == 1L && nzchar(line)) {
      return(line)
    }
  }
  NULL
}
