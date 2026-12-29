# Health Auto Export (HAE) JSON parser
#
# Reads JSON exports from the Health Auto Export iOS app and returns
# tidy tibbles suitable for analysis alongside Garmin session data.

# --- Path helpers -------------------------------------------------------------

#' Resolve the health_export directory path
#' @return Character path to the health_export directory
#' @keywords internal
.hae_dir <- function() {
  data_root <- Sys.getenv("TRANING_DATA", unset = NA_character_)
  if (is.na(data_root)) {
    stop("TRANING_DATA env var not set")
  }
  file.path(data_root, "kristian", "health_export")
}

#' Resolve the health data cache path
#' @return Character path to health_daily.RData
#' @keywords internal
.hae_cache_path <- function() {
  data_root <- Sys.getenv("TRANING_DATA", unset = NA_character_)
  if (is.na(data_root)) {
    stop("TRANING_DATA env var not set")
  }
  file.path(data_root, "cache", "health_daily.RData")
}

#' Resolve the health import manifest path
#' @return Character path to health_import_manifest.json
#' @keywords internal
.hae_manifest_path <- function() {
  data_root <- Sys.getenv("TRANING_DATA", unset = NA_character_)
  if (is.na(data_root)) {
    stop("TRANING_DATA env var not set")
  }
  file.path(data_root, "cache", "health_import_manifest.json")
}

#' Load the import manifest
#' @param manifest_path Path to manifest JSON. NULL = default.
#' @return Named list: filename -> list(mtime, size)
#' @keywords internal
.load_manifest <- function(manifest_path = NULL) {
  if (is.null(manifest_path)) manifest_path <- .hae_manifest_path()
  if (!file.exists(manifest_path)) {
    return(list())
  }
  loaded <- tryCatch(
    jsonlite::fromJSON(manifest_path, simplifyVector = FALSE),
    error = function(e) {
      warning("manifest JSON unreadable (", conditionMessage(e),
        "), starting with an empty manifest",
        call. = FALSE
      )
      NULL
    }
  )
  # Tolerate the case where the file parses as valid JSON but isn't the
  # shape we expect (a named list of entries). Anything else — a scalar,
  # an unnamed array, a string — degrades to an empty manifest so the
  # caller can still merge/replace without crashing downstream.
  if (!is.list(loaded) || is.null(names(loaded)) || any(names(loaded) == "")) {
    if (!is.null(loaded)) {
      warning("manifest has wrong shape (expected a named list of entries), ",
        "starting with an empty manifest",
        call. = FALSE
      )
    }
    return(list())
  }
  loaded
}

#' Compute what to write to the manifest after a run
#'
#' Centralised so every exit path (success, "no new data", filter-emptied)
#' goes through the same rule:
#'   * Full run (path = NULL): replace the manifest with the md5 of every
#'     file currently in the data directory — including files we didn't
#'     parse because .import_metrics filtered them out, so they don't
#'     re-trigger evaluation next run.
#'   * Single-file run (path != NULL): merge entries for every candidate
#'     into the existing on-disk manifest. We use `files` rather than
#'     `files_to_parse` so candidates dropped by .import_metrics still get
#'     their md5 recorded (otherwise a vector-path import containing only
#'     ignored canonical metrics never updates the manifest at all).
#'
#' @param files All candidate files seen this run (pre-filter).
#' @param path Original path argument (NULL = full run).
#' @param existing Manifest loaded at the top of the run. Expected to be a
#'   named list; non-list values are treated as empty so the merge can't
#'   crash on a malformed on-disk manifest.
#' @return Named list ready to pass to .save_manifest().
#' @keywords internal
.compute_manifest_to_save <- function(files, path, existing) {
  new_entries <- .build_manifest_entries(files)
  if (is.null(path)) {
    return(new_entries)
  }
  base <- if (is.list(existing)) existing else list()
  for (k in names(new_entries)) base[[k]] <- new_entries[[k]]
  base
}

#' Save the import manifest
#'
#' Atomic write: serialise to a temp file in the same directory, then rename.
#' On POSIX `file.rename()` overwrites an existing destination as a single
#' inode swap, so readers never observe a half-written manifest and a crash
#' mid-write leaves the previous version intact.
#'
#' POSIX-only invariant. On Windows `file.rename()` fails when the
#' destination exists, so this would abort on every save after the first.
#' The whole pipeline (kailash systemd services, AUR-managed R packages,
#' file paths) is Linux/macOS-only — Windows support is explicitly out of
#' scope. If that ever changes, this function needs an atomic replace that
#' works on NTFS (e.g. fs::file_move(), or a copy + unlink fallback that
#' accepts the loss of crash-atomicity on Windows).
#'
#' @param manifest Named list: filename -> list(md5)
#' @param manifest_path Path to manifest JSON. NULL = default.
#' @keywords internal
.save_manifest <- function(manifest, manifest_path = NULL) {
  if (is.null(manifest_path)) manifest_path <- .hae_manifest_path()
  cache_dir <- dirname(manifest_path)
  if (!dir.exists(cache_dir)) dir.create(cache_dir, recursive = TRUE)
  tmp <- paste0(manifest_path, ".tmp.", Sys.getpid())
  on.exit(if (file.exists(tmp)) unlink(tmp), add = TRUE)
  jsonlite::write_json(manifest, tmp, auto_unbox = TRUE, pretty = TRUE)
  if (!file.rename(tmp, manifest_path)) {
    stop(".save_manifest: rename failed for ", manifest_path)
  }
}

#' Generate a manifest key for a file path.
#'
#' For canonical files (path contains /canonical/), uses "metric/date.json".
#' For legacy files, uses basename.
#' @param path Character file path.
#' @return Character key.
#' @keywords internal
.manifest_key <- function(path) {
  if (grepl("/canonical/", path, fixed = TRUE)) {
    # canonical: metric_name/YYYY-MM-DD.json
    paste0(basename(dirname(path)), "/", basename(path))
  } else {
    basename(path)
  }
}

.filter_changed_files <- function(files, manifest) {
  changed <- vapply(files, function(f) {
    key <- .manifest_key(f)
    prev <- manifest[[key]]
    # Treat missing or malformed entries (no $md5, wrong type, NA) as "new"
    # so we re-parse instead of letting an NA propagate through `!=` and
    # turning a path into NA in the result. A corrupt manifest should
    # degrade to full re-import, not raise and not poison the file list.
    if (is.null(prev) || !is.list(prev) || is.null(prev$md5) ||
      !is.character(prev$md5) || length(prev$md5) != 1 ||
      is.na(prev$md5)) {
      return(TRUE)
    }
    unname(tools::md5sum(f)) != prev$md5
  }, logical(1))
  files[changed]
}

#' Build manifest entries for a set of files
#' @param files Character vector of file paths
#' @return Named list: key -> list(md5)
#' @keywords internal
.build_manifest_entries <- function(files) {
  entries <- list()
  for (f in files) {
    entries[[.manifest_key(f)]] <- list(
      md5 = unname(tools::md5sum(f))
    )
  }
  entries
}

# --- JSON parsing -------------------------------------------------------------

#' Parse a single HAE metric entry into a long-format tibble
#'
#' Handles three formats:
#' \itemize{
#'   \item Standard: \code{qty} field (most metrics)
#'   \item Heart rate: \code{Min}, \code{Avg}, \code{Max} fields
#'   \item Sleep: nested fields (totalSleep, core, deep, rem, awake, etc.)
#' }
#'
#' Empty long-format health tibble with the documented columns
#'
#' The parse and read paths all promise \code{date}, \code{metric},
#' \code{value}, \code{source}, and several of them used to return a
#' bare \code{tibble()} with no columns at all on the empty and
#' unparseable branches. Callers that bind or select by name then behave
#' differently depending on whether a file happened to parse, which is
#' the kind of difference that only shows up on the day something is
#' already wrong.
#'
#' @return A zero-row tibble with the four columns and their types.
#' @keywords internal
.empty_health_long <- function() {
  tibble::tibble(
    date   = as.Date(character()),
    metric = character(),
    value  = numeric(),
    source = character()
  )
}

#' @param metric_obj A list from the parsed JSON (one element of
#'   \code{data$metrics}).
#' @return A tibble with columns: \code{date}, \code{metric}, \code{value},
#'   \code{source}. Zero rows, but always those columns, when there is
#'   nothing to parse.
#' @keywords internal
.parse_metric <- function(metric_obj) {
  name <- metric_obj$name
  samples <- metric_obj$data
  if (length(samples) == 0) {
    return(.empty_health_long())
  }

  if (name == "sleep_analysis") {
    return(.parse_sleep(samples))
  }

  if (name == "heart_rate") {
    return(.parse_heart_rate(samples))
  }

  if (name %in% .sum_metrics) {
    samples <- .largest_source_per_minute(samples)
  }

  # Standard qty format
  rows <- tibble::tibble(
    date   = .sample_dates(samples),
    metric = name,
    value  = .sample_numbers(samples, "qty"),
    source = .sample_sources(samples)
  )
  rows[!is.na(rows$date) & !is.na(rows$value), ]
}

# The same minutes can be delivered under two source names ("Apple Watch"
# and "Apple Watch|Connect"), and adding both counts them twice. In a minute
# with several sources only the one with the largest sum is kept. Minutes
# with one source are untouched, so a watch and a phone that cover
# different parts of the day both count.
.largest_source_per_minute <- function(samples) {
  source <- .sample_sources(samples)
  source[is.na(source)] <- ""
  if (length(unique(source)) < 2) {
    return(samples)
  }
  minute <- vapply(samples, function(s) {
    substr(.coalesce_scalar(s$date, ""), 1, 16)
  }, character(1))
  value <- .sample_numbers(samples, "qty")
  sums <- stats::aggregate(
    value,
    by = list(source = source, minute = minute), FUN = sum, na.rm = TRUE
  )
  sums <- sums[order(sums$minute, -sums$x), ]
  winner <- sums[!duplicated(sums$minute), ]
  samples[source == winner$source[match(minute, winner$minute)]]
}

# One field from every sample as a vector, NA where it is absent. A day at
# full resolution has tens of thousands of samples; building one tibble per
# sample took up to 40 s per file.
.sample_dates <- function(samples) {
  as.Date(vapply(samples, function(s) {
    substr(.coalesce_scalar(s$date, NA_character_), 1, 10)
  }, character(1)), format = "%Y-%m-%d")
}

.sample_numbers <- function(samples, field) {
  vapply(samples, function(s) {
    as.numeric(.coalesce_scalar(s[[field]], NA_real_))
  }, numeric(1))
}

.sample_sources <- function(samples) {
  vapply(samples, function(s) {
    as.character(.coalesce_scalar(s$source, NA_character_))
  }, character(1))
}

#' Parse heart_rate samples (Min/Avg/Max format)
#' @param samples List of heart rate sample objects
#' @return Tibble in long format with heart_rate_min, _avg, _max metrics
#' @keywords internal
.parse_heart_rate <- function(samples) {
  n <- length(samples)
  rows <- tibble::tibble(
    date = rep(.sample_dates(samples), each = 3),
    metric = rep(c("heart_rate_min", "heart_rate_avg", "heart_rate_max"), n),
    value = c(rbind(
      .sample_numbers(samples, "Min"),
      .sample_numbers(samples, "Avg"),
      .sample_numbers(samples, "Max")
    )),
    source = rep(.sample_sources(samples), each = 3)
  )
  rows[!is.na(rows$date) & !is.na(rows$value), ]
}

#' Parse sleep_analysis samples
#'
#' Detects format automatically:
#' \itemize{
#'   \item Aggregated (HAE daily): has \code{totalSleep}, \code{core} etc.
#'   \item Raw segments: has \code{value} with stage names (Kärna, Djup, etc.)
#' }
#'
#' @param samples List of sleep sample objects
#' @return Tibble in long format with sleep_* metrics, one record per night
#'   and source. \code{.one_sleep_night()} chooses between the sources.
#' @keywords internal
.parse_sleep <- function(samples) {
  if (length(samples) == 0) {
    return(.empty_health_long())
  }

  .sleep_nights(.sleep_parts(samples))
}

# What the samples hold before any rule has looked at them: the raw segments,
# and the rows of each aggregate with a `version` that tells them apart.
.sleep_parts <- function(samples) {
  # Aggregated has "totalSleep", raw has "value". One file can hold both:
  # the receiver merges the deliveries of a night whatever their format.
  aggregated <- vapply(samples, function(s) !is.null(s$totalSleep), logical(1))
  raw <- !aggregated &
    vapply(samples, function(s) is.character(s$value), logical(1))
  if (length(samples) > 0 && !any(aggregated | raw)) {
    warning("Ok\u00e4nt s\u00f6mnformat \u2014 varken aggregerat eller r\u00e5tt")
  }
  list(
    segments = if (any(raw)) .sleep_segments(samples[raw]),
    aggregates = dplyr::bind_rows(
      lapply(which(aggregated), function(i) {
        d <- .parse_sleep_aggregated(samples[i])
        d$version <- rep(as.character(i), nrow(d))
        d
      })
    )
  )
}

# One record per night and source. The rules for raw segments see all of them
# at once, so it is the same which files held them.
.sleep_nights <- function(parts, raw = NULL) {
  if (is.null(raw) && NROW(parts$segments) > 0) raw <- .sleep_from_segments(parts$segments)
  aggregated <- if (NROW(parts$aggregates) > 0) {
    split(parts$aggregates[c("date", "metric", "value", "source")], parts$aggregates$version)
  }
  # Each aggregate is a version of its own, so that two of the same night are
  # compared and not run together. An implausible one is dropped before that.
  versions <- c(list(raw), unname(aggregated))
  .longest_sleep_records(lapply(versions, function(d) {
    if (NROW(d) > 0) .clean_sources(d)
  }))
}

#' Parse aggregated sleep samples (HAE daily export format)
#' @param samples List of aggregated sleep objects with totalSleep, core, etc.
#' @return Tibble in long format
#' @keywords internal
.parse_sleep_aggregated <- function(samples) {
  sleep_fields <- c(
    "totalSleep", "core", "deep", "rem", "awake", "inBed",
    "asleep"
  )
  time_fields <- c("sleepStart", "sleepEnd", "inBedStart", "inBedEnd")

  rows <- lapply(samples, function(s) {
    d <- as.Date(substr(s$date, 1, 10))
    src <- .coalesce_scalar(s$source, NA_character_)

    numeric_rows <- lapply(sleep_fields, function(f) {
      val <- s[[f]]
      if (is.null(val)) {
        return(NULL)
      }
      tibble::tibble(
        date = d, metric = paste0("sleep_", f),
        value = as.numeric(val), source = src
      )
    })

    time_rows <- lapply(time_fields, function(f) {
      val <- s[[f]]
      if (is.null(val) || val == "") {
        return(NULL)
      }
      parsed <- lubridate::ymd_hms(val, tz = "Europe/Stockholm", quiet = TRUE)
      if (is.na(parsed)) {
        return(NULL)
      }
      hour_frac <- lubridate::hour(parsed) +
        lubridate::minute(parsed) / 60 +
        lubridate::second(parsed) / 3600
      tibble::tibble(
        date = d, metric = paste0("sleep_", f),
        value = hour_frac, source = src
      )
    })

    dplyr::bind_rows(c(numeric_rows, time_rows))
  })
  dplyr::bind_rows(rows)
}

# The stages of a night. They come from one source, which need not be the one
# that gives its length.
.sleep_stages <- c("sleep_core", "sleep_deep", "sleep_rem")

