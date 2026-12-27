# Device log: read + query the daterad enhetslogg (watch/firmware
# changes), and small ggplot2 helpers to mark those changes on health
# and Garmin-based plots.
#
# Schema (see $TRANING_DATA/kristian/devices.csv, written by the Python
# CLI/FIT-scan track):
#   valid_from,platform,model,os_version,certainty,origin,note
#   - valid_from: YYYY-MM-DD, the file is newest-first
#   - platform:   apple_watch | garmin
#   - model / os_version: may be empty
#   - certainty:  exact | known_since
#   - origin:     manual | fit | tcx | healthkit — fit/tcx are derived
#     from the historical Garmin FIT/TCX archive, healthkit from an
#     Apple HealthKit export. All four are treated identically
#     everywhere in R/Vayu; origin only matters as provenance for the
#     row, never as a filter condition here.
#   - note:       free text
#
# The file may not exist yet (or ever, for a user who never records
# device changes) — read_device_log() treats a missing file as "no
# changes", not an error, so every downstream consumer degrades to
# "no annotation" rather than crashing.

# Internal helper: resolve the default devices.csv path.
.default_device_log_path <- function() {
  data_root <- Sys.getenv("TRANING_DATA", unset = NA_character_)
  if (is.na(data_root) || !nzchar(data_root)) {
    return(NA_character_)
  }
  file.path(data_root, "kristian", "devices.csv")
}

# Internal helper: the empty tibble shape read_device_log()/device_changes()
# always fall back to, so callers never need to branch on "no data".
.empty_device_log <- function() {
  tibble::tibble(
    valid_from = as.Date(character()),
    platform   = character(),
    model      = character(),
    os_version = character(),
    certainty  = character(),
    origin     = character(),
    note       = character()
  )
}

# Internal helper: coerce a from/to bound (character, Date, or NULL) to
# Date or NULL, without erroring on NA/"".
.as_date_or_null <- function(x) {
  if (is.null(x) || (length(x) == 1 && is.na(x))) {
    return(NULL)
  }
  as.Date(x)
}

# Internal helper: strip an os_version string to its leading numeric run
# ("9.1" -> "9.1", "watchOS 26.6" -> "26.6") so numeric_version() (which
# errors on non-numeric components) can rank it. Mirrors Python's
# log.py:_version_sort_key(). Unparseable/empty input becomes "0",
# which numeric_version() ranks below any real version — "unparseable
# never outranks a real one," the same rule as the Python mirror.
.version_for_compare <- function(os_version) {
  extracted <- stringr::str_extract(os_version, "[0-9]+(\\.[0-9]+)*")
  dplyr::coalesce(extracted, "0")
}

# Internal helper: prefix marking a "samma dag: ..." fragment in a note.
.SAMMA_DAG_PREFIX <- "samma dag: "

# Internal helper: `note` split on "; " into its individual fragments,
# empties dropped. Mirrors Python's log.py:_split_note_segments().
.split_note_segments <- function(note) {
  if (!nzchar(note)) {
    return(character(0))
  }
  segs <- strsplit(note, "; ", fixed = TRUE)[[1]]
  segs[nzchar(segs)]
}

# Internal helper: split `note` into (non-"samma dag" fragments,
# already-absorbed version set). Mirrors Python's
# log.py:_extract_absorbed_versions() — see that function's docstring;
# handles one or more "samma dag: ..." fragments, not just one, in case
# `note` is pre-canonical dirty input.
.extract_absorbed_versions <- function(note) {
  segs <- .split_note_segments(note)
  is_samma_dag <- startsWith(segs, .SAMMA_DAG_PREFIX)
  rest <- segs[!is_samma_dag]
  absorbed <- character(0)
  if (any(is_samma_dag)) {
    lists <- substring(segs[is_samma_dag], nchar(.SAMMA_DAG_PREFIX) + 1)
    absorbed <- unlist(strsplit(lists, ", ", fixed = TRUE))
    absorbed <- absorbed[nzchar(absorbed)]
  }
  list(rest = rest, absorbed = unique(absorbed))
}

