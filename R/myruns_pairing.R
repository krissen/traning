# Which recording belongs to which session.
#
# `myruns` (per-second recordings) is coupled to `summaries` (one row per
# session) by position only. Nothing in the two objects used to be compared,
# so a shifted list looked exactly like a correct one, and heart-rate zones
# and decoupling were computed on another session's data. The recording knows
# when it starts, and that is what the coupling is checked against here.

# Same window as the "same file under another name" check in
# get_new_workouts(). In practice the difference is zero: sessionStart *is*
# the first time stamp of the recording.
.RUN_START_TOLERANCE <- 2

# First time stamp of a recording in epoch seconds. NA for an empty slot and
# for anything that is not a trackeR object, i.e. "cannot be judged".
.run_start <- function(run) {
  if (!inherits(run, "trackeRdata") || length(run) == 0) {
    return(NA_real_)
  }
  first <- as.numeric(attr(run[[1]], "index")[1])
  if (length(first) == 1) first else NA_real_
}

.run_basename <- function(run) {
  file <- attr(run, "file")
  if (is.null(file)) NA_character_ else basename(as.character(file[1]))
}

# Judge every recording against the row it sits on, and move the ones that
# are wrong to the row they belong to.
#
# Only Garmin rows can own a recording; Apple Watch rows have none. A
# recording that already sits right is never moved, and nothing at all is
# touched when all of them do. Two TCX files hold two sessions each and give
# two rows, so their recording is split into one part per session.
#
# Recordings with no row left in `summaries` (the row was evicted, or the
# recording is a second copy of one that has its place) are dropped: no
# caller can reach them, and the TCX file remains on disk.
#
# Returns the repaired list plus the counts the doctor check and
# scripts/myruns_pairing.R report. The counts describe the list as it came
# in.
.pair_myruns <- function(summaries, myruns) {
  n <- nrow(summaries)
  filled <- which(!vapply(myruns, is.null, logical(1)))
  starts <- vapply(myruns, .run_start, numeric(1))
  known <- which(!is.na(starts))

  row_start <- as.numeric(summaries$sessionStart)
  is_garmin <- if ("source" %in% names(summaries)) {
    !(summaries$source %in% "hae")
  } else {
    rep(TRUE, n)
  }

  right <- lengths(myruns[known]) == 1 & known <= n & is_garmin[known] &
    abs(starts[known] - row_start[known]) <= .RUN_START_TOLERANCE
  ok <- known[right %in% TRUE]
  result <- list(
    myruns = myruns, n_runs = length(filled), n_paired = length(ok),
    n_mispaired = length(known) - length(ok), n_moved = 0L, dropped = character(0),
    n_rows_without_run = sum(is_garmin) - sum(is_garmin[filled], na.rm = TRUE)
  )
  if (length(ok) == length(known) || length(row_start) != n) {
    return(result)
  }

  pool <- unlist(
    lapply(myruns[setdiff(known, ok)], function(run) {
      if (length(run) == 1) list(run) else lapply(seq_along(run), function(j) run[j])
    }),
    recursive = FALSE
  )
  pool_start <- round(vapply(pool, .run_start, numeric(1)))
  pool_file <- vapply(pool, .run_basename, character(1))

  # Same file and same start first, so that a second copy of a recording
  # cannot take the place of the one the row was read from.
  free <- setdiff(which(is_garmin), ok)
  row_file <- if ("file" %in% names(summaries)) {
    basename(as.character(summaries$file))
  } else {
    rep(NA_character_, n)
  }
  target <- free[match(
    paste(pool_start, pool_file),
    paste(round(row_start[free]), row_file[free])
  )]
  target[duplicated(target)] <- NA
  rest <- which(is.na(target))
  free <- setdiff(free, target)
  target[rest] <- free[match(pool_start[rest], round(row_start[free]))]
  target[duplicated(target)] <- NA

  placed <- !is.na(target)
  repaired <- vector("list", n)
  repaired[ok] <- myruns[ok]
  repaired[target[placed]] <- pool[placed]

  result$myruns <- repaired
  result$n_moved <- sum(placed)
  # A slot holding something other than a trackeR object cannot be checked,
  # and in a list known to be shifted its position says nothing.
  unknown <- setdiff(filled, known)
  result$dropped <- c(pool_file[!placed], rep(NA_character_, length(unknown)))
  result
}

#' Bring `myruns` back in line with `summaries`
#'
#' `myruns` is coupled to `summaries` by position only. Every recording is
#' checked against the start time of its row; if any of them sits on another
#' session's row, the recordings are re-paired by time stamp. After that the
#' length is corrected by padding with `NULL` placeholders (or dropping
#' unreachable trailing entries).
#'
#' @param summaries Summaries data frame.
#' @param myruns List of trackeR run objects.
#' @return List with `summaries` (unchanged) and a corrected `myruns`.
#' @keywords internal
.align_myruns <- function(summaries, myruns) {
  n <- nrow(summaries)
  if (is.null(myruns)) myruns <- list()

  pairing <- .pair_myruns(summaries, myruns)
  if (pairing$n_mispaired > 0) {
    message(
      "myruns/summaries ur synk: ", pairing$n_mispaired, " av ",
      pairing$n_runs, " inspelningar låg på fel pass — ",
      pairing$n_moved, " flyttade till rätt pass, ",
      length(pairing$dropped), " utan eget pass borttagna."
    )
    myruns <- pairing$myruns
  }
  if (length(myruns) == n) {
    return(list(summaries = summaries, myruns = myruns))
  }

  # An entirely empty myruns is the documented "summaries-only cache"
  # shape, not corruption — pad it without the alarm. A *partial*
  # mismatch is the signal worth surfacing.
  if (length(myruns) > 0) {
    message(
      "myruns/summaries ur synk: ", length(myruns), " run-objekt mot ",
      n, " rader — justerar längden."
    )
  }
  if (length(myruns) < n) {
    myruns <- c(myruns, vector("list", n - length(myruns)))
  } else {
    # Entries past the last summaries row are unreachable by any caller.
    myruns <- myruns[seq_len(n)]
  }
  list(summaries = summaries, myruns = myruns)
}

# Measure the pairing in a cache directory exactly as it is on disk.
# my_dbs_load() repairs what it hands out, so it cannot be used to find out
# whether the files need repair. NULL when either file is missing.
.measure_myruns_pairing <- function(cache_dir) {
  paths <- file.path(cache_dir, c("summaries.RData", "myruns.RData"))
  if (!all(file.exists(paths))) {
    return(NULL)
  }
  env <- new.env(parent = emptyenv())
  for (path in paths) load(path, envir = env)
  summaries <- env$summaries
  class(summaries) <- "data.frame"
  .pair_myruns(summaries, env$myruns)
}