# Hours of each (record, metric) pair, NA where the record lacks the metric.
.sleep_values <- function(df, record, metric) {
  of <- df$metric == metric
  df$value[of][match(record, df$record[of])]
}

# Whether a record holds nothing but time in bed: no stages, no sleep, and no
# total of its own below that time (as Sleep Cycle's aggregate of an unstaged
# night has).
.bed_only <- function(df, record) {
  value <- function(metric) dplyr::coalesce(.sleep_values(df, record, metric), 0)
  sleep <- Reduce(`+`, lapply(c(.sleep_stages, "sleep_asleep"), value))
  total <- value("sleep_totalSleep")
  bed <- value("sleep_inBed")
  sleep == 0 & bed > 0 & !(total > 0 & total < bed - 0.02)
}

# A source can have reported the same night several times: in two exports, in
# two formats, or first while the night was going on. The longest version of
# it is the most complete one, if it measured sleep at all. `versions` is a list of long tibbles, the
# freshest first.
.longest_sleep_records <- function(versions) {
  df <- dplyr::bind_rows(versions, .id = "version")
  if (nrow(df) == 0) {
    return(.empty_health_long())
  }
  df$source <- gsub("\u00a0", " ", df$source)
  df$record <- paste(df$version, df$date, df$source, sep = "|")
  r <- dplyr::distinct(df, .data$record, .data$date, .data$source)
  total <- .sleep_values(df, r$record, "sleep_totalSleep")
  # Of two equally long, the one that ends first, in whatever order they came:
  # an aggregate can end with the time in bed where the segments have the sleep.
  end <- .sleep_values(df, r$record, "sleep_sleepEnd")
  end <- ifelse(end >= 18, end - 24, end)
  # Rounded, or float noise picks; a full tie keeps the segments, listed first.
  r <- r[order(is.na(total), .bed_only(df, r$record), -round(total, 2), round(end, 2)), ]
  keep <- r$record[!duplicated(r[c("date", "source")])]
  df <- df[df$record %in% keep, c("date", "metric", "value", "source")]
  dplyr::distinct(df, .data$date, .data$metric, .data$source, .keep_all = TRUE)
}

#' One record per night, from everything the sources said about it
#'
#' The night's length and clock times come from the first source in
#' \code{.sleep_source_priority}. Averaging the sources gave neither the hours
#' nor the times of any night (23:18 and 09:10 became 16:14). Passed over are
#' a source that only saw time in bed, one that caught less than half of the
#' longest sleep (a nap), and one whose sleep ended more than an hour before
#' another's: an unfinished delivery, or a watch that stopped at the first
#' awakening.
#'
#' The stages come from the first source in \code{.sleep_stage_priority} that
#' has them for at least half of the night, unscaled. AutoSleep has none. So
#' the stages need not add up to the night; their shares are taken of their
#' own sum. A night without stages gets no stage rows.
#'
#' @param df Long tibble with sleep rows of any number of sources.
#' @return The rows of the chosen records, one per date and metric.
#' @keywords internal
.one_sleep_night <- function(df) {
  if (nrow(df) == 0) {
    return(df)
  }
  df$record <- paste(df$date, df$source, sep = "|")
  r <- dplyr::distinct(df, .data$record, .data$date, .data$source)
  value <- function(metric) .sleep_values(df, r$record, metric)
  or_zero <- function(x) ifelse(is.na(x), 0, x)
  staged <- Reduce(`+`, lapply(.sleep_stages, function(m) or_zero(value(m))))
  total <- value("sleep_totalSleep")
  bed_only <- .bed_only(df, r$record)
  # Hours from 18 belong to the evening before.
  end <- value("sleep_sleepEnd")
  end <- ifelse(end >= 18, end - 24, end)

  night <- as.character(r$date)
  highest <- function(x) {
    x[is.na(x)] <- -Inf
    stats::ave(x, night, FUN = max)
  }
  no_total <- is.na(total)
  hours <- ifelse(no_total | bed_only, NA, total)
  fragment <- or_zero(hours) < highest(hours) / 2
  unfinished <- !fragment & !is.na(end) &
    end < highest(ifelse(fragment, NA, end)) - 1
  except <- .sleep_exceptions()
  excepted <- paste(night, trimws(r$source)) %in% paste(except$night, except$source)
  best <- order(
    !excepted, no_total, bed_only, fragment, unfinished,
    match(r$source, .sleep_source_priority), -or_zero(total)
  )
  best <- best[!duplicated(night[best])]
  chosen <- r$record[best]

  has_stages <- staged > 0 &
    staged >= or_zero(total[best][match(night, night[best])]) / 2
  stage_best <- order(!has_stages, match(r$source, .sleep_stage_priority), -staged)
  stage_best <- stage_best[!duplicated(night[stage_best])]
  stage_best <- r$record[stage_best[has_stages[stage_best]]]

  is_stage <- df$metric %in% c(.sleep_stages, "sleep_awake")
  df[
    (is_stage & df$record %in% stage_best) | (!is_stage & df$record %in% chosen),
    setdiff(names(df), "record")
  ]
}

# Single nights where the rules above pick the wrong source, decided by hand:
# $TRANING_DATA/kristian/sleep_exceptions.csv with the columns night, source
# and reason. No file, no exceptions.
.sleep_exceptions <- function() {
  none <- data.frame(night = character(0), source = character(0))
  root <- Sys.getenv("TRANING_DATA")
  path <- file.path(root, "kristian", "sleep_exceptions.csv")
  if (!nzchar(root) || !file.exists(path)) {
    return(none)
  }
  x <- tryCatch(
    utils::read.csv(path, colClasses = "character", strip.white = TRUE),
    error = function(e) NULL
  )
  if (!all(c("night", "source") %in% names(x))) {
    warning("Ignorerar ", path, ": kolumnerna night och source saknas", call. = FALSE)
    return(none)
  }
  data.frame(night = x$night, source = trimws(gsub("\u00a0", " ", x$source)))
}

# One record per night, chosen among what was read (a list of long tibbles)
# and the cache.
.merge_sleep <- function(files, cache) {
  is_sleep <- function(d) d[grepl("^sleep_", d$metric), ]
  files <- lapply(files, is_sleep)
  .one_sleep_night(.longest_sleep_records(c(files, list(is_sleep(cache)))))
}

# What each file in metrics/ holds of sleep, before any rule, kept beside the
# health cache. The nights are made of all of it, also when an import reads
# only the files that changed.
.sleep_candidates_path <- function(cache_path) {
  file.path(dirname(cache_path), "sleep_candidates.RData")
}

# The raw segments' nights, computing again only those a change can reach.
# The rules look no further than the neighbouring nights (a block outside the
# time in bed, overlapped by their sleep); two days each way covers that.
.raw_sleep_nights <- function(segments, old, changed) {
  near <- function(dates) unique(rep(dates, each = 5) + -2:2)
  if (!is.null(old)) {
    redo <- near(changed)
    segments <- segments[segments[["date"]] %in% near(redo), ]
    old <- old[!old[["date"]] %in% redo, ]
  }
  new <- if (NROW(segments) > 0) .sleep_from_segments(segments)
  if (!is.null(old)) new <- new[new[["date"]] %in% redo, ]
  dplyr::bind_rows(old, new)
}

# `parsed`: what .read_health_rows() gave for the files just read, named by
# path, NULL for one that could not be read (its earlier rows stand). `files`:
# all files there are; rows of other files are dropped. With no earlier
# candidates, or `rebuild`, the rest of `files` is read too. Returns the parts
# of all files, for .sleep_nights().
.update_sleep_candidates <- function(cache_path, parsed, files, rebuild = FALSE,
                                     save = TRUE) {
  path <- .sleep_candidates_path(cache_path)
  old <- NULL
  if (!rebuild && file.exists(path)) {
    old <- tryCatch(
      {
        e <- new.env()
        load(path, envir = e)
        e$sleep_parts
      },
      error = function(e) NULL
    )
  }
  if (is.null(old)) {
    unread <- files[!basename(files) %in% basename(as.character(names(parsed)))]
    parsed <- c(parsed, sapply(unread, .read_sleep_rows, simplify = FALSE))
  }
  parsed <- parsed[!vapply(parsed, is.null, logical(1))]
  # By name for the files in metrics/, by path for one from elsewhere.
  here <- normalizePath(as.character(names(parsed))) %in% normalizePath(files)
  names(parsed) <- ifelse(here, basename(names(parsed)), names(parsed))
  changed <- as.Date(character())
  sleep_parts <- sapply(c("segments", "aggregates"), function(kind) {
    new <- dplyr::bind_rows(
      lapply(parsed, function(p) attr(p, "sleep")[[kind]]),
      .id = "file"
    )
    kept <- old[[kind]]
    from <- kept[["file"]]
    stays <- !from %in% names(parsed) & from %in% basename(files)
    changed <<- c(changed, new[["date"]], kept[["date"]][!stays])
    dplyr::bind_rows(kept[stays, ], new)
  }, simplify = FALSE)
  sleep_parts$raw <- .raw_sleep_nights(
    sleep_parts$segments, old$raw, unique(changed)
  )
  if (save) {
    dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
    save_atomic(sleep_parts, file = path)
  }
  aggregates <- sleep_parts$aggregates
  if (NROW(aggregates) > 0) {
    # The order of the files' names decides between two that are alike.
    aggregates$version <- paste(aggregates$file, aggregates$version)
    sleep_parts$aggregates <- aggregates[order(aggregates$version), ]
  }
  sleep_parts
}

# NULL, with a warning, for a file that cannot be read: one bad file costs its
# own rows, not the import.
.read_sleep_rows <- function(f, verbose = FALSE) {
  tryCatch(.read_health_rows(f, verbose = verbose), error = function(e) {
    warning("Kunde inte l\u00e4sa h\u00e4lsofil, hoppar \u00f6ver: ", f,
      " (", conditionMessage(e), ")",
      call. = FALSE
    )
    NULL
  })
}

# The nights the files hold, and the dates they hold them for. Only what was
# read, with no dates, for one file without sleep in it, or without the data
# directory.
.sleep_candidates <- function(parsed, cache_path, path, force, save) {
  has_sleep <- any(grepl("^sleep_", unlist(lapply(parsed, `[[`, "metric"))))
  if (!nzchar(Sys.getenv("TRANING_DATA")) || (!is.null(path) && !has_sleep)) {
    return(list(nights = parsed, dates = NULL))
  }
  files <- list.files(file.path(.hae_dir(), "metrics"), "\\.json$",
    full.names = TRUE
  )
  parts <- .update_sleep_candidates(cache_path, parsed, files,
    rebuild = force && is.null(path), save = save
  )
  list(
    nights = list(.sleep_nights(parts, parts$raw)),
    dates = c(parts$segments[["date"]], parts$aggregates[["date"]])
  )
}

# Map Swedish sleep stage names to metric suffixes
.sleep_stage_map <- c(
  "I s\u00e4ngen" = "inBed",
  "K\u00e4rna"    = "core",
  "Djup"          = "deep",
  "REM"           = "rem",
  "Vaken"         = "awake",
  "Sova"          = "asleep"
)

# Sources ranked by data quality (best first).
# General: Apple Watch for HR, HRV, etc.
.source_priority <- c(
  "Apple Watch f\u00f6r Kristian", "kankad", "kankad ",
  "Oura", "AutoSleep",
  "Sleep Cycle",
  "Health Sync", "Health Import", "Klocka", "anandavani", "Connect"
)

# Sleep: AutoSleep, then the watch, then Sleep Cycle (decided
# 2026-12-28, docs/dev/sleep-sources.md). An earlier version put the watch
# first because AutoSleep's wake-up time was "off by 205 minutes in median".
# That was measured against the watch, on 28 nights where the phone's
# aggregated export held both, and there AutoSleep's record is mostly a nap or
# a night delivered before it was over. On 215 nights of raw data the median
# difference is 12 minutes, and in the minutes that only AutoSleep calls sleep
# the pulse and the steps are those of sleep.
.sleep_source_priority <- union("AutoSleep", .source_priority)

# The stages: the watch, as always, so that the series stays one measure.
.sleep_stage_priority <- .source_priority

# From the first time in bed to the last. When that is more than 12 hours it
# is the longest single one: Health Sync (2015-2016) exported many nights
# twice, eight hours apart.
.time_in_bed <- function(from, to) {
  ok <- !is.na(from) & !is.na(to)
  if (!any(ok)) {
    return(c(Inf, -Inf))
  }
  from <- from[ok]
  to <- to[ok]
  if (max(to) - min(from) <= 12 * 3600) {
    return(c(min(from), max(to)))
  }
  longest <- which.max(to - from)
  c(from[longest], to[longest])
}

# Seconds covered by any of the intervals.
.covered <- function(from, to) {
  o <- order(from)
  end <- cummax(to[o])
  sum(pmax(0, to[o] - pmax(from[o], c(-Inf, utils::head(end, -1)))))
}

# Sleep Cycle can stamp sleep hours from the time in bed it belongs to, so
# that sleep outside it is one of two things. A ghost, a moved copy of a
# night, overlaps other sleep of its source. A block that overlaps none is the
# only record of its hours: on a trip in March 2018 nights of 8 and 7 hours.
# Such a block, when longer than the sleep in bed, is the night (see
# docs/dev/sleep-sources.md). Returns which rows form such blocks.
.lone_blocks <- function(df) {
  sleep <- df$metric_suffix %in% c("core", "deep", "rem", "asleep") &
    !is.na(df$from) & !is.na(df$to)
  lone <- logical(nrow(df))
  for (rows in split(seq_len(nrow(df)), paste(df$date, df$source))) {
    in_bed <- rows[df$metric_suffix[rows] == "inBed"]
    bed <- .time_in_bed(df$from[in_bed], df$to[in_bed])
    mine <- rows[sleep[rows]]
    outside <- mine[is.finite(bed[1]) & (df$to[mine] <= bed[1] | df$from[mine] >= bed[2])]
    inside <- setdiff(mine, outside)
    if (length(outside) == 0 || length(inside) == 0) {
      next
    }
    outside <- outside[order(df$from[outside])]
    reached <- utils::head(cummax(df$to[outside]), -1)
    blocks <- split(outside, cumsum(c(TRUE, df$from[outside][-1] - reached > 1800)))
    longest <- .covered(df$from[inside], df$to[inside])
    others <- which(sleep & df$source == df$source[rows[1]])
    for (b in blocks) {
      hours <- .covered(df$from[b], df$to[b])
      rest <- setdiff(others, b)
      overlapped <- any(df$from[rest] < max(df$to[b]) & df$to[rest] > min(df$from[b]))
      if (hours > longest && !overlapped) {
        lone[mine] <- mine %in% b
        longest <- hours
      }
    }
  }
  lone
}