# Internal helper: rebuild `winner`'s note canonically from `winner` +
# `losers`. Mirrors Python's log.py:_merge_day_group() — see that
# function's docstring for the full rationale (Nagelfar issue-001,
# round 2: appending deduplicated-by-exact-phrase-text still grew the
# note without bound whenever a loser's own note contained "; ", since
# a phrase built from it could never match itself verbatim again on a
# later split).
#
# The note is always exactly `<base note> + "; samma dag: " + "<v1>,
# <v2>, ..."` (the "samma dag" part omitted when nothing was absorbed).
# Base note = winner's own note with any "samma dag: ..." fragment(s)
# stripped (.extract_absorbed_versions()). Absorbed versions = the
# union of what the winner's note already listed, each loser's own
# (model-qualified when the model differs) version, and anything
# already listed in a loser's OWN note — minus the winner's own
# version, in plain and model-qualified form (it can arrive via a
# loser's leftover note, from an earlier collapse where today's winner
# itself lost; listing the row's own version as superseded the same
# day is noise) — sorted, deduplicated, semantic version order, so the
# result never depends on processing order or how many times this runs.
# A loser's own note is preserved ONLY when its origin is "manual" (a
# scanner's provenance note is never copied — it describes a row that
# no longer exists on its own), as a "(manuell: ...)" fragment with
# "; " replaced by ", " so it can't be mistaken for a fragment
# boundary later, deduplicated against the base note.
.merge_day_group <- function(winner, losers) {
  if (nrow(losers) == 0) {
    return(winner)
  }

  parsed <- .extract_absorbed_versions(winner$note)
  base_segments <- parsed$rest
  absorbed <- parsed$absorbed

  for (i in seq_len(nrow(losers))) {
    l <- losers[i, ]
    what <- if (identical(l$model, winner$model)) {
      l$os_version
    } else {
      trimws(paste(l$model, l$os_version))
    }
    if (nzchar(what)) {
      absorbed <- union(absorbed, what)
    }
    loser_parsed <- .extract_absorbed_versions(l$note)
    absorbed <- union(absorbed, loser_parsed$absorbed)

    if (identical(l$origin, "manual") && nzchar(l$note)) {
      manual_fragment <- paste0(
        "(manuell: ", gsub("; ", ", ", l$note, fixed = TRUE), ")"
      )
      if (!(manual_fragment %in% base_segments)) {
        base_segments <- c(base_segments, manual_fragment)
      }
    }
  }

  if (!is.na(winner$os_version) && nzchar(winner$os_version)) {
    self_versions <- unique(c(
      winner$os_version, trimws(paste(winner$model, winner$os_version))
    ))
    absorbed <- setdiff(absorbed, self_versions)
  }

  segments <- base_segments
  if (length(absorbed) > 0) {
    ordered <- absorbed[order(numeric_version(.version_for_compare(absorbed)), absorbed)]
    segments <- c(segments, paste0(.SAMMA_DAG_PREFIX, paste(ordered, collapse = ", ")))
  }

  winner$note <- paste(segments, collapse = "; ")
  winner
}

# Internal helper: pick the winning row (by index into `group`) within a
# same-(platform, day) group that has no time information to order by —
# see .collapse_same_day_rows(). Mirrors Python's
# log.py:_resolve_day_group_winner().
#
# Rule 2: if the group spans more than one distinct model, the winner
# is whichever model differs from `previous_model` (the platform's
# resolved model on the immediately preceding day) — a device swap IS
# that day's real change, even when the new device happens to report a
# lower os_version than the one it replaced (Nagelfar rond 2: a Series
# 4 on 9.1 swapped for an Ultra (gen 1) on 9.0.1 the same day must
# resolve to the Ultra, not "the higher version"). Falls through to
# rule 3 when there's no previous_model to compare against, or when
# more than one model in the group is "new" (ambiguous — no single
# swap target to prefer).
#
# Rule 3: highest parsed os_version wins, over whichever candidate pool
# rule 2 left in play — the full group when rule 2 didn't narrow it, or
# just the "new" models when it did.
.resolve_day_group_winner_idx <- function(group, previous_model) {
  models <- unique(group$model)
  pool_idx <- seq_len(nrow(group))
  if (length(models) > 1 && !is.null(previous_model)) {
    new_idx <- which(group$model != previous_model)
    new_models <- unique(group$model[new_idx])
    if (length(new_models) == 1) {
      pool_idx <- new_idx
    }
  }
  versions <- numeric_version(.version_for_compare(group$os_version[pool_idx]))
  pool_idx[which.max(versions)]
}