# The segments of the night itself. Naps (begun between noon and 18) are left
# out where the source also has the night, and so is sleep outside the
# source's own time in bed: until 2024 Sleep Cycle also exported ghosts of a
# night, moved some hours (15.9 hours asleep on 2014-03-23, 7.7 in bed). The
# exception is .lone_blocks().
.segments_in_bed <- function(df) {
  lone <- .lone_blocks(df)
  key <- paste(df$date, df$source)
  moved <- key %in% key[lone]
  night <- df[moved & (lone | df$metric_suffix == "inBed"), ]
  df <- df[!moved, ]
  nap <- substr(df$start_ts, 12, 13) %in% 12:17
  rest <- df |>
    dplyr::mutate(nap = nap) |>
    dplyr::mutate(
      nap = .data$nap & !all(.data$nap), .by = c("date", "source")
    ) |>
    dplyr::filter(!.data$nap) |>
    dplyr::mutate(
      in_bed = .data$metric_suffix == "inBed",
      bed_from = .time_in_bed(.data$from[.data$in_bed], .data$to[.data$in_bed])[1],
      bed_to = .time_in_bed(.data$from[.data$in_bed], .data$to[.data$in_bed])[2],
      outside = !.data$in_bed & is.finite(.data$bed_from) &
        (.data$to <= .data$bed_from | .data$from >= .data$bed_to) %in% TRUE,
      # Time in bed that has nothing to do with the sleep is no limit.
      limited = is.finite(.data$bed_from) & !all(.data$outside | .data$in_bed),
      .by = c("date", "source")
    ) |>
    dplyr::filter(!(.data$limited & .data$outside)) |>
    dplyr::mutate(
      from = ifelse(.data$limited, pmax(.data$from, .data$bed_from), .data$from),
      to = ifelse(.data$limited, pmin(.data$to, .data$bed_to), .data$to)
    )
  dplyr::bind_rows(rest, night)
}

# The segments of a raw export, one row each, with the night they belong to
# and their clock times in seconds.
.sleep_segments <- function(samples) {
  # Vectorised extraction for performance (96K+ rows)
  n <- length(samples)
  end_dates <- character(n)
  start_dates <- character(n)
  stages <- character(n)
  hours <- numeric(n)
  sources <- character(n)

  for (i in seq_len(n)) {
    s <- samples[[i]]
    end_dates[i] <- .coalesce_scalar(s$endDate, s$end, s$date, "")
    start_dates[i] <- .coalesce_scalar(s$startDate, s$start, s$date, "")
    stages[i] <- .coalesce_scalar(s$value, "")
    hours[i] <- as.numeric(.coalesce_scalar(s$qty, 0))
    sources[i] <- .coalesce_scalar(s$source, NA_character_)
  }

  # Assign sleep date: segments starting >= 18:00 belong to the NEXT calendar

  # day's sleep (the wake-up date). Without this, pre-midnight segments get
  # assigned to the evening's date, splitting a single night across two days.
  end_date <- as.Date(substr(end_dates, 1, 10))
  start_date <- as.Date(substr(start_dates, 1, 10))
  start_hour <- as.integer(substr(start_dates, 12, 13))
  sleep_date <- dplyr::if_else(start_hour >= 18L, start_date + 1L, end_date)

  df <- tibble::tibble(
    date = sleep_date,
    stage = stages,
    hours = hours,
    source = sources,
    start_ts = start_dates,
    end_ts = end_dates
  )

  # Map stages to metric names; drop unknown stages
  df$metric_suffix <- .sleep_stage_map[df$stage]
  df <- df[!is.na(df$metric_suffix), ]

  # Deduplicate identical segments (Sleep Cycle often reports duplicates)
  df <- dplyr::distinct(df, date, stage, hours, source, start_ts, end_ts,
    .keep_all = TRUE
  )

  df$source <- gsub("\u00a0", " ", df$source)

  df$from <- as.numeric(lubridate::ymd_hms(df$start_ts, quiet = TRUE))
  df$to <- as.numeric(lubridate::ymd_hms(df$end_ts, quiet = TRUE))
  df[c("date", "source", "metric_suffix", "hours", "start_ts", "end_ts", "from", "to")]
}

#' Parse raw sleep segment samples into daily summaries
#'
#' Groups segments by night (using end-date) and source. The hours of a stage
#' are the time its segments cover, so that duplicates and overlaps count once
#' and a night asleep in several blocks counts them all.
#'
#' @param samples List of raw sleep segment objects with \code{value}
#'   (stage name), \code{qty} (hours), \code{startDate}, \code{endDate}.
#' @return Tibble in long format with sleep_* metrics per day.
#' @keywords internal
.parse_sleep_raw <- function(samples) {
  .sleep_from_segments(.sleep_segments(samples))
}

# `df`: rows of .sleep_segments(), of any number of files. Those that count,
# in one order whatever the files' was, and each segment once.
.counted_segments <- function(df) {
  df |>
    dplyr::arrange(.data$date, .data$source, .data$from, .data$to, .data$metric_suffix, .data$start_ts) |>
    dplyr::distinct(
      .data$date, .data$source, .data$metric_suffix, .data$hours, .data$start_ts, .data$end_ts,
      .keep_all = TRUE
    ) |>
    .segments_in_bed()
}

.sleep_from_segments <- function(df) {
  df <- .counted_segments(df)

  # The part of each segment that no earlier one of its stage has covered.
  df <- df |>
    dplyr::arrange(.data$from) |>
    dplyr::mutate(
      covered = dplyr::lag(cummax(dplyr::coalesce(.data$to, -Inf)), default = -Inf),
      .by = c("date", "source", "metric_suffix")
    ) |>
    dplyr::mutate(hours = ifelse(
      is.na(.data$from) | is.na(.data$to), .data$hours,
      pmax(0, .data$to - pmax(.data$from, .data$covered)) / 3600
    ))

  stage_totals <- df |>
    dplyr::summarise(
      hours = sum(.data$hours, na.rm = TRUE),
      .by = c("date", "metric_suffix", "source")
    )

  # Compute totalSleep = core + deep + rem (when staging available)
  # or inBed (when only Sleep Cycle-era data exists)
  daily <- stage_totals |>
    tidyr::pivot_wider(
      names_from = "metric_suffix", values_from = "hours",
      values_fill = 0
    )

  # Ensure columns exist
  for (col in c("core", "deep", "rem", "asleep", "inBed")) {
    if (!col %in% names(daily)) daily[[col]] <- 0
  }

  daily <- daily |>
    dplyr::mutate(
      totalSleep = dplyr::case_when(
        core + deep + rem > 0 ~ core + deep + rem,
        asleep > 0 ~ asleep,
        inBed > 0 ~ inBed,
        TRUE ~ 0
      )
    )

  # Sleep times: earliest start, latest end per night, asleep and in bed
  # apart. Lying awake is neither. A kind with no segments gets no columns:
  # min() of nothing warns.
  times <- function(daily, segments, kind) {
    segments <- segments[!is.na(segments$from) & !is.na(segments$to), ]
    if (nrow(segments) == 0) {
      return(daily)
    }
    ends <- dplyr::summarise(segments,
      Start = min(.data$from, na.rm = TRUE), End = max(.data$to, na.rm = TRUE), .by = c("date", "source")
    )
    names(ends)[3:4] <- paste0(kind, c("Start", "End"))
    dplyr::left_join(daily, ends, by = c("date", "source"))
  }
  daily <- daily |>
    times(df[!df$metric_suffix %in% c("inBed", "awake"), ], "sleep") |>
    times(df[df$metric_suffix == "inBed", ], "inBed")

  # Pivot back to long format matching .parse_sleep_aggregated output
  numeric_cols <- intersect(
    c("totalSleep", "core", "deep", "rem", "awake", "inBed", "asleep"),
    names(daily)
  )
  time_cols <- intersect(
    c("sleepStart", "sleepEnd", "inBedStart", "inBedEnd"),
    names(daily)
  )

  numeric_long <- daily |>
    dplyr::select(date, source, dplyr::all_of(numeric_cols)) |>
    tidyr::pivot_longer(
      cols = dplyr::all_of(numeric_cols),
      names_to = "field", values_to = "value"
    ) |>
    dplyr::mutate(metric = paste0("sleep_", field)) |>
    dplyr::select(date, metric, value, source)

  time_long <- if (length(time_cols) > 0) {
    daily |>
      dplyr::select(date, source, dplyr::all_of(time_cols)) |>
      tidyr::pivot_longer(
        cols = dplyr::all_of(time_cols),
        names_to = "field", values_to = "ts"
      ) |>
      dplyr::mutate(
        parsed = as.POSIXct(ts, tz = "Europe/Stockholm"),
        value = lubridate::hour(parsed) +
          lubridate::minute(parsed) / 60 +
          lubridate::second(parsed) / 3600,
        metric = paste0("sleep_", field)
      ) |>
      dplyr::filter(!is.na(parsed)) |>
      dplyr::select(date, metric, value, source)
  } else {
    .empty_health_long()
  }

  dplyr::bind_rows(numeric_long, time_long)
}

# --- Source cleaning -----------------------------------------------------------

# Metrics where Garmin Connect values are unreliable when mixed with Apple Watch.
# HAE averages across sources, so "AW | Connect" produces bad aggregates.
.connect_contaminated_metrics <- c("resting_heart_rate")

#' Remove rows contaminated by Garmin Connect source mixing
#'
#' For certain metrics (e.g. resting_heart_rate), HAE daily aggregation
#' averages Apple Watch (~50 bpm) with Garmin Connect (~100 bpm), producing
#' misleading values. This function drops Connect-contaminated rows only when
#' pure Apple Watch data exists for the same (date, metric). When Connect is
#' the only source, it is kept as fallback — imperfect data beats no data.
#'
#' @param df Tibble with columns: date, metric, value, source.
#' @return Filtered tibble.
#' @keywords internal
.clean_sources <- function(df) {
  # Normalize non-breaking spaces (U+00A0) to regular spaces in source names.
  # HAE sometimes writes "Apple\u00a0Watch" with NBSP.
  df$source <- gsub("\u00a0", " ", df$source)

  # Drop Connect-contaminated rows only when pure AW data exists for the
  # same (date, metric). Keep Connect as fallback when AW is absent.
  n_dropped <- 0L
  for (m in .connect_contaminated_metrics) {
    is_metric <- df$metric == m
    is_connect <- is_metric & grepl("Connect", df$source, fixed = TRUE)
    is_pure <- is_metric & !grepl("Connect", df$source, fixed = TRUE)
    dates_with_pure <- unique(df$date[is_pure])
    drop <- is_connect & df$date %in% dates_with_pure
    n_dropped <- n_dropped + sum(drop)
    df <- df[!drop, ]
  }
  if (n_dropped > 0) {
    message(
      "  Filtrerade bort ", n_dropped,
      " Connect-kontaminerade värden (ren AW-data fanns)"
    )
  }

  # Drop implausible sleep values:
  # - totalSleep > 16 h (SC duplicate sessions, 2013-2015)
  # - totalSleep < 2 h when inBed > 4 h (SC lost contact during night)
  is_total <- df$metric == "sleep_totalSleep"
  if (any(is_total)) {
    # Check for matching inBed values on same date/source
    inbed_lookup <- df[
      df$metric == "sleep_inBed",
      c("date", "source", "value")
    ]
    names(inbed_lookup)[3] <- "inbed_val"
    total_df <- df[is_total, c("date", "source", "value")]
    merged <- merge(total_df, inbed_lookup,
      by = c("date", "source"),
      all.x = TRUE
    )
    too_long <- is_total & df$value > 16
    too_short <- is_total &
      df$value < 2 &
      paste(df$date, df$source) %in%
        paste(merged$date, merged$source)[!is.na(merged$inbed_val) & merged$inbed_val > 4]

    n_sleep_dropped <- sum(too_long | too_short)
    if (n_sleep_dropped > 0) {
      # Drop all sleep_* metrics for these (date, source) pairs
      bad_keys <- paste(
        df$date[too_long | too_short],
        df$source[too_long | too_short]
      )
      is_bad_sleep <- grepl("^sleep_", df$metric) &
        paste(df$date, df$source) %in% bad_keys
      message(
        "  Filtrerade bort ", sum(is_bad_sleep),
        " rader fr\u00e5n ", n_sleep_dropped,
        " orimliga s\u00f6mnn\u00e4tter (>16h eller <2h med >4h i s\u00e4ngen)"
      )
      df <- df[!is_bad_sleep, ]
    }
  }

  df
}

# --- Daily aggregation --------------------------------------------------------

#' Locate the shared metric taxonomy JSON
#'
#' Resolution order: \code{system.file()} (installed package, or the
#' source-package layout under \code{devtools::load_all()}, where
#' \code{system.file()} already resolves into \code{<repo>/inst}), then a
#' repo-relative fallback from the working directory for contexts where
#' \code{system.file()} returns \code{""} (e.g. a stripped-down test
#' runner).
#' @return Character path to metric_taxonomy.json, or NA_character_ if
#'   not found.
#' @keywords internal
.metric_taxonomy_path <- function() {
  pkg_path <- system.file("metric_taxonomy.json", package = "traning")
  if (nzchar(pkg_path)) {
    return(pkg_path)
  }

  cwd <- getwd()
  candidates <- c(
    file.path(cwd, "inst", "metric_taxonomy.json"),
    file.path(cwd, "..", "inst", "metric_taxonomy.json"),
    file.path(cwd, "..", "..", "inst", "metric_taxonomy.json")
  )
  for (cand in candidates) {
    if (file.exists(cand)) {
      return(normalizePath(cand, mustWork = FALSE))
    }
  }
  NA_character_
}

#' Load the shared metric taxonomy (sum_metrics, etc.)
#'
#' Single source of truth shared with the Python side
#' (\code{python/traning_cli/server/storage.py::_SUM_METRICS}), stored at
#' \code{inst/metric_taxonomy.json}. Loaded once per session and cached
#' in the package's namespace environment (see \code{.onLoad}).
#' @return Named list, e.g. \code{list(sum_metrics = c(...))}.
#' @keywords internal
.load_metric_taxonomy <- function() {
  path <- .metric_taxonomy_path()
  if (is.na(path)) {
    stop(
      "metric_taxonomy.json not found (system.file() and repo-relative ",
      "fallbacks all failed)"
    )
  }
  jsonlite::fromJSON(path, simplifyVector = TRUE)
}

# Metrics that should be summed (accumulated over a day), not averaged.
# Loaded from inst/metric_taxonomy.json (shared with the Python side) at
# package load time; see .onLoad in R/import.R.
.sum_metrics <- character(0)

# Metrics where daily minimum is the correct aggregate.
# Resting HR: the lowest reading represents true resting state;
# later readings are inflated by activity, caffeine, stress etc.
.min_metrics <- c("resting_heart_rate")

#' Aggregate non-aggregated health data to daily values
#'
#' When HAE exports raw (non-aggregated) data, there may be multiple
#' samples per day per metric. This function reduces them to one value
#' per day: sum for accumulative metrics, min for resting heart rate
#' (true resting state), mean for everything else.
#' Heart rate min/max use min/max respectively.
#'
#' @param df Tibble with columns: date, metric, value, source.
#' @return Tibble with one row per (date, metric).
#' @keywords internal
.aggregate_daily <- function(df) {
  df |>
    dplyr::group_by(date, metric) |>
    dplyr::summarise(
      value = dplyr::case_when(
        dplyr::first(metric) %in% .sum_metrics ~ sum(value, na.rm = TRUE),
        dplyr::first(metric) %in% .min_metrics ~ min(value, na.rm = TRUE),
        dplyr::first(metric) == "heart_rate_min" ~ min(value, na.rm = TRUE),
        dplyr::first(metric) == "heart_rate_max" ~ max(value, na.rm = TRUE),
        .default = mean(value, na.rm = TRUE)
      ),
      source = dplyr::first(source),
      .groups = "drop"
    )
}

# --- Canonical reader ---------------------------------------------------------

#' Read a canonical per-metric-per-day JSON file
#'
#' Canonical files have the format:
#' \code{{"metric": "...", "date": "...", "units": "...", "samples": [...]}}
#'
#' An unparseable file is skipped with a warning naming the file and the
#' parse error, not raised. A full import sweeps thousands of canonical
#' files; letting one truncated write abort the run would cost every
#' other file in the sweep, and the failure mode is a partially flushed
#' JSON document rather than anything the caller can act on mid-run.
#'
#' @param path Path to the canonical JSON file.
#' @param verbose Logical, print progress. Default FALSE.
#' @return A tibble with columns: \code{date}, \code{metric}, \code{value},
#'   \code{source}. Zero rows, but always those columns, when the file
#'   cannot be parsed or carries no samples.
#' @export
read_canonical_file <- function(path, verbose = FALSE) {
  if (!file.exists(path)) stop("Filen finns inte: ", path)

  raw <- tryCatch(
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    error = function(e) {
      warning("Kunde inte l\u00e4sa canonical-fil, hoppar \u00f6ver: ", path,
        " (", conditionMessage(e), ")",
        call. = FALSE
      )
      NULL
    }
  )
  if (is.null(raw)) {
    return(.empty_health_long())
  }

  # Canonical format: {metric, date, units, samples}
  metric_name <- raw$metric
  samples <- raw$samples
  if (is.null(metric_name) || is.null(samples) || length(samples) == 0) {
    return(.empty_health_long())
  }

  # Sum metrics produce one daily total. Two paths feed it:
  #   1. Fast path: `daily_total` precomputed by the Python writer
  #      (post-2026-05-11 canonical files). Single-row tibble, no
  #      sample parsing.
  #   2. Fallback: older canonical files predate the field. Parse the
  #      samples and aggregate IN THIS FILE — the downstream import
  #      pipeline uses `distinct(date, metric, .keep_all = TRUE)`,
  #      which would otherwise keep a single intra-day sample and
  #      undercount the day. Both paths emit the same shape.
  # The writer adds up every sample, so its total only holds for a day
  # where no minute was delivered by two sources.
  if (metric_name %in% .sum_metrics) {
    no_overlap <- length(.largest_source_per_minute(samples)) == length(samples)
    if (no_overlap && length(raw$daily_total) == 1) {
      first_src <- if (length(samples)) {
        s <- samples[[1]]$source
        if (is.null(s)) NA_character_ else as.character(s)
      } else {
        NA_character_
      }
      return(tibble::tibble(
        date = as.Date(raw$date),
        metric = metric_name,
        value = as.numeric(raw$daily_total),
        source = first_src
      ))
    }
    metric_obj <- list(name = metric_name, data = samples)
    parsed <- .parse_metric(metric_obj)
    if (nrow(parsed) > 1) {
      parsed <- .aggregate_daily(parsed)
    }
    return(parsed)
  }

  # Non-sum metrics: parse and defer aggregation to the global
  # pipeline (mean / min / max semantics differ per metric).
  metric_obj <- list(name = metric_name, data = samples)
  result <- .parse_metric(metric_obj)

  if (verbose && nrow(result) > 0) {
    cat(
      "  ", basename(dirname(path)), "/", basename(path), ":",
      nrow(result), "rader\n"
    )
  }

  result
}


# --- Main reader --------------------------------------------------------------

#' Read a Health Auto Export JSON file
#'
#' Parses all metrics from a single HAE JSON export and returns a tidy
#' long-format tibble.
#'
#' @param path Path to the JSON file.
#' @param verbose Logical, print progress. Default FALSE.
#' @return A tibble with columns: \code{date} (Date), \code{metric}
#'   (character), \code{value} (numeric), \code{source} (character).
#' @export
read_health_export <- function(path, verbose = FALSE) {
  rows <- .read_health_rows(path, verbose)
  sleep <- grepl("^sleep_", rows$metric)
  dplyr::bind_rows(rows[!sleep, ], .one_sleep_night(rows[sleep, ]))
}

# The same, with every source's record of each night, for the import to
# choose from when it has seen all the files.
.read_health_rows <- function(path, verbose = FALSE) {
  if (!file.exists(path)) {
    stop("Filen finns inte: ", path)
  }

  if (verbose) cat("Läser", basename(path), "...\n")
  raw <- jsonlite::fromJSON(path, simplifyVector = FALSE)

  metrics_list <- raw$data$metrics
  if (is.null(metrics_list)) {
    metrics_list <- raw$metrics
  }
  if (is.null(metrics_list)) {
    stop("Kunde inte hitta metrics i JSON-filen")
  }

  if (verbose) cat("  ", length(metrics_list), "metric-grupper\n")

  is_sleep <- vapply(metrics_list, function(m) identical(m$name, "sleep_analysis"), logical(1))
  parts <- NULL

  parsed <- lapply(metrics_list, function(m) {
    result <- tryCatch(
      if (identical(m$name, "sleep_analysis")) .empty_health_long() else .parse_metric(m),
      error = function(e) {
        warning("Kunde inte parsa '", m$name, "': ", conditionMessage(e),
          call. = FALSE
        )
        .empty_health_long()
      }
    )
    if (verbose && nrow(result) > 0) {
      cat("  ", m$name, ":", nrow(result), "rader\n")
    }
    result
  })

  result <- .clean_sources(dplyr::bind_rows(parsed))

  sleep <- .empty_health_long()
  if (any(is_sleep)) {
    tryCatch(
      {
        parts <- .sleep_parts(unlist(lapply(metrics_list[is_sleep], `[[`, "data"), recursive = FALSE))
        sleep <- .sleep_nights(parts)
      },
      error = function(e) {
        parts <<- NULL
        warning("Kunde inte parsa 'sleep_analysis': ", conditionMessage(e), call. = FALSE)
      }
    )
  }

  # Detect non-aggregated data: multiple samples per (date, metric)
  dup_count <- result |>
    dplyr::count(date, metric) |>
    dplyr::filter(n > 1) |>
    nrow()

  if (dup_count > 0) {
    if (verbose) cat("  Aggregerar", dup_count, "duplicerade dag/metric-par\n")
    result <- .aggregate_daily(result)
  }

  # The sleep's parts go along: an import chooses among those of all files.
  structure(dplyr::bind_rows(result, sleep), sleep = parts)
}

# --- Import pipeline ----------------------------------------------------------

#' Import health export data with deduplication
#'
#' Reads all JSON files in the health_export/metrics/ directory (or a
#' specified file), merges with previously cached data, deduplicates on
#' (date, metric), and saves the result.
#'
#' Uses a file manifest to track which files have been imported and their
#' mtime/size. Only new or modified files are re-parsed, making repeated
#' imports fast (skips unchanged files).
#'
#' @param path Optional path to a specific JSON file. If NULL, reads all
#'   JSON files in the health_export/metrics/ directory.
#' @param cache_path Optional path to the RData cache. Defaults to
#'   \code{$TRANING_DATA/cache/health_daily.RData}.
#' @param force Logical, re-import all files regardless of manifest.
#'   Default FALSE.
#' @param save Logical, save to cache after import. Default TRUE.
#' @param verbose Logical, print progress. Default TRUE.
#' @return A tibble of all health data (long format), invisibly.
#' @export
import_health_export <- function(path = NULL, cache_path = NULL,
                                 force = FALSE, save = TRUE,
                                 verbose = TRUE) {
  if (is.null(cache_path)) cache_path <- .hae_cache_path()
  if (save && identical(cache_path, .hae_cache_path())) {
    # On every way out: a run without new data still moves the cache to today.
    on.exit(.refresh_overview_cache(), add = TRUE)
  }

  # Load existing cache
  existing <- load_health_data(cache_path)
  if (verbose && nrow(existing) > 0) {
    cat(
      "Cache:", nrow(existing), "rader,",
      length(unique(existing$metric)), "metrics,",
      as.character(min(existing$date)), "till",
      as.character(max(existing$date)), "\n"
    )
  }

  # Find files to import — prefer canonical/ if it exists, else metrics/
  canonical_dir <- file.path(.hae_dir(), "canonical")
  use_canonical <- is.null(path) && dir.exists(canonical_dir)

  if (is.null(path)) {
    if (use_canonical) {
      canonical_files <- list.files(canonical_dir,
        pattern = "\\.json$",
        full.names = TRUE, recursive = TRUE
      )
      # Also include legacy metrics/ files (sleep spans midnight,
      # kept in legacy format)
      metrics_dir <- file.path(.hae_dir(), "metrics")
      legacy_files <- if (dir.exists(metrics_dir)) {
        list.files(metrics_dir,
          pattern = "\\.json$",
          full.names = TRUE, recursive = FALSE
        )
      } else {
        character(0)
      }
      files <- c(canonical_files, legacy_files)
      if (verbose) {
        cat(
          "Importerar fr\u00e5n canonical/ (", length(canonical_files),
          ") + metrics/ (", length(legacy_files), ")\n"
        )
      }
    } else {
      metrics_dir <- file.path(.hae_dir(), "metrics")
      files <- list.files(metrics_dir,
        pattern = "\\.json$",
        full.names = TRUE, recursive = FALSE
      )
    }
    if (length(files) == 0) {
      if (verbose) cat("Inga JSON-filer att importera\n")
      return(invisible(existing))
    }
  } else {
    files <- path
  }

  # Skip the manifest entirely when we're not going to save (no point
  # reading it, and the default path requires TRANING_DATA which the
  # caller may not have set). Otherwise load it once and reuse at save
  # time so that single-file or forced runs don't overwrite entries for
  # files they didn't touch. .load_manifest() already tolerates corrupt
  # JSON and wrong-shape values; it returns list() in those cases.
  existing_manifest <- if (save) .load_manifest() else list()
  # Use the manifest to filter only when we're doing an unforced full sweep.
  manifest <- if (is.null(path) && !force) existing_manifest else list()
  if (length(manifest) > 0) {
    files_to_parse <- .filter_changed_files(files, manifest)
    n_skipped <- length(files) - length(files_to_parse)
    if (verbose) {
      cat(
        length(files), "filer totalt,", n_skipped,
        "oförändrade (hoppar över),", length(files_to_parse), "att importera\n"
      )
    }
    if (length(files_to_parse) == 0) {
      if (verbose) cat("Alla filer redan importerade — inget att göra\n")
      return(invisible(existing))
    }
  } else {
    files_to_parse <- files
    if (verbose) {
      if (force) {
        cat("Tvångsimport:", length(files_to_parse), "fil(er)\n")
      } else {
        cat("Importerar", length(files_to_parse), "fil(er)\n")
      }
    }
  }

  # Filter to actively used metrics (canonical files only; legacy always kept)
  n_before_filter <- length(files_to_parse)
  files_to_parse <- Filter(function(f) {
    if (!grepl("/canonical/", f, fixed = TRUE)) {
      return(TRUE)
    }
    basename(dirname(f)) %in% .import_metrics
  }, files_to_parse)
  n_filtered <- n_before_filter - length(files_to_parse)
  if (verbose && n_filtered > 0) {
    cat(n_filtered, "filer filtrerade (oanv\u00e4nda metrics)\n")
  }

  is_canonical <- grepl("/canonical/", files_to_parse, fixed = TRUE)
  from_canonical <- dplyr::bind_rows(
    lapply(files_to_parse[is_canonical], read_canonical_file, verbose = verbose)
  )
  legacy <- sapply(files_to_parse[!is_canonical], .read_sleep_rows,
    verbose = verbose, simplify = FALSE
  )
  from_legacy <- dplyr::bind_rows(legacy)
  # Without the data directory there is only what was read and the cache.
  candidates <- .sleep_candidates(legacy, cache_path, path, force, save)
  new_data <- dplyr::bind_rows(from_canonical, from_legacy)

  if (nrow(new_data) == 0) {
    if (verbose) cat("Inga nya data\n")
    # We still need to refresh the manifest. Two reasons we get here with
    # candidates outstanding:
    #   1. Files were considered (md5 changed against manifest) but parsed
    #      to zero rows.
    #   2. The .import_metrics filter just above reduced files_to_parse to
    #      zero — in that case files_to_parse is empty but `files` still
    #      lists everything we evaluated. Use `files` to gate the save so
    #      we don't miss this branch (the bug Copilot flagged).
    if (save && length(files) > 0) {
      .save_manifest(
        .compute_manifest_to_save(files, path, existing_manifest)
      )
    }
    return(invisible(existing))
  }

  # HRV is not taken from one file at a time: a night spans two of them and
  # needs the sleep times. It is computed at the end, from all of them, also
  # when no HRV came in: a night can have ended since the last import.
  without_hrv <- function(d) {
    if (nrow(d) == 0) d else d[!d$metric %in% .hrv_metrics, ]
  }
  from_canonical <- without_hrv(from_canonical)
  from_legacy <- without_hrv(from_legacy)
  new_data <- dplyr::bind_rows(from_canonical, from_legacy)

  # Merge: new_data first so fresher values win when source rank is tied
  combined <- dplyr::bind_rows(new_data, existing)
  if (nrow(from_canonical) > 0) {
    # A canonical file holds everything known about its (date, metric), so
    # it replaces what is there. Left to the source ranking below, a day's
    # new total from an unlisted source lost to the old one for good.
    combined <- dplyr::bind_rows(
      from_canonical,
      dplyr::anti_join(
        dplyr::bind_rows(from_legacy, existing),
        dplyr::filter(from_canonical, !is.na(.data$value)),
        by = c("date", "metric")
      )
    )
  }
  combined <- .clean_sources(combined)
  # The cache holds only what was chosen before. It is asked for the nights no
  # file has.
  cache <- existing
  if (nrow(cache) > 0) cache <- cache[!cache$date %in% candidates$dates, ]
  sleep <- .merge_sleep(candidates$nights, cache)
  combined <- combined[!grepl("^sleep_", combined$metric), ]
  combined$.src_rank <- match(combined$source, .source_priority)
  combined$.src_rank[is.na(combined$.src_rank)] <- 99L
  health_daily <- combined |>
    dplyr::arrange(date, metric, .src_rank) |>
    dplyr::distinct(date, metric, .keep_all = TRUE) |>
    dplyr::select(-".src_rank") |>
    dplyr::bind_rows(sleep) |>
    dplyr::arrange(date, metric)

  # Filter to actively used metrics (legacy files may bring in extras)
  all_sleep <- grepl("^sleep_", health_daily$metric)
  keep <- health_daily$metric %in% .import_metrics | all_sleep
  n_dropped <- sum(!keep)
  if (n_dropped > 0 && verbose) {
    cat("Filtrerade bort", n_dropped, "rader (oanv\u00e4nda metrics)\n")
  }
  health_daily <- health_daily[keep, ]
  if (nzchar(Sys.getenv("TRANING_DATA"))) {
    health_daily <- .with_hrv_nights(
      health_daily, files_to_parse[!is_canonical]
    )
  }

  n_new <- nrow(health_daily) - nrow(existing)
  if (verbose) {
    cat(
      "Resultat:", nrow(health_daily), "rader",
      "(", n_new, "nya)\n"
    )
    cat(
      "Period:", as.character(min(health_daily$date)), "till",
      as.character(max(health_daily$date)), "\n"
    )
    cat("Metrics:", length(unique(health_daily$metric)), "\n")
  }

  if (save) {
    save_health_data(health_daily, cache_path)
    if (verbose) cat("Sparad:", cache_path, "\n")

    # Update manifest using the same rule applied at every exit path —
    # see .compute_manifest_to_save() for the policy.
    .save_manifest(
      .compute_manifest_to_save(files, path, existing_manifest)
    )
    if (verbose) cat("Manifest uppdaterad\n")

    # Alcohol derivations read the canonical files directly (clock times
    # and per-sample sources, both lost in health_daily) and are enriched
    # once here rather than by each consumer. Never fatal: a failure
    # costs the alcohol table, not the health cache just written.
    .refresh_alcohol_cache(cache_path, verbose = verbose)
  }

  invisible(health_daily)
}

# --- Cache I/O ----------------------------------------------------------------