# Internal helper: enforce the devices.csv invariant defensively on
# read — at most one row per (platform, valid_from). devices.csv only
# carries a date, never a time; Python's write_devices()
# (python/traning_cli/devices/log.py) is the primary enforcement point
# and cleans the file on every write, but a file written by hand, or by
# a pre-invariant version of that code, can still be dirty when R reads
# it. Without this, an out-of-order same-day pair — nagelfar: an Apple
# Watch Ultra (gen 1) arriving on watchOS 9.0.1 and updating itself to
# 9.1 later the same day, both dated 2022-10-06 — would misorder
# whichever downstream consumer sorts by valid_from alone (this
# produced a fictitious "downgrade to 9.0.1" in Vayu's device-change
# note).
#
# Groups are resolved per platform, in ASCENDING date order, threading
# each platform's resolved model on day N forward as `previous_model`
# for day N+1's decision (see .resolve_day_group_winner_idx()) — a
# group of one passes through unchanged; every other row in a larger
# group is folded into the winner's note (.merge_day_group()) instead
# of surviving as its own row. certainty/origin follow the winner
# unchanged. R never has real intra-day chronology to fall back on
# (unlike Python's scan-time collapse for HealthKit, which does) — by
# the time a row reaches this file it has already lost any time
# component the source might have carried.
#
# Idempotent — an already-collapsed log round-trips through this
# unchanged (every group already has size 1).
.collapse_same_day_rows <- function(log) {
  if (nrow(log) == 0) {
    return(log)
  }

  platforms <- unique(log$platform)
  per_platform <- lapply(platforms, function(p) {
    platform_rows <- log[log$platform == p, , drop = FALSE]
    days <- sort(unique(platform_rows$valid_from)) # ascending: oldest day first
    previous_model <- NULL
    day_results <- vector("list", length(days))
    for (i in seq_along(days)) {
      group <- platform_rows[platform_rows$valid_from == days[i], , drop = FALSE]
      if (nrow(group) == 1) {
        winner <- group
      } else {
        winner_idx <- .resolve_day_group_winner_idx(group, previous_model)
        winner <- .merge_day_group(group[winner_idx, ], group[-winner_idx, , drop = FALSE])
      }
      day_results[[i]] <- winner
      previous_model <- winner$model
    }
    dplyr::bind_rows(day_results)
  })

  dplyr::bind_rows(per_platform) |> dplyr::arrange(dplyr::desc(.data$valid_from))
}

#' Read the device log
#'
#' Reads the daterad device-change log written by the Python
#' \code{traning devices} CLI / FIT scan. A missing file is not an
#' error — it means no device changes have been recorded yet, so an
#' empty (but correctly typed) tibble is returned. Defensively enforces
#' the file's own invariant — at most one row per
#' \code{(platform, valid_from)} — via \code{.collapse_same_day_rows()},
#' in case the file on disk predates that invariant or was hand-edited;
#' the write-time enforcement in \code{python/traning_cli/devices/log.py}
#' is the primary source of truth.
#'
#' @param path Path to \code{devices.csv}. Defaults to
#'   \code{$TRANING_DATA/kristian/devices.csv}.
#' @return Tibble with columns \code{valid_from} (Date), \code{platform},
#'   \code{model}, \code{os_version}, \code{certainty}, \code{origin},
#'   \code{note} — sorted newest first.
#' @export
read_device_log <- function(path = .default_device_log_path()) {
  if (is.na(path) || !nzchar(path) || !file.exists(path)) {
    return(.empty_device_log())
  }

  raw <- utils::read.csv(
    path,
    stringsAsFactors = FALSE,
    colClasses = "character",
    encoding = "UTF-8"
  )

  required_cols <- c(
    "valid_from", "platform", "model", "os_version",
    "certainty", "origin", "note"
  )
  missing_cols <- setdiff(required_cols, names(raw))
  if (length(missing_cols) > 0) {
    warning(
      "Device log missing expected column(s): ",
      paste(missing_cols, collapse = ", "), " (", path, ")"
    )
    return(.empty_device_log())
  }

  if (nrow(raw) == 0) {
    return(.empty_device_log())
  }

  raw |>
    tibble::as_tibble() |>
    dplyr::transmute(
      valid_from = as.Date(.data$valid_from),
      platform   = .data$platform,
      model      = dplyr::coalesce(.data$model, ""),
      os_version = dplyr::coalesce(.data$os_version, ""),
      certainty  = .data$certainty,
      origin     = .data$origin,
      note       = dplyr::coalesce(.data$note, "")
    ) |>
    .collapse_same_day_rows() |>
    dplyr::arrange(dplyr::desc(.data$valid_from))
}