#' Load cached health data
#'
#' @param cache_path Path to RData file. Defaults to
#'   \code{$TRANING_DATA/cache/health_daily.RData}.
#' @return A tibble (empty tibble if cache doesn't exist).
#' @export
load_health_data <- function(cache_path = NULL) {
  if (is.null(cache_path)) cache_path <- .hae_cache_path()
  if (!file.exists(cache_path)) {
    return(tibble::tibble(
      date   = as.Date(character()),
      metric = character(),
      value  = numeric(),
      source = character()
    ))
  }
  load(cache_path)
  health_daily
}

#' Save health data to cache
#'
#' @param health_daily Tibble of health data.
#' @param cache_path Path to RData file.
#' @export
save_health_data <- function(health_daily, cache_path = NULL) {
  if (is.null(cache_path)) cache_path <- .hae_cache_path()
  cache_dir <- dirname(cache_path)
  if (!dir.exists(cache_dir)) dir.create(cache_dir, recursive = TRUE)
  save_atomic(health_daily, file = cache_path)
}

# --- Convenience accessors ----------------------------------------------------

#' Pivot health data to wide format (one row per date)
#'
#' @param health_daily Long-format tibble from \code{import_health_export()}.
#' @param metrics Character vector of metric names to include. NULL = all.
#' @return A wide tibble with one row per date and one column per metric.
#' @export
pivot_health_wide <- function(health_daily, metrics = NULL) {
  if (!is.null(metrics)) {
    health_daily <- health_daily |>
      dplyr::filter(metric %in% metrics)
  }
  health_daily |>
    dplyr::select(date, metric, value) |>
    tidyr::pivot_wider(names_from = metric, values_from = value)
}

#' Get readiness metrics for a date range
#'
#' Returns daily values for the core readiness metrics: resting HR,
#' sleep, oxygen saturation, respiratory rate and wrist temperature. HRV has
#' its own reader, \code{.hrv_assessment()}.
#'
#' @param health_daily Long-format tibble from \code{import_health_export()}.
#' @param after Start date (inclusive). NULL = no lower bound.
#' @param before End date (inclusive). NULL = no upper bound.
#' @return A wide tibble with readiness metrics per day.
#' @export
get_readiness <- function(health_daily, after = NULL, before = NULL) {
  readiness_metrics <- c(
    "resting_heart_rate",
    "sleep_totalSleep", "sleep_deep", "sleep_rem",
    "sleep_core", "sleep_awake",
    "blood_oxygen_saturation", "respiratory_rate",
    "apple_sleeping_wrist_temperature"
  )

  df <- health_daily |>
    dplyr::filter(metric %in% readiness_metrics)

  if (!is.null(after)) df <- df |> dplyr::filter(date >= as.Date(after))
  if (!is.null(before)) df <- df |> dplyr::filter(date <= as.Date(before))

  wide <- df |>
    dplyr::select(date, metric, value) |>
    tidyr::pivot_wider(names_from = metric, values_from = value) |>
    dplyr::arrange(date)

  wide
}

# --- Import metric filter ----------------------------------------------------
# Only these metrics are parsed into health_daily.RData. Canonical files
# for all metrics remain on disk — add a metric here and run
# --import-health --force to include it in the cache.
.import_metrics <- c(
  # Readiness core (tier 2)
  "resting_heart_rate",
  "heart_rate_variability", "heart_rate_variability_rmssd",
  "sleep_totalSleep", "sleep_deep",
  # Sleep stages (used by get_readiness, plot_health, dashboard)
  "sleep_rem", "sleep_core", "sleep_awake",
  # Rare / high signal (tier 1)
  "vo2_max", "blood_oxygen_saturation", "cardio_recovery",
  "respiratory_rate", "apple_sleeping_wrist_temperature",
  "running_ground_contact_time", "running_power", "running_speed",
  "running_stride_length", "running_vertical_oscillation",
  # Activity — daily totals from the canonical `daily_total` fast-path.
  # active_energy and walking_running_distance used to be excluded
  # because parsing their 1000+ intra-day samples per day was too
  # expensive; the fast-path in read_canonical_file() makes inclusion
  # near-free for files written by the post-2026-05-11 storage layer.
  "step_count", "active_energy", "walking_running_distance",
  # basal_energy_burned joins active_energy as the second half of total
  # daily expenditure — the denominator the alcohol energy share is
  # reported against (R/alcohol.R). Same daily_total fast-path, so the
  # cost is one extra row per day.
  "basal_energy_burned",
  # Alcohol: per-drink counts from DrinkControl via HealthKit. Summed
  # per day (see inst/metric_taxonomy.json) and classified tier 3 below
  # so a logged drink never triggers a push on its own.
  "alcohol_consumption",
  # Body composition
  "weight_body_mass"
)

# --- Delta-based insight ----------------------------------------------------

# Tier 1: rare metrics — always report any change
.tier1_metrics <- c(
  "vo2_max", "blood_oxygen_saturation",
  "respiratory_rate", "apple_sleeping_wrist_temperature"
)

# Workout-only metrics — recorded by the watch during a session, not daily
# values. They belong to a per-session insight, not to the daily health
# digest. health_insight_delta() skips these; future workout-insight code
# can surface them. Labels/units below are kept for that future use.
.pass_metrics <- c(
  "cardio_recovery",
  "running_ground_contact_time", "running_power", "running_speed",
  "running_stride_length", "running_vertical_oscillation"
)

# Tier 2: daily metrics — report if significant vs 7d average
.tier2_thresholds <- list(
  hrv                    = 5, # ms
  resting_heart_rate     = 4, # bpm
  sleep_totalSleep       = 0.5, # hours
  sleep_deep             = 0.3 # hours
)

# Tier 3: high-frequency, low-insight — never report
.tier3_metrics <- c(
  "step_count", "active_energy", "basal_energy_burned", "flights_climbed",
  "apple_exercise_time", "walking_running_distance", "heart_rate",
  "heart_rate_min", "heart_rate_avg", "heart_rate_max",
  "environmental_audio_exposure", "headphone_audio_exposure",
  "physical_effort", "apple_stand_hour", "apple_stand_time",
  "stair_speed_up", "stair_speed_down", "time_in_daylight",
  "walking_speed", "walking_step_length",
  "walking_asymmetry_percentage", "walking_double_support_percentage",
  "walking_heart_rate_average",
  # Alcohol is reported through the dedicated alcohol lines
  # (.insight_alcohol_line in R/alcohol.R), never as a raw delta. Listing
  # it here is not optional: an unclassified metric defaults to tier 1,
  # which would fire a notification for every single logged drink.
  "alcohol_consumption",
  # Nutritional
  "dietary_energy", "dietary_sugar", "dietary_water", "protein",
  "carbohydrates", "total_fat", "fiber", "saturated_fat",
  "monounsaturated_fat", "polyunsaturated_fat", "sodium", "potassium",
  "calcium", "iron", "zinc", "magnesium", "manganese", "copper",
  "phosphorus", "selenium", "iodine", "caffeine",
  "vitamin_a", "vitamin_b6", "vitamin_c", "vitamin_e", "vitamin_k",
  "folate", "niacin", "riboflavin", "thiamin", "pantothenic_acid",
  # Other low-signal
  "body_fat_percentage", "body_mass_index", "lean_body_mass",
  "weight_body_mass", "height", "handwashing",
  "mindful_minutes", "number_of_times_fallen",
  "cycling_distance", "swimming_distance", "swimming_stroke_count",
  "distance_downhill_snow_sports", "six_minute_walking_test_distance",
  # Sleep sub-metrics (total and deep handled in tier 2)
  "sleep_rem", "sleep_core", "sleep_awake", "sleep_inBed",
  "sleep_asleep", "sleep_inBedStart", "sleep_inBedEnd",
  "sleep_sleepStart", "sleep_sleepEnd", "sleep_analysis",
  "basal_body_temperature"
)

# Human-readable labels for metrics (Swedish)
.metric_labels <- c(
  hrv                              = "HRV",
  resting_heart_rate               = "vila",
  sleep_totalSleep                 = "s\u00f6mn",
  sleep_deep                       = "djups\u00f6mn",
  vo2_max                          = "VO2max",
  blood_oxygen_saturation          = "SpO2",
  cardio_recovery                  = "cardio recovery",
  respiratory_rate                 = "andningsfrekvens",
  apple_sleeping_wrist_temperature = "handledstemperatur",
  running_ground_contact_time      = "markkontakt",
  running_power                    = "l\u00f6peffekt",
  running_speed                    = "l\u00f6phastighet",
  running_stride_length            = "stegl\u00e4ngd",
  running_vertical_oscillation     = "vertikal oscillation",
  alcohol_consumption              = "alkohol",
  basal_energy_burned              = "basalf\u00f6rbr\u00e4nning"
)

# Units for metrics
.metric_units <- c(
  hrv                              = "ms",
  resting_heart_rate               = "bpm",
  sleep_totalSleep                 = "h",
  sleep_deep                       = "h",
  vo2_max                          = "",
  blood_oxygen_saturation          = "%",
  cardio_recovery                  = "bpm",
  respiratory_rate                 = "/min",
  apple_sleeping_wrist_temperature = "\u00b0C",
  running_ground_contact_time      = "ms",
  running_power                    = "W",
  running_speed                    = "m/s",
  running_stride_length            = "m",
  running_vertical_oscillation     = "cm",
  alcohol_consumption              = "glas",
  # kJ, not kcal: health_daily stores the raw qty HAE wrote, and nothing
  # converts energy at import. active_energy is handled the same way, by
  # not being converted either. The label has to name what is actually
  # in the column, or a future caller renders "1 900 kcal" for a 1 900 kJ
  # day. The alcohol module needs kilocalories and gets them by reading
  # the units field off the canonical documents, where it survives.
  basal_energy_burned              = "kJ"
)


#' Generate delta-based health insight text
#'
#' Compares before/after health data tibbles and produces Swedish-language
#' insight text about meaningful changes only.
#'
#' @param before Tibble of health data before import (long format:
#'   date, metric, value, source).
#' @param after Same format, after import.
#' @return Character string. Empty string if no meaningful changes.
#' @export
health_insight_delta <- function(before, after) {
  if (is.null(after) || nrow(after) == 0) {
    return("")
  }

  # One measure of HRV, the one in use now, compared with itself.
  before <- .with_one_hrv(before, max(after$date))
  after <- .with_one_hrv(after)

  # Find changed (date, metric) pairs
  after_key <- after |>
    dplyr::select(date, metric, value)
  before_key <- if (nrow(before) > 0) {
    before |> dplyr::select(date, metric, value)
  } else {
    tibble::tibble(
      date = as.Date(character()), metric = character(),
      value = numeric()
    )
  }

  changed <- dplyr::anti_join(after_key, before_key,
    by = c("date", "metric", "value")
  )
  if (nrow(changed) == 0) {
    return("")
  }

  # Focus on latest date

  focus_date <- max(changed$date)
  changed <- changed |> dplyr::filter(date == focus_date)

  parts <- character()

  for (i in seq_len(nrow(changed))) {
    m <- changed$metric[i]
    v <- changed$value[i]

    # Tier 3 and per-session metrics: skip
    if (m %in% .tier3_metrics) next
    if (m %in% .pass_metrics) next

    label <- if (m %in% names(.metric_labels)) .metric_labels[[m]] else m
    unit <- if (m %in% names(.metric_units)) .metric_units[[m]] else ""
    unit_str <- if (nzchar(unit)) paste0(" ", unit) else ""

    if (m %in% .tier1_metrics) {
      # Tier 1: always report
      parts <- c(parts, paste0(label, " ", fmt_dec_sv(v, trim_zero = TRUE), unit_str))
    } else if (m %in% names(.tier2_thresholds)) {
      # Tier 2: compare against 7d rolling average from before
      threshold <- .tier2_thresholds[[m]]
      hist_vals <- before |>
        dplyr::filter(
          metric == m,
          date >= focus_date - 7,
          date < focus_date
        ) |>
        dplyr::pull(value)

      avg7d <- if (length(hist_vals) >= 2) mean(hist_vals, na.rm = TRUE) else NA

      # Sleep < 5.5h always flags
      if (m == "sleep_totalSleep" && !is.na(v) && v < 5.5) {
        parts <- c(parts, paste0(
          label, " ", fmt_dec_sv(v, trim_zero = TRUE), unit_str,
          " (kort natt)"
        ))
        next
      }

      if (!is.na(avg7d)) {
        delta <- v - avg7d
        if (abs(delta) >= threshold) {
          sign_str <- if (delta > 0) "+" else ""
          parts <- c(parts, paste0(
            label, " ", fmt_dec_sv(v, trim_zero = TRUE), unit_str,
            " (", sign_str, fmt_dec_sv(delta, trim_zero = TRUE),
            " vs 7d)"
          ))
        }
      } else {
        # No history — report as new
        parts <- c(parts, paste0(label, " ", fmt_dec_sv(v, trim_zero = TRUE), unit_str))
      }
    } else {
      # Unknown metric (not in any tier) — treat as tier 1
      parts <- c(parts, paste0(label, " ", fmt_dec_sv(v, trim_zero = TRUE), unit_str))
    }
  }

  if (length(parts) == 0) {
    return("")
  }

  date_str <- format(focus_date, "%e %b") |> trimws()
  paste0("H\u00e4lsa ", date_str, ": ", paste(parts, collapse = ", "))
}


# --- Tillst\u00e5nds-baserad insight (state notification) -------------------------

# Component spec used by the readiness/update insight functions:
# label  = Swedish text
# unit   = printed unit (no leading space)
# digits = decimals rendered in prose (Swedish comma via fmt_dec_sv)
# baseline_label = "vs 7d" / "vs normalt" / etc., printed alongside the delta
.readiness_components <- list(
  hrv = list(
    label_neg = "svag HRV", label_pos = "stark HRV", label_ok = "HRV",
    unit = "ms", digits = 0
  ),
  sleep = list(
    label_neg = "kort s\u00f6mn", label_pos = "bra s\u00f6mn", label_ok = "s\u00f6mn",
    unit = "h", digits = 1, baseline_label = "mot veckosnittet"
  ),
  rhr = list(
    label_neg = "f\u00f6rh\u00f6jd vilopuls", label_pos = "l\u00e5g vilopuls", label_ok = "vilopuls",
    unit = "bpm", digits = 0, baseline_label = "mot normalt"
  ),
  load = list(
    label_neg = "mycket tr\u00e4ning i g\u00e5r",
    unit = "", digits = 1
  ),
  wrist_temp = list(
    label_neg = "f\u00f6rh\u00f6jd handledstemperatur",
    label_pos = "l\u00e5g handledstemperatur",
    label_ok = "handledstemperatur",
    unit = "\u00b0C", digits = 1, baseline_label = "mot normalt"
  )
)

#' Pull today's readiness row + raw-value baselines for prose rendering
#'
#' Internal helper. Takes the same inputs as compute_readiness() but augments
#' the latest day with the raw sleep 7d baseline. Returns NULL if no readiness row can be produced.
#'
#' @keywords internal
.readiness_for_insight <- function(health_daily, summaries, on_date = NULL,
                                   hr_max = NULL, hr_rest = NULL,
                                   readiness = NULL) {
  if (is.null(health_daily) || nrow(health_daily) == 0) {
    return(NULL)
  }
  # `readiness`: compute_readiness() of the same inputs, when the caller has it.
  r <- readiness %||% tryCatch(
    compute_readiness(health_daily, summaries,
      hr_max = hr_max, hr_rest = hr_rest
    ),
    error = function(e) NULL
  )
  if (is.null(r) || nrow(r) == 0) {
    return(NULL)
  }

  if (is.null(on_date)) on_date <- max(r$date)
  on_date <- as.Date(on_date)
  row <- r[r$date == on_date, , drop = FALSE]
  if (nrow(row) == 0) {
    return(NULL)
  }

  # Raw sleep 7d mean
  sleep_7d <- health_daily |>
    dplyr::filter(
      metric == "sleep_totalSleep",
      date >= on_date - 7, date < on_date
    ) |>
    dplyr::pull(value)
  sleep_7d_mean <- if (length(sleep_7d) >= 2) mean(sleep_7d, na.rm = TRUE) else NA_real_

  list(
    row = row,
    sleep_7d = sleep_7d_mean
  )
}