#' Device changes within a period
#'
#' Filters a device log (as returned by \code{read_device_log()}) to a
#' platform and/or date range. \code{after}/\code{before} bound
#' \code{valid_from} inclusively on both ends; \code{NULL} means
#' unbounded on that side.
#'
#' Also attaches an \code{is_model_change} column: \code{TRUE} when a
#' row is an actual device swap, \code{FALSE} when it's a firmware/OS
#' bump on the same device as the next older row (see
#' \code{.is_device_model_change()}). Classification is computed
#' against each platform's FULL recorded history in \code{log} —
#' before \code{after}/\code{before} narrow the result — specifically
#' so the oldest row inside a requested window is compared against the
#' real previous device, not misclassified as a swap just because nothing
#' older happens to be in the returned window (nagelfar: the row before
#' the window still has to be visible to this comparison).
#'
#' @param log Tibble from \code{read_device_log()} (or another call to
#'   \code{device_changes()}) — must carry the platform's full history
#'   for \code{is_model_change} to be correct; passing an
#'   already-windowed subset here would reintroduce the boundary bug
#'   this function exists to avoid.
#' @param platform Optional platform filter (\code{"apple_watch"} or
#'   \code{"garmin"}). \code{NULL} = no filter (classification is still
#'   done per platform, never across platforms).
#' @param after Optional lower date bound (character or Date).
#' @param before Optional upper date bound (character or Date).
#' @return Tibble, \code{log}'s columns plus \code{is_model_change},
#'   newest first.
#' @export
device_changes <- function(log, platform = NULL, after = NULL, before = NULL) {
  empty <- dplyr::mutate(.empty_device_log(), is_model_change = logical())
  if (is.null(log) || nrow(log) == 0) {
    return(empty)
  }

  out <- log

  if (!is.null(platform)) {
    out <- out |> dplyr::filter(.data$platform == !!platform)
  }
  if (nrow(out) == 0) {
    return(empty)
  }

  # Classify against each platform's full history (everything in `out`
  # so far — platform-filtered but NOT yet date-filtered) before the
  # date window below narrows what's returned.
  out <- out |> dplyr::arrange(dplyr::desc(.data$valid_from))
  out <- dplyr::bind_rows(lapply(split(out, out$platform), function(rows) {
    rows$is_model_change <- .is_device_model_change(rows)
    rows
  }))

  after_date <- .as_date_or_null(after)
  before_date <- .as_date_or_null(before)

  if (!is.null(after_date)) {
    out <- out |> dplyr::filter(.data$valid_from >= after_date)
  }
  if (!is.null(before_date)) {
    out <- out |> dplyr::filter(.data$valid_from <= before_date)
  }

  out |> dplyr::arrange(dplyr::desc(.data$valid_from))
}

# --- Plot annotation helpers --------------------------------------------

# Internal helper: short Swedish label for a device-change row, e.g.
# "Ultra · watchOS 26.6". Falls back to note, then a generic label,
# so a row with only certainty/origin filled in still renders something.
.device_change_label <- function(changes) {
  label <- dplyr::case_when(
    nzchar(changes$model) & nzchar(changes$os_version) ~
      paste(changes$model, changes$os_version, sep = " · "),
    nzchar(changes$model) ~ changes$model,
    nzchar(changes$os_version) ~ changes$os_version,
    nzchar(changes$note) ~ changes$note,
    TRUE ~ "Enhetsbyte"
  )
  label
}