#' Build component summary for prose rendering
#'
#' @keywords internal
.readiness_component_summary <- function(ctx) {
  row <- ctx$row
  list(
    hrv = list(
      # Without a baseline there is no judgement, so HRV counts as missing.
      value = if (is.finite(row$hrv_score)) round(row$hrv_ms, 0) else NA_real_,
      delta = round(row$hrv_7d - row$hrv_base, 0),
      flag = isTRUE(row$hrv_flag),
      score = row$hrv_score,
      week = row$hrv_7d, low = row$hrv_low, high = row$hrv_high
    ),
    sleep = list(
      value = if (is.finite(row$sleep_total)) round(row$sleep_total, 1) else NA_real_,
      delta = if (is.finite(row$sleep_total) && is.finite(ctx$sleep_7d)) {
        round(row$sleep_total - ctx$sleep_7d, 1)
      } else {
        NA_real_
      },
      flag = isTRUE(row$sleep_flag),
      score = row$sleep_score
    ),
    rhr = list(
      value = if (is.finite(row$resting_hr)) round(row$resting_hr, 0) else NA_real_,
      delta = if (is.finite(row$rhr_deviation)) round(row$rhr_deviation, 1) else NA_real_,
      flag  = isTRUE(row$rhr_flag),
      score = row$rhr_score
    ),
    load = list(
      value = if (is.finite(row$tsb)) round(row$tsb, 1) else NA_real_,
      delta = NA_real_,
      flag = isTRUE(row$load_flag),
      score = row$trimp_score,
      trimp_yesterday = row$trimp_yesterday,
      atl = row$atl
    ),
    wrist_temp = if ("wrist_temp" %in% names(row) && is.finite(row$wrist_temp)) {
      list(
        value = round(row$wrist_temp, 1),
        delta = if (is.finite(row$wrist_temp_deviation)) {
          round(row$wrist_temp_deviation, 2)
        } else {
          NA_real_
        },
        flag = isTRUE(row$wrist_temp_flag),
        score = row$wrist_temp_score
      )
    } else {
      NULL
    }
  )
}

#' Render one component as Swedish prose with optional delta
#'
#' @keywords internal
.render_component <- function(name, c, kind = c("neg", "pos", "ok"),
                              brief = FALSE) {
  kind <- match.arg(kind)
  spec <- .readiness_components[[name]]
  if (is.null(spec) || is.null(c) || is.na(c$value)) {
    return(NA_character_)
  }

  # "kort sömn" needs a night that is short both against the personal
  # normal and in itself: few deep and REM hours can lower the score of a
  # long one.
  if (name == "sleep" && kind == "neg" &&
    (c$value >= 7 || (!is.na(c$delta) && c$delta >= 0))) {
    kind <- "ok"
  }

  label <- spec[[paste0("label_", kind)]]
  unit_str <- if (nzchar(spec$unit)) paste0(" ", spec$unit) else ""
  val_str <- fmt_dec_sv(c$value, digits = spec$digits)

  # The short wording, for a notification that does not fit otherwise.
  if (brief) {
    if (name == "load") {
      if (isTRUE(c$flag)) {
        return(label %||% "mycket tr\u00e4ning i g\u00e5r")
      }
      sign_str <- if (c$value > 0) "+" else ""
      return(paste0("tr\u00e4ningsbalans ", sign_str, val_str))
    }
    return(paste0(label, " ", val_str, unit_str))
  }

  # Load, unflagged, is TSB (form); flagged is yesterday against ATL, which
  # is what the score measures.
  if (name == "load" && (kind == "neg" || isTRUE(c$flag))) {
    volume <- paste0(
      "belastning ", fmt_dec_sv(c$trimp_yesterday, digits = 0),
      " mot dagssnittet ", fmt_dec_sv(c$atl, digits = 0), " senaste tiden"
    )
    # The label already says which day.
    return(if (kind == "neg") {
      paste0(label, " (", volume, ")")
    } else {
      paste0("g\u00e5rdagens ", volume)
    })
  }
  if (name == "load") {
    sign_str <- if (!is.na(c$value) && c$value > 0) "+" else ""
    # The same bands and words as the notifications.
    meaning <- tolower(.tsb_band(c$value)$short)
    return(paste0(
      "tr\u00e4ningsbalans (", sign_str, val_str, ", ", meaning, ")"
    ))
  }

  # HRV is judged on the week, so the week and the normal zone are shown.
  if (name == "hrv") {
    if (kind == "pos" && round(c$week) <= round(c$high)) label <- spec$label_ok
    ms <- function(x) fmt_dec_sv(x, digits = 0)
    return(paste0(
      label, " (", val_str, " ms i natt, veckosnitt ", ms(c$week),
      ", normalt ", ms(c$low), "\u2013", ms(c$high), ")"
    ))
  }

  # Drop the "vs Xd" suffix when delta rounds to zero \u2014 adds no information
  delta_meaningful <- !is.na(c$delta) &&
    abs(c$delta) >= switch(name,
      sleep = 0.1,
      rhr = 0.5,
      wrist_temp = 0.05,
      0
    )
  # A delta that prints as zero says nothing either.
  if (delta_meaningful && round(abs(c$delta), spec$digits) > 0) {
    sign_str <- if (c$delta > 0) "+" else ""
    paste0(
      label, " (", val_str, unit_str, ", ", sign_str,
      fmt_dec_sv(c$delta, digits = spec$digits), " ",
      spec$baseline_label, ")"
    )
  } else {
    paste0(label, " (", val_str, unit_str, ")")
  }
}

# The words for a component: the negative label only for a low score, since
# the cause of a Gul day can be a value inside the normal range.
.component_kind <- function(c) {
  if (isTRUE(c$flag)) {
    if (isTRUE(c$score < .LOW_SCORE)) "neg" else "ok"
  } else if (isTRUE(c$score >= 80)) {
    "pos"
  } else {
    "ok"
  }
}

# "Drar ner: ..." and "OK: ...", for the notification, get_form and the
# dashboard. A component without a score has no part in the verdict and is
# left out.
.shown_components <- function(comps) {
  Filter(
    function(c) isFALSE(is.na(c$value)) && isFALSE(is.na(c$score)), comps
  )
}

.form_lines <- function(comps, brief = FALSE) {
  shown <- .shown_components(comps)
  text <- vapply(names(shown), function(name) {
    .render_component(name, shown[[name]], .component_kind(shown[[name]]),
      brief = brief
    )
  }, character(1))
  down <- vapply(shown, function(c) isTRUE(c$flag), logical(1))
  line <- function(label, parts) {
    if (length(parts) > 0) paste0(label, ": ", paste(parts, collapse = ", "), ".")
  }
  c(down = line("Drar ner", text[down]), ok = line("OK", text[!down]))
}

# The last resort for the "OK:" line: the names without their values.
.ok_names_line <- function(comps) {
  ok <- Filter(function(c) !isTRUE(c$flag), .shown_components(comps))
  names_sv <- c(
    hrv = "HRV", sleep = "s\u00f6mn", rhr = "vilopuls",
    load = "tr\u00e4ningsbalans", wrist_temp = "handledstemperatur"
  )
  if (length(ok) > 0) paste0("OK: ", paste(names_sv[names(ok)], collapse = ", "), ".")
}

# --- Sport activity helpers for notification prose --------------------------
# These produce the per-sport summary lines that are appended to the daily
# readiness prose ("Senaste dygnet:" + the Sunday weekly recap). Helpers
# return NULL when there's nothing useful to say so callers can omit the
# line silently.

# Recent sport activity within `hours` of `on_date`. Returns a data frame
# of (sport, sessions, km) ordered by km descending, or NULL if no rows
# pass the per-sport distance threshold (>= 0.1 km).  Distance-less
# sports (gym/strength rows that have sessions but no kilometres) are
# dropped — listing "styrketräning 0.0 km" in the push reads as noise.
.recent_sport_activity <- function(summaries, on_date, hours = 24L) {
  if (is.null(summaries) || !is.data.frame(summaries) || nrow(summaries) == 0) {
    return(NULL)
  }
  if (!all(c("sport", "sessionStart", "distance") %in% names(summaries))) {
    return(NULL)
  }
  end_ts <- as.POSIXct(as.character(on_date),
    format = "%Y-%m-%d", tz = "UTC"
  ) +
    as.difftime(1, units = "days")
  start_ts <- end_ts - as.difftime(hours, units = "hours")

  recent <- summaries[
    !is.na(summaries$sessionStart) &
      summaries$sessionStart >= start_ts &
      summaries$sessionStart < end_ts &
      !is.na(summaries$sport), ,
    drop = FALSE
  ]
  if (nrow(recent) == 0) {
    return(NULL)
  }

  agg <- by(recent, recent$sport, function(d) {
    data.frame(
      sport = d$sport[1],
      sessions = nrow(d),
      km = sum(as.numeric(d$distance), na.rm = TRUE) / 1000,
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, agg)
  out <- out[!is.na(out$km) & out$km >= 0.1, , drop = FALSE]
  if (nrow(out) == 0) {
    return(NULL)
  }
  rownames(out) <- NULL
  out[order(-out$km), , drop = FALSE]
}

# Same shape as .recent_sport_activity but for an ISO calendar week.
# `week_offset = 0` is the week containing on_date, `-1` is the previous
# week, etc. Returns a list with `iso_week`, `total_km`, `total_trimp`
# (multi-sport HR-based weekly load), and a per-sport data frame
# (zero-rows when no sessions reached the 0.1 km floor).
#
# `daily_trimp` is the (date, daily_trimp) tibble from compute_trimp()
# — passing it in lets the caller compute TRIMP once with its preferred
# HR anchors and have every weekly aggregation read off the same scale.
# When NULL, total_trimp falls back to NA (the recap then falls through
# to km-delta).
.weekly_sport_aggregate <- function(summaries, on_date, week_offset = 0L,
                                    daily_trimp = NULL) {
  if (is.null(summaries) || !is.data.frame(summaries) || nrow(summaries) == 0) {
    return(NULL)
  }
  # Required columns for the per-sport aggregation. Mirrors the guard
  # in .recent_sport_activity() — partial/legacy caches can omit any
  # of these and would otherwise crash on $-indexing below.
  if (!all(c("sessionStart", "sport", "distance") %in% names(summaries))) {
    return(NULL)
  }
  ref <- as.Date(on_date) + (week_offset * 7L)
  # ISO week: Monday start. as.POSIXlt$wday returns 0 (Sun) .. 6 (Sat).
  wday <- as.POSIXlt(ref)$wday
  monday_offset <- if (wday == 0L) 6L else (wday - 1L)
  monday <- ref - monday_offset
  end_ts <- as.POSIXct(as.character(monday + 7L),
    format = "%Y-%m-%d", tz = "UTC"
  )
  start_ts <- as.POSIXct(as.character(monday),
    format = "%Y-%m-%d", tz = "UTC"
  )

  # Sum the precomputed daily TRIMP into a single weekly scalar.
  # `daily_trimp` carries the caller's HR anchors so the recap stays
  # on the same scale as readiness/TSB even when hr_max/hr_rest are
  # passed explicitly.
  total_trimp <- NA_real_
  if (!is.null(daily_trimp) && is.data.frame(daily_trimp) &&
    nrow(daily_trimp) > 0 &&
    all(c("date", "daily_trimp") %in% names(daily_trimp))) {
    # Drop NA dates up front — they leak through compute_trimp() when a
    # session has NA sessionStart, and would otherwise make
    # `daily_trimp$date >= monday` return NA and crash the if() below
    # ("missing value where TRUE/FALSE needed").
    valid <- !is.na(daily_trimp$date)
    if (any(valid)) {
      dt <- daily_trimp[valid, , drop = FALSE]
      in_week <- dt$date >= as.Date(monday) &
        dt$date < as.Date(monday + 7L)
      if (any(in_week)) {
        week_vals <- dt$daily_trimp[in_week]
        if (any(!is.na(week_vals))) total_trimp <- sum(week_vals, na.rm = TRUE)
      }
    }
  }

  rows <- summaries[
    !is.na(summaries$sessionStart) &
      summaries$sessionStart >= start_ts &
      summaries$sessionStart < end_ts &
      !is.na(summaries$sport), ,
    drop = FALSE
  ]
  if (nrow(rows) == 0) {
    return(list(
      iso_week = format(monday, "%G-W%V"),
      total_km = 0,
      total_trimp = total_trimp,
      per_sport = data.frame(
        sport = character(0), sessions = integer(0),
        km = numeric(0), stringsAsFactors = FALSE
      )
    ))
  }
  agg <- by(rows, rows$sport, function(d) {
    data.frame(
      sport = d$sport[1],
      sessions = nrow(d),
      km = sum(as.numeric(d$distance), na.rm = TRUE) / 1000,
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, agg)
  # Drop zero-distance sports so they don't inflate the "över N sporter"
  # count or render as "styrketräning 0.0 km".
  out <- out[!is.na(out$km) & out$km >= 0.1, , drop = FALSE]
  rownames(out) <- NULL
  out <- out[order(-out$km), , drop = FALSE]

  list(
    iso_week    = format(monday, "%G-W%V"),
    total_km    = sum(out$km),
    total_trimp = total_trimp,
    per_sport   = out
  )
}

# Format a single distance for in-line text (one decimal under 10, integer
# from 10 km).
.fmt_km <- function(km) {
  if (is.na(km)) {
    return("")
  }
  if (km >= 10) {
    format(round(km), big.mark = "")
  } else {
    fmt_dec_sv(km)
  }
}

# Build the "Senaste dygnet: löpning 8.1 km, gång 4.2 km." line, or NULL.
.format_recent_activity_line <- function(activity) {
  if (is.null(activity) || nrow(activity) == 0) {
    return(NULL)
  }
  parts <- vapply(seq_len(nrow(activity)), function(i) {
    sport <- tolower(.sport_label_sv(activity$sport[i]))
    paste0(sport, " ", .fmt_km(activity$km[i]), " km")
  }, character(1))
  paste0("Senaste dygnet: ", paste(parts, collapse = ", "), ".")
}

# Extract the ISO week number ("YYYY-WNN" -> "NN", padding stripped)
# for inline references like "mot v.19". Returns NULL when the slot
# is missing or malformed so callers can fall back on neutral wording.
.iso_week_number <- function(iso_week) {
  if (is.null(iso_week) || is.na(iso_week)) {
    return(NULL)
  }
  parts <- strsplit(as.character(iso_week), "W", fixed = TRUE)[[1]]
  if (length(parts) != 2L) {
    return(NULL)
  }
  num <- suppressWarnings(as.integer(parts[2]))
  if (is.na(num)) {
    return(NULL)
  }
  as.character(num) # drops the leading zero in "05" -> "5"
}

# Build the displayed numbers for one week's recap: a single rounded
# value per sport plus the matching total. Per-sport entries use
# integer rendering above 1 km when the weekly total reaches 10 km
# (keeps "57, 16, 6" from reading as a mixed-precision list), but any
# sub-1 km bucket keeps one-decimal precision so a 0.3 km strength
# session doesn't get rendered as "0" — that would read as no
# activity even though the sport was included. The total is computed
# off the same rendered values so the parts always sum to it, and the
# delta vs the previous week uses these displayed totals for the same
# reason. Returns a list with three numerics-or-strings of equal
# length to per_sport plus a scalar total.
.weekly_recap_display <- function(weekly) {
  per <- weekly$per_sport
  total_km <- weekly$total_km
  if (is.null(per) || nrow(per) == 0) {
    return(list(
      per_str = character(0), total_num = total_km,
      total_str = .fmt_km(total_km)
    ))
  }
  if (!is.finite(total_km) || total_km < 10) {
    # Under 10 km the line renders one-decimal precision throughout
    # (.fmt_km's rule). Derive the total from the rounded per-sport
    # values so the parts always add up exactly to the displayed total
    # — same contract as the integer-mode branch below.
    per_num <- round(per$km, 1)
    per_str <- vapply(per_num, .fmt_km, character(1))
    total_num <- sum(per_num)
    # Pin the total to one decimal even if the rounded sum lands on
    # 10.0 — falling through to .fmt_km() would render that as "10"
    # next to per-sport entries still rendered with one decimal, so
    # the line would read "10 km (sport 5.0, sport 5.0)" with mixed
    # precision.
    return(list(
      per_str = per_str, total_num = total_num,
      total_str = fmt_dec_sv(total_num)
    ))
  }
  use_decimal <- per$km < 1
  per_num <- ifelse(use_decimal, round(per$km, 1), round(per$km))
  # Render each entry individually: vectorised format() picks one
  # precision for the whole vector, which would force "50.0" alongside
  # "0.3" rather than "50" alongside "0.3".
  per_str <- vapply(seq_along(per_num), function(i) {
    if (use_decimal[i]) {
      fmt_dec_sv(per_num[i])
    } else {
      format(per_num[i], big.mark = "", trim = TRUE)
    }
  }, character(1))
  total_num <- sum(per_num)
  # If any per-sport entry is sub-1 we render it with one decimal, so
  # the total has to match that precision — otherwise "50.3 km
  # (löpning 50, styrketräning 0.3)" would print as "50 km (...)"
  # and lose the .3 from the sum.
  total_str <- if (any(use_decimal)) {
    fmt_dec_sv(total_num)
  } else {
    format(round(total_num), big.mark = "", trim = TRUE)
  }
  list(per_str = per_str, total_num = total_num, total_str = total_str)
}

# Build "Förra veckan: ..." line. `prefix` controls the Swedish header.
# Delta is preferred against TRIMP (intensity-aware load) so a week of
# easy cycling km doesn't outrank a hard running week — falls back to
# km-delta when no HR-anchored TRIMP is available.
.format_weekly_summary_line <- function(weekly, previous = NULL,
                                        prefix = "Förra veckan") {
  if (is.null(weekly) || weekly$total_km < 0.1) {
    return(NULL)
  }
  per <- weekly$per_sport
  n_sports <- nrow(per)
  disp <- .weekly_recap_display(weekly)

  body <- if (n_sports == 1) {
    sport <- tolower(.sport_label_sv(per$sport[1]))
    paste0(disp$total_str, " km ", sport)
  } else if (n_sports == 2) {
    s1 <- tolower(.sport_label_sv(per$sport[1]))
    s2 <- tolower(.sport_label_sv(per$sport[2]))
    paste0(
      disp$total_str, " km (", s1, " ", disp$per_str[1],
      ", ", s2, " ", disp$per_str[2], ")"
    )
  } else {
    detail <- vapply(seq_len(n_sports), function(i) {
      paste0(tolower(.sport_label_sv(per$sport[i])), " ", disp$per_str[i])
    }, character(1))
    paste0(
      disp$total_str, " km över ", n_sports, " sporter (",
      paste(detail, collapse = ", "), ")"
    )
  }

  delta_part <- ""
  if (!is.null(previous)) {
    prev_week_num <- .iso_week_number(previous$iso_week)
    prev_label <- if (is.null(prev_week_num)) {
      "veckan innan"
    } else {
      paste("vecka", prev_week_num)
    }

    prev_trimp <- previous$total_trimp
    cur_trimp <- weekly$total_trimp
    have_trimp <- !is.null(prev_trimp) && !is.null(cur_trimp) &&
      is.finite(prev_trimp) && is.finite(cur_trimp) &&
      prev_trimp > 0

    if (have_trimp) {
      pct <- (cur_trimp - prev_trimp) / prev_trimp * 100
      if (abs(pct) >= 5) {
        delta_part <- sprintf(
          " Belastningen var %d %% %s \u00e4n %s.",
          round(abs(pct)), if (pct > 0) "h\u00f6gre" else "l\u00e4gre", prev_label
        )
      } else {
        delta_part <- paste0(" Samma belastning som ", prev_label, ".")
      }
    } else if (!is.null(previous$total_km) &&
      is.finite(previous$total_km)) {
      # Compute the delta off the displayed totals so a week that
      # shows as "20 km" doesn't read as "-1.4 km mot v.X" because
      # raw totals (19 vs 20.4) say something different from what
      # the parts add up to. Round to the display precision before
      # the threshold check — `disp$total_num` comes from sums of
      # 0.1-rounded values, so naive double arithmetic can land
      # `0.5` as `0.4999...` and miss the "≥ 0.5" cutoff.
      prev_disp <- .weekly_recap_display(previous)
      diff_km <- round(disp$total_num - prev_disp$total_num, 1)
      if (abs(diff_km) >= 0.5) {
        delta_part <- sprintf(
          " Det var %s km %s \u00e4n %s.", .fmt_km(abs(diff_km)),
          if (diff_km > 0) "mer" else "mindre", prev_label
        )
      } else {
        delta_part <- paste0(" Lika l\u00e5ngt som ", prev_label, ".")
      }
    }
  }

  paste0(prefix, ": ", body, ".", delta_part)
}

# The weekly recap, then without the split by sport, then the total alone.
.weekly_wordings <- function(line) {
  if (is.null(line)) {
    return(NULL)
  }
  total <- sub("( över [0-9]+ sporter)? \\([^)]*\\)", "", line)
  unique(c(line, total, sub("(km[^.]*\\.).*$", "\\1", total)))
}

# Monday morning gets the weekly recap of the week that just ended.
# Other days return NULL so we don't spam — Sunday's partial-week recap
# was dropped because the same number changes again on Monday once the
# Sunday session lands, which read as confusing rather than useful.
#
# `hr_max` / `hr_rest` are threaded into compute_trimp so the recap's
# load delta stays on the same HR scale as readiness's TSB when the
# caller passes explicit overrides — otherwise the two lines in the
# same Monday push could disagree about how the week's load looked.
.weekly_line_for_date <- function(summaries, on_date,
                                  notify_sport = TRUE,
                                  hr_max = NULL, hr_rest = NULL,
                                  health_daily = NULL) {
  if (!isTRUE(notify_sport)) {
    return(NULL)
  }
  wday <- as.POSIXlt(as.Date(on_date))$wday # 0=Sun, 1=Mon ... 6=Sat
  if (wday != 1L) {
    return(NULL)
  }
  # compute_trimp() drives the load delta but errors on NULL summaries
  # or a stub data.frame without the expected columns (which
  # my_dbs_load() can return on a fresh cache). Treat that as "no
  # TRIMP available" and fall through to the km-delta branch — but
  # only for that explicit absence; any *other* compute_trimp failure
  # surfaces so we don't hide bugs in the notification path.
  # health_daily is optional; when present, daily steps/distance fold
  # into TRIMP so the weekly load delta reflects vardagsrörelse, not
  # just logged workouts.
  required_cols <- c("sessionStart", "avgHeartRateMoving", "durationMoving")
  daily_trimp <- if (is.null(summaries) || !is.data.frame(summaries) ||
    nrow(summaries) == 0 ||
    !all(required_cols %in% names(summaries))) {
    NULL
  } else {
    compute_trimp(summaries,
      hr_max = hr_max, hr_rest = hr_rest,
      health_daily = health_daily
    )
  }
  last <- .weekly_sport_aggregate(summaries, on_date,
    week_offset = -1L,
    daily_trimp = daily_trimp
  )
  prev <- .weekly_sport_aggregate(summaries, on_date,
    week_offset = -2L,
    daily_trimp = daily_trimp
  )
  .format_weekly_summary_line(last, prev, prefix = "Förra veckan")
}

# Read the opt-out env var once; defaults to "on" for any value other
# than the explicit "false"/"0"/"no" set.
.notify_sport_enabled <- function() {
  v <- tolower(Sys.getenv("TRANING_NOTIFY_SPORT", unset = "true"))
  !v %in% c("false", "0", "no", "off")
}

# How much of the readiness verdict is actually backed by data?
#
# compute_readiness() grades every day as full / partial / minimal from
# the number of components present (R/readiness.R:312), but a verdict
# built on one component used to be presented with exactly the same
# confidence as one built on five. This is the single place that turns
# that grade into words, so the notifications, get_form and the dashboard
# cannot drift into two readings of the same field.
#
# Returns:
#   quality      the grade, or NA when unknown
#   missing      Swedish names of the absent headline components
#   suffix       parenthetical naming what is missing, else ""
#   unjudged     the sentence that replaces the verdict at minimal, else
#                NULL — a minimal basis is too thin for a colour or a
#                score, let alone advice (compute_readiness() withholds both)
.readiness_quality_note <- function(kvalitet, comps) {
  # A component can be absent either as NA (measured, no value) or by
  # not being in the list at all — callers that inject a readiness list
  # in tests pass components = list(). is.na(NULL) is logical(0), which
  # would abort an if-clause, so normalise both to "absent".
  absent <- function(x) is.null(x) || length(x) == 0L || is.na(x)

  missing <- character()
  if (absent(comps$hrv$value)) missing <- c(missing, "HRV")
  if (absent(comps$sleep$value)) missing <- c(missing, "sömn")
  if (absent(comps$rhr$value)) missing <- c(missing, "vilopuls")

  # The grade itself is internal; only the missing names reach the reader.
  suffix <- ""
  if (isTRUE(kvalitet %in% c("partial", "minimal")) && length(missing) > 0) {
    suffix <- paste0(" (", paste(missing, collapse = "/"), " saknas än)")
  }

  unjudged <- if (isTRUE(kvalitet == "minimal")) {
    if (length(missing) > 0) {
      sprintf(
        "Dagsformen kan inte bedömas än eftersom %s saknas.",
        paste(missing, collapse = "/")
      )
    } else {
      "Dagsformen kan inte bedömas än, underlaget är för tunt."
    }
  }

  list(
    quality  = kvalitet,
    missing  = missing,
    suffix   = suffix,
    unjudged = unjudged
  )
}

#' Generate state-based health insight notification
#'
#' Produces Swedish prose describing today's readiness state and the components
#' driving it (good or bad). Output is suitable for a morning notification.
#'
#' @param data A traning_data bundle (or, via the legacy shim, a bare
#'   summaries data.frame with \code{health_daily = ...} folded in).
#' @param hr_max,hr_rest Optional overrides for HRmax / HRrest.
#' @param on_date Date to render (default = latest in health_daily).
#' @param max_chars Length limit of \code{prosa}. Sentences are left out by
#'   priority to keep it (docs/dev/notify-stance.md); \code{Inf} keeps all.
#' @return A list with elements: \code{prosa} (character, possibly ""),
#'   \code{datum} (Date), \code{status} (character), \code{score} (numeric),
#'   \code{kvalitet} (character), \code{components} (named list of per-metric
#'   value/delta/flag/score), \code{components_present} (named logical for
#'   notify-state tracking).
#' @export
health_insight_readiness <- function(data, hr_max = NULL, hr_rest = NULL,
                                     on_date = NULL,
                                     max_chars = .NOTIFY_MAX_CHARS) {
  td <- .as_traning_data(data)
  summaries <- td@summaries
  health_daily <- td@health_daily
  ctx <- .readiness_for_insight(
    health_daily, summaries, on_date,
    hr_max, hr_rest
  )
  if (is.null(ctx)) {
    # No readiness verdict is computable — but the alcohol account needs
    # none. A morning where the watch uploaded nothing is exactly the
    # morning where "you logged six drinks last night and here is what
    # they cost" is still true, and dropping it there would quietly undo
    # the decision that the energy line follows every logged evening.
    fallback_date <- if (is.null(on_date)) {
      if (!is.null(health_daily) && nrow(health_daily) > 0) {
        max(as.Date(health_daily$date), na.rm = TRUE)
      } else {
        NA
      }
    } else {
      as.Date(on_date)
    }
    alcohol_only <- if (!is.na(fallback_date)) {
      .alcohol_notification_lines(health_daily, summaries, fallback_date)
    } else {
      character()
    }
    return(list(
      prosa = .fit_notification(
        .alcohol_parts(alcohol_only), max_chars
      ),
      datum = if (length(alcohol_only) > 0) fallback_date else NA,
      status = NA_character_,
      score = NA_real_, kvalitet = NA_character_,
      components = list(), components_present = list()
    ))
  }
  row <- ctx$row
  comps <- .readiness_component_summary(ctx)

  status <- row$readiness_status
  score <- if (is.finite(row$readiness_score)) round(row$readiness_score, 0) else NA_real_
  kvalitet <- row$data_quality

  # Header \u2014 "Dagsform <ball> <Status> <score>." (date is implicit; the
  # iPhone push carries its own timestamp). Coloured ball matches the
  # Status word so the state is readable at a glance.
  ball <- switch(status %||% "",
    "Gr\u00f6n" = "\U0001F7E2",
    "Gul" = "\U0001F7E1",
    "R\u00f6d" = "\U0001F534",
    ""
  )
  quality <- .readiness_quality_note(kvalitet, comps)
  if (!is.null(quality$unjudged)) {
    header <- quality$unjudged
  } else if (!is.na(status) && !is.na(score)) {
    header <- paste0(
      "Dagsform ", if (nzchar(ball)) paste0(ball, " ") else "",
      status, " ", score, quality$suffix, "."
    )
  } else {
    # No score computable; degrade gracefully
    header <- "Dagsformen kan inte bed\u00f6mas, underlaget \u00e4r f\u00f6r tunt."
  }

  full <- .form_lines(comps)
  brief <- .form_lines(comps, brief = TRUE)
  # Priority order: docs/dev/notify-stance.md, "Längd".
  parts <- list(
    .part(1, header),
    .part(2, unname(full["down"]), unname(brief["down"])),
    .part(7, unname(full["ok"]), unname(brief["ok"]), .ok_names_line(comps))
  )

  # Sport-aware additions: last-24h activity + Monday weekly recap.
  # Both are silent when there's nothing useful to say, and opt-out
  # with TRANING_NOTIFY_SPORT=false.
  if (.notify_sport_enabled()) {
    parts <- c(parts, list(
      .part(8, .format_recent_activity_line(
        .recent_sport_activity(summaries, row$date)
      )),
      .part(4, .weekly_wordings(.weekly_line_for_date(summaries, row$date,
        notify_sport = TRUE,
        hr_max = hr_max,
        hr_rest = hr_rest,
        health_daily = health_daily
      )))
    ))
  }

  # Smart insight: at most one prioritized trend line (streak / ACWR).
  # Opt-out: TRANING_NOTIFY_CONTEXT=false.
  if (.notify_context_enabled()) {
    parts <- c(parts, list(.part(6, .insight_context_line(
      summaries, health_daily, row$date,
      load_flag = isTRUE(comps$load$flag)
    ))))
  }

  # Alcohol lines are ADDITIVE, not candidates for the single slot above:
  # an energy figure is due after every logged evening, and as a
  # candidate it would fall silent whenever a training-state line had
  # something to say. They also sit outside the context opt-out and
  # carry their own, since silencing the streak and ACWR lines is a
  # different decision from silencing the energy account. Both are
  # silent on a dry night, so this cannot turn into a daily fixture.
  parts <- c(parts, .alcohol_parts(.alcohol_notification_lines(
    health_daily, summaries,
    row$date,
    status = status
  )))

  prosa <- .fit_notification(parts, max_chars)

  components_present <- list(
    hrv        = !is.na(comps$hrv$value),
    sleep      = !is.na(comps$sleep$value),
    rhr        = !is.na(comps$rhr$value),
    load       = !is.na(comps$load$value),
    wrist_temp = !is.null(comps$wrist_temp) && !is.na(comps$wrist_temp$value)
  )

  list(
    prosa              = prosa,
    datum              = row$date,
    status             = status,
    score              = score,
    kvalitet           = kvalitet,
    components         = comps,
    components_present = components_present
  )
}

# Tier-1 metric thresholds for afternoon update notifications. Delta is
# computed against the 7d rolling mean; abs(delta) >= threshold triggers.
.tier1_update_thresholds <- list(
  vo2_max                          = 0.5,
  apple_sleeping_wrist_temperature = 0.4,
  respiratory_rate                 = 2,
  blood_oxygen_saturation          = 2
)

# "label value unit" for a component that arrived late, or NULL.
.rerender_part <- function(k, c, brief = FALSE) {
  spec <- .readiness_components[[k]]
  if (is.null(c) || is.na(c$value) || is.null(spec)) {
    return(NULL)
  }
  # What pulls the form down is worded as in the morning.
  if (k == "load" || isTRUE(c$flag)) {
    return(.render_component(k, c, .component_kind(c), brief = brief))
  }
  unit_str <- if (nzchar(spec$unit)) paste0(" ", spec$unit) else ""
  paste0(
    spec$label_ok, " ", fmt_dec_sv(c$value, digits = spec$digits), unit_str
  )
}

# Trigger 1 for health_insight_update(): a partial morning gained a
# component. Returns the re-render prose (and transition phrase) or NULL.
.readiness_rerender_prose <- function(current, prev_state) {
  prev_present <- prev_state$morning_components %||% list()
  new_keys <- character()
  for (k in names(current$components_present)) {
    now <- isTRUE(current$components_present[[k]])
    then <- isTRUE(prev_present[[k]])
    if (now && !then) new_keys <- c(new_keys, k)
  }
  if (length(new_keys) == 0) {
    return(NULL)
  }

  added <- function(brief) {
    text <- unlist(lapply(new_keys, function(k) {
      .rerender_part(k, current$components[[k]], brief = brief)
    }))
    if (length(text) > 0) {
      paste0("Nytt sedan i morse: ", paste(text, collapse = ", "), ".")
    }
  }

  verdict <- "Dagsform uppdaterad."
  prev_status <- prev_state$morning_status
  prev_score <- prev_state$morning_score
  if (!is.na(current$status)) {
    now <- paste(current$status, current$score)
    changed <- length(prev_status) == 1 && !is.na(prev_status) &&
      (prev_status != current$status ||
        (length(prev_score) == 1 && !is.na(prev_score) &&
          abs(prev_score - current$score) >= 5))
    verdict <- if (changed) {
      sprintf(
        "Dagsform uppdaterad från %s %s till %s.",
        prev_status, prev_score, now
      )
    } else {
      # Also the day's first verdict, after a morning that could not be judged.
      sprintf("Dagsform uppdaterad: %s.", now)
    }
  }
  .fit_notification(list(
    .part(1, verdict),
    .part(2, added(FALSE), added(TRUE))
  ))
}

# Trigger 2 for health_insight_update(): an unreported tier-1 metric with
# a material delta vs its 7d mean. Returns list(prosa, metric) or NULL.
.readiness_tier1_update <- function(current, health_daily, already_sent) {
  for (m in names(.tier1_update_thresholds)) {
    if (m %in% already_sent) next
    today <- health_daily |>
      dplyr::filter(metric == m, date == current$datum) |>
      dplyr::pull(value)
    if (length(today) == 0 || all(is.na(today))) next
    val <- mean(today, na.rm = TRUE)
    hist <- health_daily |>
      dplyr::filter(
        metric == m,
        date >= current$datum - 7, date < current$datum
      ) |>
      dplyr::pull(value)
    if (length(hist) < 2) next
    avg7d <- mean(hist, na.rm = TRUE)
    delta <- val - avg7d
    if (!is.finite(delta) || abs(delta) < .tier1_update_thresholds[[m]]) next

    label <- if (m %in% names(.metric_labels)) .metric_labels[[m]] else m
    unit <- if (m %in% names(.metric_units)) .metric_units[[m]] else ""
    unit_str <- if (nzchar(unit)) paste0(" ", unit) else ""
    sign_str <- if (delta > 0) "+" else ""
    return(list(
      prosa = paste0(
        toupper(substr(label, 1, 1)), substr(label, 2, nchar(label)),
        " ", fmt_dec_sv(val, trim_zero = TRUE), unit_str,
        ", ", sign_str, fmt_dec_sv(delta, trim_zero = TRUE),
        " mot veckosnittet."
      ),
      metric = m
    ))
  }
  NULL
}

#' Determine whether a follow-up notification is warranted
#'
#' Compares today's readiness state against \code{prev_state} (the morning
#' notification snapshot from \code{.notify_state.json}) and decides whether
#' something has materially changed.
#'
#' Triggers (in order):
#' \enumerate{
#'   \item Morning was partial/minimal AND a previously missing component is
#'         now present → re-render today's state.
#'   \item A tier-1 metric (VO2max, wrist temp, respiratory rate, SpO2) has a
#'         new value not yet reported, with abs(delta vs 7d-mean) above
#'         threshold.
#' }
#'
#' Empty string = no notification.
#'
#' @param data A traning_data bundle (or, via the legacy shim, a bare
#'   summaries data.frame with \code{health_daily = ...} folded in).
#' @param prev_state List parsed from \code{.notify_state.json} (or NULL).
#' @param hr_max,hr_rest Optional overrides.
#' @param on_date Date to evaluate (default = latest).
#' @return List with \code{prosa} (character, possibly ""),
#'   \code{trigger} (character: "rerender" / "tier1" / ""),
#'   plus the same fields as \code{health_insight_readiness} when re-rendering.
#' @export
health_insight_update <- function(data, prev_state,
                                  hr_max = NULL, hr_rest = NULL,
                                  on_date = NULL) {
  td <- .as_traning_data(data)
  health_daily <- td@health_daily
  empty <- list(
    prosa = "", trigger = "", datum = NA, status = NA_character_,
    score = NA_real_, kvalitet = NA_character_,
    components = list(), components_present = list(),
    tier1_metric = NA_character_
  )

  if (is.null(prev_state) || is.null(prev_state$date)) {
    return(empty)
  }
  current <- health_insight_readiness(td, hr_max, hr_rest, on_date)
  if (is.na(current$datum)) {
    return(empty)
  }

  prev_date <- as.Date(prev_state$date)
  if (current$datum != prev_date) {
    return(empty)
  } # different day → caller handles

  # While the form cannot be judged no update is sent, whatever the trigger.
  if (isTRUE(current$kvalitet == "minimal")) {
    empty$datum <- current$datum
    return(empty)
  }

  # --- Trigger 1: re-render after partial morning -------------------------
  was_partial <- isTRUE(prev_state$morning_kvalitet %in% c("partial", "minimal"))
  if (was_partial) {
    prosa <- .readiness_rerender_prose(current, prev_state)
    if (!is.null(prosa)) {
      out <- current
      out$prosa <- prosa
      out$trigger <- "rerender"
      out$tier1_metric <- NA_character_
      return(out)
    }
  }

  # --- Trigger 2: tier-1 metric not yet reported --------------------------
  update <- .readiness_tier1_update(
    current, health_daily,
    prev_state$afternoon_updates_sent %||% character()
  )
  if (!is.null(update)) {
    out <- current
    out$prosa <- update$prosa
    out$trigger <- "tier1"
    out$tier1_metric <- update$metric
    return(out)
  }

  # Nothing to say
  empty$datum <- current$datum
  empty
}

#' Coalesce a parsed-JSON scalar field, falling through on length 0
#'
#' \code{\%||\%} (rlang) only falls through on \code{NULL}. Fields parsed
#' from HAE/log JSON can also come back as a length-0 vector — e.g. a
#' malformed \code{"source": []} — rather than being absent entirely. A
#' length-0 value silently breaks downstream \code{tibble::tibble()}
#' construction (size-mismatch error) and vector-index assignment
#' (\code{vec[i] <- character(0)} errors with "replacement has length
#' zero"), so those call sites need this stricter fallback instead of
#' the plain NULL-coalescing operator. Accepts multiple candidates,
#' tried in order, with the last argument as the unconditional default.
#'
#' @param ... Candidate values, last one is the default (used
#'   unconditionally if none of the preceding candidates are usable).
#' @return The first candidate that is non-NULL and has length > 0, or
#'   the final (default) argument.
#' @keywords internal
.coalesce_scalar <- function(...) {
  args <- list(...)
  n <- length(args)
  for (x in args[-n]) {
    if (!is.null(x) && length(x) > 0) {
      return(x)
    }
  }
  args[[n]]
}


# --- Vayu data-inspection helpers --------------------------------------------

#' Recent data dump for the last N hours
#'
#' Returns all health metrics and Garmin sessions in the recent window,
#' plus the last push entries from \code{notifications.jsonl}. Designed for
#' the Vayu MCP \code{get_recent_data} tool — gives the model a structured
#' snapshot of what we know right now.
#'
#' @param data A traning_data bundle (or, via the legacy shim, a bare
#'   summaries data.frame with \code{health_daily = ...} folded in).
#' @param hours Window size in hours (default 24).
#' @return A list with: \code{since}, \code{until}, \code{metrics} (named list,
#'   one entry per metric with date/value points), \code{sessions} (data
#'   frame), \code{last_pushes} (data frame from notifications.jsonl, may be
#'   empty).
#' @export
recent_data_dump <- function(data, hours = 24) {
  td <- .as_traning_data(data)
  summaries <- td@summaries
  health_daily <- td@health_daily
  now <- Sys.time()
  cutoff_ts <- now - hours * 3600
  cutoff_date <- as.Date(cutoff_ts)

  # Health metrics — date-resolution only (not timestamped per row)
  recent_h <- health_daily |>
    dplyr::filter(date >= cutoff_date) |>
    dplyr::arrange(metric, date)
  metrics <- list()
  if (nrow(recent_h) > 0) {
    by_metric <- split(recent_h[, c("date", "value")], recent_h$metric)
    for (m in names(by_metric)) {
      df <- by_metric[[m]]
      metrics[[m]] <- list(
        date  = format(df$date, "%Y-%m-%d"),
        value = round(df$value, 3)
      )
    }
  }

  # Sessions — sessionStart is timestamped
  sess_cols <- c(
    "sessionStart", "sport", "duration", "distance",
    "avgPace", "avgHeartRate"
  )
  available <- intersect(sess_cols, names(summaries))
  sessions <- summaries
  if ("sessionStart" %in% names(sessions)) {
    sessions <- sessions[as.POSIXct(sessions$sessionStart) >= cutoff_ts, ,
      drop = FALSE
    ]
    if (length(available) > 0 && nrow(sessions) > 0) {
      sessions <- sessions[, available, drop = FALSE]
    }
  } else {
    sessions <- sessions[0, , drop = FALSE]
  }
  # difftime columns (e.g. duration, avgPace from trackeR) don't serialize
  # to JSON — coerce to numeric in their stored units.
  for (col in names(sessions)) {
    if (inherits(sessions[[col]], "difftime")) {
      sessions[[col]] <- as.numeric(sessions[[col]])
    }
  }

  # Last pushes — read from notifications.jsonl if present
  last_pushes <- .read_recent_pushes(cutoff_ts)

  list(
    since       = format(cutoff_ts, "%Y-%m-%dT%H:%M:%S"),
    until       = format(now, "%Y-%m-%dT%H:%M:%S"),
    hours       = hours,
    metrics     = metrics,
    sessions    = sessions,
    last_pushes = last_pushes
  )
}

#' Latest known value per metric
#'
#' Per-metric most recent value, with timestamp and age in hours. Sorted from
#' oldest to newest so any data-quality gaps surface at the top.
#'
#' @param data A traning_data bundle (or, via the legacy shim, a bare
#'   summaries data.frame with \code{health_daily = ...} folded in).
#' @return Tibble with columns metric, date, value, age_hours.
#' @export
latest_known_metrics <- function(data) {
  td <- .as_traning_data(data)
  health_daily <- td@health_daily
  if (nrow(health_daily) == 0) {
    return(tibble::tibble(
      metric = character(), date = as.Date(character()),
      value = numeric(), age_hours = numeric()
    ))
  }
  now <- Sys.time()
  health_daily |>
    dplyr::filter(!is.na(value)) |>
    dplyr::group_by(metric) |>
    dplyr::summarise(
      date = max(date),
      value = round(value[which.max(date)], 3),
      .groups = "drop"
    ) |>
    dplyr::mutate(
      age_hours = round(
        as.numeric(difftime(now, as.POSIXct(date), units = "hours")), 1
      )
    ) |>
    dplyr::arrange(date)
}

#' Read recent push events from notifications.jsonl
#' @keywords internal
.read_recent_pushes <- function(cutoff_ts) {
  data_dir <- Sys.getenv("TRANING_DATA", "")
  empty <- tibble::tibble(
    ts = character(), trigger = character(),
    title = character(), sent = logical()
  )
  if (data_dir == "") {
    return(empty)
  }
  log_path <- file.path(data_dir, "logs", "notifications.jsonl")
  if (!file.exists(log_path)) {
    return(empty)
  }
  lines <- tryCatch(readLines(log_path, warn = FALSE),
    error = function(e) character()
  )
  if (length(lines) == 0) {
    return(empty)
  }
  # Tail efficiently: only consider the last N lines, recent ones at end
  tail_lines <- utils::tail(lines, 200)
  parsed <- lapply(tail_lines, function(ln) {
    tryCatch(jsonlite::fromJSON(ln), error = function(e) NULL)
  })
  parsed <- parsed[!vapply(parsed, is.null, logical(1))]
  if (length(parsed) == 0) {
    return(empty)
  }
  df <- do.call(rbind, lapply(parsed, function(x) {
    data.frame(
      ts = .coalesce_scalar(x$ts, NA_character_),
      trigger = .coalesce_scalar(x$trigger, NA_character_),
      title = .coalesce_scalar(x$title, NA_character_),
      sent = isTRUE(x$sent),
      stringsAsFactors = FALSE
    )
  }))
  df <- df[!is.na(df$ts), , drop = FALSE]
  if (nrow(df) == 0) {
    return(empty)
  }
  df$ts_parsed <- as.POSIXct(df$ts, format = "%Y-%m-%dT%H:%M:%S")
  df <- df[!is.na(df$ts_parsed) & df$ts_parsed >= cutoff_ts, , drop = FALSE]
  df$ts_parsed <- NULL
  tibble::as_tibble(df)
}