# Internal helper: bounds for the device-change window, matching the
# effective date range of a plot. `from`/`to` win when given (a caller
# explicitly filtered the plot to a range); otherwise fall back to the
# min/max of the plotted data's own dates, so an unbounded plot doesn't
# pull in changes from outside what's actually drawn.
.plot_date_bounds <- function(from, to, dates) {
  list(
    after = if (!is.null(from)) .as_date_or_null(from) else suppressWarnings(min(dates, na.rm = TRUE)),
    before = if (!is.null(to)) .as_date_or_null(to) else suppressWarnings(max(dates, na.rm = TRUE))
  )
}

# Internal helper: flag which rows of a (desc-sorted) device-change
# tibble represent an actual model swap, as opposed to a firmware/OS
# bump on the same device. A row counts as a model change when its
# `model` is non-empty and differs from the next OLDER row's model
# (or there is no older row in view — the earliest known device in
# the window is always worth labelling). Garmin firmware history in
# particular can carry 20+ rows for the same handful of watches, so
# this is what lets .device_change_layers() thin the label set down
# to "device swaps" while still drawing every change as a line.
.is_device_model_change <- function(changes) {
  n <- nrow(changes)
  if (n == 0) {
    return(logical(0))
  }
  # changes is newest-first; row i's chronologically-older neighbour is
  # row i+1. The oldest row (last) has no older neighbour → NA -> TRUE.
  older_model <- c(changes$model[-1], NA_character_)
  nzchar(changes$model) & (is.na(older_model) | changes$model != older_model)
}

# Internal helper: build the geom_vline + geom_text layer pair marking
# device changes on a plot. Returns list() (a no-op when added to a
# ggplot) when there's nothing to show, so callers can unconditionally
# do `p <- p + .device_change_layers(...)`.
#
# @param changes Tibble from device_changes(), already filtered to the
#   plot's platform and date range. `valid_from` (Date) is used as-is —
#   every caller so far (Apple Watch health plots on Date x-axes,
#   fetch.plot.ef / fetch.plot.decoupling on scale_x_datetime() but
#   backed by a Date `sessionStart` column) plots against a Date-typed
#   x aesthetic.
# @param many_threshold When more than this many changes fall in the
#   window (Garmin firmware history can run to 20+ over the full
#   2004-2026 history), only model swaps get a text label; every change
#   still gets a line, just fainter and unlabelled when it's "the same
#   watch, new firmware". Swap classification is read from `changes`'s
#   own `is_model_change` column when present — device_changes()
#   computes it against each platform's FULL history, which is required
#   for a correct answer at the window's oldest row (see that
#   function's docs); a hand-built `changes` without the column falls
#   back to classifying within just what's here, which is only correct
#   when `changes` already represents the complete history in view.
.device_change_layers <- function(changes, many_threshold = 6) {
  if (is.null(changes) || nrow(changes) == 0) {
    return(list())
  }

  changes$.x <- changes$valid_from
  changes$.label <- .device_change_label(changes)

  many <- nrow(changes) > many_threshold
  is_model_change <- if (!many) {
    rep(TRUE, nrow(changes))
  } else if ("is_model_change" %in% names(changes)) {
    changes$is_model_change
  } else {
    .is_device_model_change(changes)
  }

  labelled <- changes[is_model_change, , drop = FALSE]
  unlabelled <- changes[!is_model_change, , drop = FALSE]

  layers <- list(
    ggplot2::geom_vline(
      data = labelled, ggplot2::aes(xintercept = .x),
      colour = traning_palette$secondary, linetype = "dashed",
      linewidth = 0.5, alpha = 0.6
    ),
    ggplot2::geom_text(
      data = labelled, ggplot2::aes(x = .x, y = Inf, label = .label),
      # The host plot's aesthetics name columns the device log does not have.
      inherit.aes = FALSE,
      angle = 90, hjust = 1.1, vjust = -0.3, size = 2.6,
      colour = traning_palette$secondary,
      # The plot's own aesthetics name columns `changes` does not have.
      inherit.aes = FALSE
    )
  )

  if (nrow(unlabelled) > 0) {
    layers <- c(layers, list(
      ggplot2::geom_vline(
        data = unlabelled, ggplot2::aes(xintercept = .x),
        colour = traning_palette$secondary, linetype = "dotted",
        linewidth = 0.4, alpha = 0.4
      )
    ))
  }

  layers
}
