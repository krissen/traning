# Alcohol: import-time derivation, energy accounting, alcohol-free
# baseline and the Swedish prose lines that surface them.
#
# Why a module of its own, and why the derived values are computed at
# import rather than at query time:
#
#   * .parse_metric() truncates every sample timestamp to a date
#     (R/health_export.R). The clock time survives only in the canonical
#     JSON, so night attribution — a drink at 23:30 belongs to the night
#     that ends the following morning — is simply not computable from
#     health_daily.RData.
#   * Per-sample `source` survives only in canonical too. For a sum
#     metric, read_canonical_file() returns the precomputed daily total
#     tagged with the FIRST sample's source. dietary_energy is written by
#     DrinkControl today, but the day a food-logging app is added, the
#     cached daily value becomes food plus alcohol with no way to
#     separate them. Filtering on source has to happen while the samples
#     are still individually visible.
#
# Everything that is a parameter choice (baseline window, share window,
# grams per standard unit) stays at query time so tuning it does not
# require a reimport.

# --- Constants ---------------------------------------------------------------

# Grams of ethanol per DrinkControl "count", used ONLY as a fallback when
# the app wrote no energy sample for the night. The count is denominated
# by a setting inside someone else's app: DrinkControl offers 8, 10,
# 13.45 and 14 gram units by jurisdiction, and Sweden's 12 g standardglas
# is not among them. If that setting changes, every historical count
# silently changes meaning, which is why grams and not drinks is the
# quantity this module stores.
.alcohol_g_per_unit <- 10

# Grams of ethanol in one Swedish standardglas. Fixed by definition.
.alcohol_g_per_standardglas <- 12

# Energy density of ethanol, kcal per gram. EU regulation 1169/2011 and
# DrinkControl's own documentation both use 7, so the same constant runs
# in both directions: kcal to grams at import, grams to kcal in the
# fallback.
.alcohol_kcal_per_g <- 7

# How far grams-per-unit may drift from the expected setting before the
# night is flagged. grams / count recovers the app's unit setting for
# free, so a drift means either the setting changed or someone edited a
# per-drink calorie value. Either way the number is not what it claims.
.alcohol_unit_tolerance <- 0.15

# The only source whose dietary_energy samples are alcohol energy.
.alcohol_energy_source <- "DrinkControl"

# Half-width of the stretch around logged days where logging counts as
# active. Absent days are never counted as zero (DrinkControl writes an
# explicit zero for a dry day); the flag only bounds which nights the
# reports consider at all.
.alcohol_active_window_days <- 10L

#' Grams of ethanol per logged unit (configurable)
#'
#' @return Numeric scalar; \code{getOption("traning.alcohol_g_per_unit")}
#'   when set, otherwise 10.
#' @keywords internal
.alcohol_grams_per_unit <- function() {
  g <- getOption("traning.alcohol_g_per_unit", .alcohol_g_per_unit)
  if (!is.numeric(g) || length(g) != 1L || !is.finite(g) || g <= 0) {
    return(.alcohol_g_per_unit)
  }
  g
}

# --- Paths -------------------------------------------------------------------

#' Resolve the alcohol night-table cache path
#'
#' Lives beside health_daily.RData so a caller that redirects the health
#' cache (tests, an alternate data root) redirects this one too.
#'
#' @param health_cache_path Optional path to health_daily.RData.
#' @return Character path to alcohol_nights.RData.
#' @keywords internal
.alcohol_cache_path <- function(health_cache_path = NULL) {
  if (is.null(health_cache_path)) health_cache_path <- .hae_cache_path()
  file.path(dirname(health_cache_path), "alcohol_nights.RData")
}

#' Empty alcohol night table with the canonical column set
#' @keywords internal
.empty_alcohol_nights <- function() {
  tibble::tibble(
    date                     = as.Date(character()),
    alcohol_units            = numeric(),
    alcohol_night_units      = numeric(),
    alcohol_kcal             = numeric(),
    alcohol_grams            = numeric(),
    alcohol_grams_estimated  = logical(),
    alcohol_g_per_unit       = numeric(),
    alcohol_unit_mismatch    = logical(),
    alcohol_logging_active   = logical()
  )
}

# --- Night attribution -------------------------------------------------------

#' Morning date a day's drinking is attributed to
#'
#' Nights run noon to noon and are keyed by the morning that ends them,
#' so a Saturday evening lands on Sunday morning. Getting this backwards
#' would silently invert every comparison the module produces.
#'
#' Attribution is by calendar date, not by clock time, and deliberately
#' so. The timestamp on a canonical alcohol sample is when the drinks
#' were entered in DrinkControl, not when they were drunk: an evening
#' logged in one sitting arrives with every drink stamped at the same
#' second. Reading an hour off that timestamp would sort nights by when
#' the phone was picked up.
#'
#' @param date Date vector of the days drinks were logged for.
#' @return Date vector of the mornings they are attributed to.
#' @keywords internal
.alcohol_night_date <- function(date) {
  as.Date(date) + 1L
}

# --- Canonical readers -------------------------------------------------------

#' Read per-sample rows from a canonical metric directory
#'
#' Bypasses \code{read_canonical_file()} on purpose: that function
#' collapses a sum metric to one daily total and drops the clock time and
#' the per-sample source, both of which the alcohol derivation needs.
#'
#' The date comes from the canonical document, not from the samples: a
#' sample timestamp is a logging time, and a drink logged after midnight
#' would otherwise land on the wrong day.
#'
#' @param dir Path to \code{canonical/<metric>/}.
#' @return Tibble with \code{date} (Date), \code{qty}, \code{source},
#'   \code{units}. Empty tibble when the directory is absent or empty.
#' @keywords internal
.read_canonical_samples <- function(dir) {
  empty <- tibble::tibble(
    date = as.Date(character()), qty = numeric(),
    source = character(), units = character(), minute = character()
  )
  if (is.null(dir) || !dir.exists(dir)) {
    return(empty)
  }
  files <- list.files(dir, pattern = "\\.json$", full.names = TRUE)
  if (length(files) == 0) {
    return(empty)
  }

  rows <- lapply(files, function(f) {
    raw <- tryCatch(
      jsonlite::fromJSON(f, simplifyVector = FALSE),
      error = function(e) {
        # Named, not silent. A truncated write here loses a whole day of
        # drinks, and a silent loss is one nobody ever finds. Matches the
        # treatment in read_canonical_file() (R/health_export.R).
        warning("Kunde inte l\u00e4sa canonical-fil, hoppar \u00f6ver: ", f,
          " (", conditionMessage(e), ")",
          call. = FALSE
        )
        NULL
      }
    )
    if (is.null(raw) || length(raw$samples) == 0) {
      return(NULL)
    }
    units <- .coalesce_scalar(raw$units, NA_character_)
    doc_date <- suppressWarnings(as.Date(
      as.character(.coalesce_scalar(raw$date, NA_character_))
    ))
    parts <- lapply(raw$samples, function(s) {
      qty <- suppressWarnings(as.numeric(.coalesce_scalar(s$qty, NA_real_)))
      d <- doc_date
      if (is.na(d)) {
        d <- suppressWarnings(as.Date(substr(
          as.character(.coalesce_scalar(s$date, NA_character_)), 1, 10
        )))
      }
      tibble::tibble(
        date   = d,
        qty    = qty,
        source = as.character(.coalesce_scalar(s$source, NA_character_)),
        units  = as.character(units),
        minute = .sample_minute(.coalesce_scalar(s$date, NA_character_))
      )
    })
    dplyr::bind_rows(parts)
  })
  out <- dplyr::bind_rows(rows)
  if (nrow(out) == 0) {
    return(empty)
  }
  out[!is.na(out$date) & !is.na(out$qty), , drop = FALSE]
}

#' Minute a canonical sample was stamped at
#'
#' "2026-10-07 20:00:00 +0200" becomes "2026-10-07 20:00". The offset is
#' dropped on purpose: both metrics compared through it come from the
#' same push, so they carry the same offset.
#'
#' @param x Sample timestamp string, or NA.
#' @return Character scalar, NA when the timestamp is absent or malformed.
#' @keywords internal
.sample_minute <- function(x) {
  x <- as.character(x)
  if (length(x) != 1L || is.na(x) ||
    !grepl("^\\d{4}-\\d{2}-\\d{2}[ T]\\d{2}:\\d{2}", x)) {
    return(NA_character_)
  }
  sub("T", " ", substr(x, 1, 16), fixed = TRUE)
}

#' Read the unit string a canonical metric is written in
#'
#' Takes the most recent file, since a device that switches units does so
#' going forward. Returns NA when the directory or the field is absent,
#' which callers treat as "unknown" rather than as any particular unit.
#'
#' @param canonical_dir Path to the canonical directory.
#' @param metric Metric name.
#' @return Character scalar, or NA_character_.
#' @keywords internal
.read_canonical_units <- function(canonical_dir, metric) {
  dir <- file.path(canonical_dir, metric)
  if (!dir.exists(dir)) {
    return(NA_character_)
  }
  files <- sort(list.files(dir, pattern = "\\.json$", full.names = TRUE))
  if (length(files) == 0) {
    return(NA_character_)
  }
  raw <- tryCatch(
    jsonlite::fromJSON(utils::tail(files, 1),
      simplifyVector = FALSE
    ),
    error = function(e) NULL
  )
  if (is.null(raw)) {
    return(NA_character_)
  }
  as.character(.coalesce_scalar(raw$units, NA_character_))
}

#' Convert an energy quantity to kcal
#'
#' HAE reports energy in kJ on this device, but the units field is
#' honoured rather than assumed: a device switched to kcal must not have
#' its numbers divided by 4.184 a second time.
#'
#' A missing or unrecognised unit is treated as kilojoules, explicitly
#' and by name rather than by falling off the end of a condition. That is
#' the canonical default: kJ is what every energy document on this device
#' declares, so a document that omits the field is far likelier to be an
#' incomplete write than a device that switched units without saying so.
#' The alternative, carrying NA through, would discard a real measurement
#' and force the count-based fallback to stand in for it, labelled
#' "(beräknat)" when the app had in fact recorded the energy.
#'
#' Whichever way it went, the one outcome to avoid is a silent zero:
#' \code{sum(na.rm = TRUE)} downstream would turn an NA night into 0 kcal,
#' which reads as a night that cost nothing and would flip the estimated
#' flag and the gram figure with it. Neither branch here can produce one.
#'
#' @param qty Numeric vector.
#' @param units Character vector of unit strings. NA means unknown.
#' @return Numeric vector of kcal.
#' @keywords internal
.energy_to_kcal <- function(qty, units) {
  u <- tolower(trimws(as.character(units)))
  # `units` is a scalar when it describes a whole metric and a vector
  # when it comes per sample; recycle explicitly rather than relying on
  # if_else's strict length rules.
  u <- rep_len(u, length(qty))
  is_kcal <- !is.na(u) & u %in% c("kcal", "cal", "kalorier")
  # The kJ branch takes both the declared kilojoules and the unknowns.
  dplyr::if_else(is_kcal, qty, qty / .kj_per_kcal)
}

#' Which dietary_energy samples are DrinkControl's alcohol energy
#'
#' A sample labelled DrinkControl qualifies. Since Health Auto Export
#' 10.0.4 (late September 2026) minute-aggregated pushes carry an empty
#' source for every metric (Lybron/health-auto-export#78), so the label
#' alone would drop every new night to the count-based fallback. An
#' unlabelled sample therefore also qualifies when an alcohol_consumption
#' sample sits in the same minute of the same canonical day: DrinkControl writes the drink and its
#' energy together, a food logger writes no drink at all. Without minute
#' information an unlabelled sample is left out, as before.
#'
#' @param energy Tibble of dietary_energy samples.
#' @param samples Tibble of alcohol_consumption samples.
#' @return Logical vector along \code{energy}.
#' @keywords internal
.is_alcohol_energy <- function(energy, samples) {
  labelled <- !is.na(energy$source) & energy$source == .alcohol_energy_source
  if (!"minute" %in% names(energy) || !"minute" %in% names(samples)) {
    return(labelled)
  }
  unlabelled <- is.na(energy$source) | !nzchar(energy$source)
  # Keyed on the canonical date as well as the minute: a back-dated
  # drink sits in its own day's document but carries the minute it was
  # entered, and must not vouch for energy filed under another day.
  key <- function(d) paste(as.character(as.Date(d$date)), d$minute)
  # An explicit zero is a dry-day marker, not a drink: it has no energy
  # to vouch for.
  drinks <- !is.na(samples$minute) & !is.na(samples$qty) & samples$qty > 0
  drink_keys <- unique(key(samples)[drinks])
  matched <- unlabelled & !is.na(energy$minute) & key(energy) %in% drink_keys
  labelled | matched
}

# --- Night table -------------------------------------------------------------

#' Build the per-night alcohol table
#'
#' One row per calendar date over the span the logging covers. The date
#' is the morning a night is attributed to, so
#' \code{alcohol_night_units} on 2026-09-06 counts the drinks logged on
#' the 5th.
#'
#' \code{alcohol_units} is the plain calendar-day total, kept because it
#' is what any per-day metric view (report_metric, dashboard, MCP) will show
#' and the two must not silently disagree.
#'
#' Grams of ethanol, not drinks, is the quantity this table is built
#' around. A "drink" is denominated by a setting inside DrinkControl, and
#' if that setting changes every historical count silently changes
#' meaning. Grams come from the app's own energy figure divided by
#' 7 kcal/g, which is exact and independent of the setting, and dividing
#' grams by the count recovers the setting itself as a free integrity
#' check.
#'
#' @param samples Tibble of alcohol_consumption samples
#'   (\code{date}, \code{qty}, \code{source}, \code{units}).
#' @param energy Tibble of dietary_energy samples, same shape. Filtered
#'   to \code{.alcohol_energy_source} inside this function.
#' @param active_window_days Half-width, in days, of the window in which
#'   logging counts as active. An absent sample is never read as zero.
#' @param today Upper bound for the table, defaulting to the current
#'   date. The active window extends ten days past the last sample, which
#'   would otherwise manufacture future mornings carrying zero drinks and
#'   a logging-active flag — and a report claiming seven alcohol-free
#'   days in a week that has not happened is a statement about the
#'   future, not an absence of data. Exposed as an argument so tests can
#'   pin a date.
#' @return Tibble; see \code{.empty_alcohol_nights()} for the columns.
#' @export
build_alcohol_nights <- function(samples, energy = NULL,
                                 active_window_days = .alcohol_active_window_days,
                                 today = Sys.Date()) {
  if (is.null(samples) || nrow(samples) == 0) {
    return(.empty_alcohol_nights())
  }
  samples <- samples[!is.na(samples$date) & !is.na(samples$qty), , drop = FALSE]
  if (nrow(samples) == 0) {
    return(.empty_alcohol_nights())
  }
  samples$date <- as.Date(samples$date)

  sample_dates <- sort(unique(samples$date))
  # The morning after the last logged day always belongs in the table
  # even when it is tomorrow: that row carries real drinks. Everything
  # past it is padding, and padding beyond today would be a claim about
  # days that have not happened.
  last_real <- max(sample_dates) + 1L
  spine_end <- max(sample_dates) + active_window_days + 1L
  if (!is.null(today) && !is.na(today)) {
    spine_end <- max(min(spine_end, as.Date(today)), last_real)
  }
  # The table starts at the first sample, not ten days before it. The
  # active window is symmetric, which is the right rule INSIDE the
  # record: a gap with logging on both sides really is evidence that
  # logging was happening. Before the first sample there is no such
  # evidence by construction, the app was not installed, and those days
  # are the unknowable case rather than dry nights. Left unclamped they
  # fed straight into the alcohol-free baseline, where up to ten
  # pre-install nights could make up most of its fourteen.
  first_date <- min(sample_dates)
  if (spine_end < first_date) {
    return(.empty_alcohol_nights())
  }
  spine <- tibble::tibble(date = seq(first_date, spine_end, by = "day"))

  by_day <- samples |>
    dplyr::group_by(.data$date) |>
    dplyr::summarise(
      alcohol_units = sum(.data$qty, na.rm = TRUE),
      .groups = "drop"
    )

  by_night <- by_day
  by_night$date <- .alcohol_night_date(by_night$date)
  names(by_night)[names(by_night) == "alcohol_units"] <- "alcohol_night_units"

  # Energy: DrinkControl's own arithmetic on its own unit definition, so
  # it cannot drift out of step with the count the way a constant on this
  # side would the moment the app's standard-drink setting changes.
  kcal_by_night <- NULL
  if (!is.null(energy) && nrow(energy) > 0) {
    e <- energy[!is.na(energy$date) & !is.na(energy$qty), , drop = FALSE]
    e <- e[.is_alcohol_energy(e, samples), , drop = FALSE]
    if (nrow(e) > 0) {
      e$date <- .alcohol_night_date(as.Date(e$date))
      e$kcal <- .energy_to_kcal(e$qty, e$units)
      kcal_by_night <- e |>
        dplyr::group_by(.data$date) |>
        dplyr::summarise(
          alcohol_kcal = sum(.data$kcal, na.rm = TRUE),
          .groups = "drop"
        )
    }
  }

  out <- spine |>
    dplyr::left_join(by_day, by = "date") |>
    dplyr::left_join(by_night, by = "date")
  if (!is.null(kcal_by_night)) {
    out <- dplyr::left_join(out, kcal_by_night, by = "date")
  } else {
    out$alcohol_kcal <- NA_real_
  }

  # The logging-active flag marks the stretch where logging demonstrably
  # happens. Absence of a sample is NOT read as zero drinks even inside
  # it: DrinkControl writes an explicit zero for every day marked dry,
  # so a day without a sample is a gap in the data (a push that never
  # came, a day not yet entered), and filling it would turn a sync gap
  # into a claimed alcohol-free evening. That happened for 2026-09-13..19
  # before those days were backfilled. Explicit zeros count; gaps stay NA.
  sample_days <- as.numeric(sample_dates)
  active <- vapply(as.numeric(out$date), function(d) {
    any(abs(sample_days - d) <= active_window_days)
  }, logical(1))
  out$alcohol_logging_active <- active

  # A dry night has no energy to report, and 0 kcal is the honest value
  # there; a night with drinks but no app energy stays NA so the gram
  # figure can be flagged as computed rather than measured.
  dry <- !is.na(out$alcohol_night_units) & out$alcohol_night_units == 0
  out$alcohol_kcal <- dplyr::if_else(dry & is.na(out$alcohol_kcal), 0,
    out$alcohol_kcal
  )

  units <- out$alcohol_night_units
  kcal <- out$alcohol_kcal
  from_energy <- !is.na(kcal) & kcal > 0
  out$alcohol_grams <- dplyr::if_else(from_energy, kcal / .alcohol_kcal_per_g,
    NA_real_
  )
  # Fallback: no energy sample for a night that had drinks. The constant
  # is the app's documented default unit, and the result is flagged so no
  # caller can present it as the app's own figure.
  fallback <- !from_energy & !is.na(units) & units > 0
  out$alcohol_grams[fallback] <- units[fallback] * .alcohol_grams_per_unit()
  out$alcohol_grams[dry] <- 0
  out$alcohol_grams_estimated <- fallback

  # grams / count recovers the app's unit setting. Deviation is recorded
  # rather than swallowed: it means the setting changed, or a per-drink
  # calorie value was edited, and in both cases the numbers downstream
  # are not what they claim to be.
  out$alcohol_g_per_unit <- dplyr::if_else(
    !is.na(units) & units > 0 & !is.na(out$alcohol_grams),
    out$alcohol_grams / units, NA_real_
  )
  expected <- .alcohol_grams_per_unit()
  out$alcohol_unit_mismatch <- !is.na(out$alcohol_g_per_unit) &
    !out$alcohol_grams_estimated &
    abs(out$alcohol_g_per_unit - expected) / expected > .alcohol_unit_tolerance

  out |>
    dplyr::select(
      "date", "alcohol_units", "alcohol_night_units",
      "alcohol_kcal", "alcohol_grams", "alcohol_grams_estimated",
      "alcohol_g_per_unit", "alcohol_unit_mismatch",
      "alcohol_logging_active"
    ) |>
    dplyr::arrange(.data$date)
}

# --- Cache I/O ---------------------------------------------------------------

#' Load the cached alcohol night table
#'
#' @param cache_path Path to alcohol_nights.RData. Defaults to the file
#'   beside the health cache.
#' @return Tibble; empty (with the right columns) when no cache exists or
#'   TRANING_DATA is unset.
#' @export
load_alcohol_data <- function(cache_path = NULL) {
  if (is.null(cache_path)) {
    cache_path <- tryCatch(.alcohol_cache_path(), error = function(e) NULL)
  }
  if (is.null(cache_path) || !file.exists(cache_path)) {
    return(.empty_alcohol_nights())
  }
  alcohol_nights <- NULL
  loaded <- tryCatch(
    {
      load(cache_path)
      alcohol_nights
    },
    error = function(e) NULL
  )
  if (is.null(loaded) || !is.data.frame(loaded)) {
    return(.empty_alcohol_nights())
  }
  tibble::as_tibble(loaded)
}

#' Save the alcohol night table to cache
#'
#' @param alcohol_nights Tibble from \code{build_alcohol_nights()}.
#' @param cache_path Path to alcohol_nights.RData.
#' @return The path, invisibly.
#' @export
save_alcohol_data <- function(alcohol_nights, cache_path = NULL) {
  if (is.null(cache_path)) cache_path <- .alcohol_cache_path()
  cache_dir <- dirname(cache_path)
  if (!dir.exists(cache_dir)) dir.create(cache_dir, recursive = TRUE)
  save_atomic(alcohol_nights, file = cache_path)
}

#' Rebuild the alcohol night table from canonical files
#'
#' Reads \code{canonical/alcohol_consumption/} and
#' \code{canonical/dietary_energy/} directly, so it sees the clock times
#' and per-sample sources that the health cache has thrown away.
#' Rebuilding is a full sweep rather than an incremental merge: the
#' derived values depend on neighbouring days (night attribution across
#' midnight, the logging-active window), so a partial update would leave
#' the table internally inconsistent.
#'
#' @param today Upper bound for the table; see
#'   \code{build_alcohol_nights()}.
#' @param save Logical, write the cache. Default TRUE.
#' @param cache_path Path to alcohol_nights.RData. Default: beside the
#'   health cache.
#' @param canonical_dir Path to the canonical directory. Default:
#'   \code{$TRANING_DATA/kristian/health_export/canonical}.
#' @param verbose Logical, print progress. Default TRUE.
#' @return The night table, invisibly.
#' @export
import_alcohol <- function(save = TRUE, cache_path = NULL,
                           canonical_dir = NULL, verbose = TRUE,
                           today = Sys.Date()) {
  if (is.null(canonical_dir)) {
    canonical_dir <- tryCatch(file.path(.hae_dir(), "canonical"),
      error = function(e) NULL
    )
  }
  if (is.null(canonical_dir) || !dir.exists(canonical_dir)) {
    if (verbose) cat("Ingen canonical-katalog, hoppar \u00f6ver alkoholimport\n")
    return(invisible(.empty_alcohol_nights()))
  }

  samples <- .read_canonical_samples(
    file.path(canonical_dir, "alcohol_consumption")
  )
  if (nrow(samples) == 0) {
    if (verbose) cat("Inga alkoholsamples i canonical/\n")
    return(invisible(.empty_alcohol_nights()))
  }
  energy <- .read_canonical_samples(file.path(canonical_dir, "dietary_energy"))

  nights <- build_alcohol_nights(samples, energy, today = today)
  # The unit strings for the expenditure metrics travel with the table.
  # health_daily drops the units field, so without this the denominator
  # is converted from kilojoules on faith: a device writing kcal would
  # put a 4500 kcal day at 1076 after conversion, inside the
  # plausibility band and silently wrong by a factor of four.
  # dietary_energy is recorded alongside the two expenditure metrics so
  # the unit behind the kcal column is inspectable after the fact. NA
  # here means the document omitted the field and kilojoules were
  # assumed; see .energy_to_kcal().
  attr(nights, "energy_units") <- c(
    active_energy = .read_canonical_units(canonical_dir, "active_energy"),
    basal_energy_burned = .read_canonical_units(
      canonical_dir,
      "basal_energy_burned"
    ),
    dietary_energy = .read_canonical_units(canonical_dir, "dietary_energy")
  )

  if (verbose) {
    logged <- sum(nights$alcohol_night_units > 0, na.rm = TRUE)
    cat(
      "Alkohol:", nrow(samples), "samples,", nrow(nights), "dygn,",
      logged, "n\u00e4tter med registrerad alkohol\n"
    )
  }
  # A unit-setting drift is never swallowed, whatever the verbosity: it
  # means every gram figure on those nights rests on a different
  # definition than the one this module assumes.
  mismatch <- nights[which(nights$alcohol_unit_mismatch), , drop = FALSE]
  if (nrow(mismatch) > 0) {
    message(sprintf(
      paste0(
        "Alkohol: %d natt(er) med avvikande gram per glas ",
        "(f\u00f6rv\u00e4ntat %s g, sett %s g). ",
        "Kontrollera DrinkControls glasinst\u00e4llning."
      ),
      nrow(mismatch), format(.alcohol_grams_per_unit()),
      paste(unique(round(mismatch$alcohol_g_per_unit, 1)), collapse = ", ")
    ))
  }
  if (save) {
    path <- if (is.null(cache_path)) .alcohol_cache_path() else cache_path
    save_alcohol_data(nights, path)
    if (verbose) cat("Sparad:", path, "\n")
  }
  invisible(nights)
}

#' Refresh the alcohol cache after a health import
#'
#' Failure here must never take the health import down with it: the
#' alcohol table is a derived convenience, health_daily.RData is not.
#'
#' @param health_cache_path Path to health_daily.RData, used to place the
#'   alcohol cache beside it.
#' @param verbose Logical.
#' @return TRUE when the table was rebuilt, FALSE otherwise.
#' @keywords internal
.refresh_alcohol_cache <- function(health_cache_path = NULL, verbose = FALSE) {
  res <- tryCatch(
    {
      import_alcohol(
        save = TRUE,
        cache_path = .alcohol_cache_path(health_cache_path),
        verbose = verbose
      )
      TRUE
    },
    error = function(e) {
      if (verbose) cat("Alkoholtabellen kunde inte byggas:", conditionMessage(e), "\n")
      FALSE
    }
  )
  isTRUE(res)
}

# --- Energy ------------------------------------------------------------------

# HAE writes every energy metric on this device in kilojoules — verified
# in the canonical files for active_energy, basal_energy_burned and
# dietary_energy. The units field does not survive into health_daily, so
# the conversion here is by assumption; the plausibility guard below is
# what catches a device that ever starts writing kcal.
.kj_per_kcal <- 4.184

#' Unit string for one expenditure metric, defaulting to kilojoules
#' @keywords internal
.metric_energy_unit <- function(energy_units, metric) {
  if (is.null(energy_units) || !metric %in% names(energy_units)) {
    return("kJ")
  }
  u <- energy_units[[metric]]
  if (is.null(u) || is.na(u) || !nzchar(u)) {
    return("kJ")
  }
  u
}

# A day's total expenditure has to land in this range to be usable as a
# denominator. Outside it the reading is wrong rather than unusual, and
# an implausible denominator produces a confidently wrong percentage.
.alcohol_tdee_plausible_kcal <- c(1000, 8000)

#' Total daily energy expenditure, in kcal
#'
#' Sum of active and basal energy from the Apple Watch. Basal energy is
#' modelled by Apple from age, sex, height and weight rather than
#' measured, which is why no user-facing text calls this a measurement.
#'
#' A day is only included when both halves are present: a day with
#' active energy but no basal figure is not a small expenditure day, it
#' is a partially worn watch, and averaging it in would drag the
#' denominator down.
#'
#' Days where a Garmin session was recorded but the watch reported
#' rest-level active energy are dropped from the pool entirely. On those
#' days the watch was not worn for the session, active energy
#' undercounts, and leaving them in drags every window that contains
#' them downwards. The coverage floors downstream then handle the case
#' where too many days drop out.
#'
#' @param health_daily Long health tibble.
#' @param summaries Optional session summaries. Without them no
#'   contamination check is possible and every day is kept.
#' @param energy_units Optional named character vector of unit strings
#'   for \code{active_energy} and \code{basal_energy_burned}, as
#'   recorded on the alcohol table at import. Unknown units are treated
#'   as kilojoules, which is what this device writes; the plausibility
#'   band is the backstop, and it is a leaky one in the middle of its
#'   range.
#' @return Tibble with \code{date} and \code{tdee_kcal}, ascending.
#' @keywords internal
.alcohol_daily_energy <- function(health_daily, summaries = NULL,
                                  energy_units = NULL) {
  empty <- tibble::tibble(date = as.Date(character()), tdee_kcal = numeric())
  if (is.null(health_daily) || !is.data.frame(health_daily) ||
    nrow(health_daily) == 0 ||
    !all(c("date", "metric", "value") %in% names(health_daily))) {
    return(empty)
  }
  e <- health_daily[
    health_daily$metric %in%
      c("active_energy", "basal_energy_burned"),
    c("date", "metric", "value"),
    drop = FALSE
  ]
  e <- e[!is.na(e$value), , drop = FALSE]
  if (nrow(e) == 0) {
    return(empty)
  }
  e$date <- as.Date(e$date)

  wide <- e |>
    dplyr::group_by(.data$date, .data$metric) |>
    dplyr::summarise(value = sum(.data$value, na.rm = TRUE), .groups = "drop") |>
    tidyr::pivot_wider(names_from = "metric", values_from = "value")
  if (!all(c("active_energy", "basal_energy_burned") %in% names(wide))) {
    return(empty)
  }
  out <- wide |>
    dplyr::filter(
      !is.na(.data$active_energy),
      !is.na(.data$basal_energy_burned)
    ) |>
    dplyr::transmute(
      date = .data$date,
      tdee_kcal = .energy_to_kcal(
        .data$active_energy,
        .metric_energy_unit(
          energy_units,
          "active_energy"
        )
      ) +
        .energy_to_kcal(
          .data$basal_energy_burned,
          .metric_energy_unit(
            energy_units,
            "basal_energy_burned"
          )
        )
    ) |>
    dplyr::filter(
      .data$tdee_kcal >= .alcohol_tdee_plausible_kcal[1],
      .data$tdee_kcal <= .alcohol_tdee_plausible_kcal[2]
    ) |>
    dplyr::arrange(.data$date)

  if (nrow(out) > 0) {
    bad <- .alcohol_energy_contaminated(summaries, health_daily, out$date)
    out <- out[!bad, , drop = FALSE]
  }
  out
}

#' Trailing mean of daily expenditure
#'
#' The daily share is reported against a 28-day mean rather than that
#' day's own expenditure. A single day is dominated by whether a long run
#' happened, so a share against today's total would swing wildly for a
#' constant number of drinks, and the swing would be about the running.
#'
#' @param energy Tibble from \code{.alcohol_daily_energy()}.
#' @param dates Date vector to evaluate at.
#' @param window_days Length of the trailing window. Default 28.
#' @param min_days Days that must be present in it. Default 20.
#' @return Numeric vector, NA where the window is too thin.
#' @keywords internal
.alcohol_tdee_baseline <- function(energy, dates, window_days = 28,
                                   min_days = 20) {
  if (is.null(energy) || nrow(energy) == 0) {
    return(rep(NA_real_, length(dates)))
  }
  ed <- as.numeric(energy$date)
  ev <- energy$tdee_kcal
  vapply(as.numeric(dates), function(d) {
    vals <- ev[ed <= d & ed > d - window_days]
    if (length(vals) < min_days) {
      return(NA_real_)
    }
    mean(vals, na.rm = TRUE)
  }, numeric(1))
}

#' Dates where a Garmin session exists but the watch recorded rest-level energy
#'
#' On those days the watch was not worn for the session, so active energy
#' undercounts. Used to drop the day from the expenditure pool rather
#' than to suppress a night's output: the denominator is a 28-day mean or
#' a weekly sum, so one suspect day is one input among many, and
#' suppressing the output for it would leave the other days in the window
#' unexamined while hiding a night that is otherwise fine.
#'
#' @param summaries Session summaries, or NULL.
#' @param health_daily Long health tibble.
#' @param dates Date vector of EXPENDITURE days to evaluate.
#' @return Logical vector, TRUE where the day is untrustworthy.
#' @keywords internal
.alcohol_energy_contaminated <- function(summaries, health_daily, dates) {
  out <- rep(FALSE, length(dates))
  if (is.null(summaries) || !is.data.frame(summaries) ||
    nrow(summaries) == 0 || !"sessionStart" %in% names(summaries)) {
    return(out)
  }
  session_dates <- unique(as.Date(summaries$sessionStart))
  session_dates <- session_dates[!is.na(session_dates)]
  if (length(session_dates) == 0) {
    return(out)
  }
  for (i in seq_along(dates)) {
    d <- as.Date(dates[i])
    if (!(d %in% session_dates)) next
    verdict <- tryCatch(.day_energy_verdict(health_daily, d),
      error = function(e) "insufficient"
    )
    out[i] <- identical(verdict, "rest")
  }
  out
}

#' Per-night alcohol energy accounting
#'
#' Adds the derived energy columns to the night table: Swedish
#' standardglas, grams of ethanol, kcal (the app's own figure where it
#' exists, a flagged fallback where it does not) and the share of total
#' daily expenditure.
#'
#' The kcal figure is DrinkControl's own arithmetic on DrinkControl's own
#' unit definition, so it cannot drift out of step with the count the way
#' a constant on this side would the moment the app's standard-drink
#' setting changes. The fallback multiplies the count by the configured
#' grams per unit and the energy density of ethanol, and is flagged in
#' \code{alcohol_kcal_estimated} so no caller can present a computed
#' figure as a logged one.
#'
#' @param alcohol Night table from \code{build_alcohol_nights()} or
#'   \code{load_alcohol_data()}.
#' @param health_daily Long health tibble (needs active_energy and
#'   basal_energy_burned for the share).
#' @param summaries Optional session summaries, used to suppress the
#'   share on days where a Garmin session exists but the watch recorded
#'   rest-level energy.
#' @param window_days Trailing window for the expenditure mean. Default 28.
#' @param min_days Days required in that window. Default 20.
#' @return The night table with \code{alcohol_standardglas},
#'   \code{alcohol_grams}, \code{alcohol_kcal_estimated},
#'   \code{tdee_kcal_28d} and \code{alcohol_share} added.
#' @export
compute_alcohol_energy <- function(alcohol, health_daily = NULL,
                                   summaries = NULL,
                                   window_days = 28, min_days = 20) {
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    out <- .empty_alcohol_nights()
    out$alcohol_standardglas <- numeric()
    out$alcohol_kcal_estimated <- logical()
    out$tdee_kcal_28d <- numeric()
    out$alcohol_share <- numeric()
    return(out)
  }
  alcohol <- tibble::as_tibble(alcohol)
  units <- alcohol$alcohol_night_units

  # Swedish standardglas are twelve grams. Display only: the stored
  # quantity is grams, so a changed app setting never rewrites history.
  alcohol$alcohol_standardglas <- alcohol$alcohol_grams /
    .alcohol_g_per_standardglas

  # Fallback only where drinks were logged but the app wrote no energy.
  #
  # The flag is derived from alcohol_grams_estimated, which is set once
  # at import and means exactly this, rather than from the NA that this
  # function is about to fill in. Deriving it from the NA made the
  # function destroy its own evidence: a second call saw a non-NA kcal
  # everywhere, wrote FALSE over the flag, and a computed figure was
  # then presented as one the app had logged. Nothing calls it twice
  # today, but the guard lived in the callers while the fragility lived
  # here, and the function is exported.
  needs_fallback <- !is.na(units) & units > 0 & is.na(alcohol$alcohol_kcal)
  already_estimated <- if ("alcohol_grams_estimated" %in% names(alcohol)) {
    !is.na(alcohol$alcohol_grams_estimated) & alcohol$alcohol_grams_estimated
  } else {
    rep(FALSE, nrow(alcohol))
  }
  alcohol$alcohol_kcal_estimated <- needs_fallback | already_estimated
  alcohol$alcohol_kcal[needs_fallback] <-
    alcohol$alcohol_grams[needs_fallback] * .alcohol_kcal_per_g

  # Contamination is handled where it does damage, inside the pool that
  # feeds the mean, not by suppressing the output of a night whose own
  # date happens to look suspect. The old per-day suppression also keyed
  # off the morning date while the questionable energy reading sits on
  # the evening before, so it fired on the wrong day in both directions.
  energy <- .alcohol_daily_energy(
    health_daily, summaries,
    attr(alcohol, "energy_units")
  )
  alcohol$tdee_kcal_28d <- .alcohol_tdee_baseline(
    energy, alcohol$date,
    window_days = window_days, min_days = min_days
  )

  share <- alcohol$alcohol_kcal / alcohol$tdee_kcal_28d
  share[!is.finite(share)] <- NA_real_
  alcohol$alcohol_share <- share

  alcohol
}

#' How many evenings of an ISO week the account can cover
#'
#' Seven for any week that has closed, and the count of covered evenings
#' for the week in progress. Weeks that have not started return zero,
#' which sends the share to NA rather than producing a number for days
#' that do not exist.
#'
#' The reference is the last evening the night table can speak about, not
#' today. Those differ: the table is capped at today and a row dated
#' today carries yesterday's evening, so today's evening is normally
#' absent from the numerator, and scaling the denominator through today
#' would measure a longer span than the numerator covers. It is present
#' in the one case where drinks were logged today and the morning-after
#' row already exists. Deriving the count from the table's own reach
#' handles both without assuming which case it is in.
#'
#' @param iso_week Character vector of \code{"\%G-W\%V"} keys.
#' @param last_evening The latest drinking date the account covers.
#' @return Integer vector.
#' @keywords internal
.alcohol_week_elapsed_days <- function(iso_week, last_evening) {
  today <- as.Date(last_evening)
  # The Monday of an ISO week, via the Thursday that defines it: ISO
  # week 1 is the week containing the year's first Thursday, so
  # 4 January is always in week 1 and stepping whole weeks from its
  # Monday lands on the Monday of any given week.
  vapply(iso_week, function(k) {
    parts <- strsplit(k, "-W", fixed = TRUE)[[1]]
    if (length(parts) != 2L) {
      return(7L)
    }
    year <- suppressWarnings(as.integer(parts[1]))
    week <- suppressWarnings(as.integer(parts[2]))
    if (is.na(year) || is.na(week)) {
      return(7L)
    }
    jan4 <- as.Date(sprintf("%04d-01-04", year))
    week1_monday <- jan4 - (as.integer(format(jan4, "%u")) - 1L)
    monday <- week1_monday + (week - 1L) * 7L
    elapsed <- as.integer(today - monday) + 1L
    max(0L, min(7L, elapsed))
  }, integer(1), USE.NAMES = FALSE)
}

#' Weekly alcohol energy summary
#'
#' The weekly line uses that week's actual summed expenditure rather than
#' a rolling mean: a week averages out the session lumpiness on its own,
#' and the reader is asking about that specific week.
#'
#' @param alcohol Night table, already through
#'   \code{compute_alcohol_energy()} or raw (it is run through it here
#'   when the derived columns are absent).
#' @param health_daily Long health tibble.
#' @param summaries Optional session summaries.
#' @param min_days_in_week Days of expenditure data required before a
#'   weekly share is reported. Default 5 of 7.
#' @param today Fallback reference date for deciding how much of a week
#'   has happened, used only when the table carries no dated rows. The
#'   count normally comes from the table's own last evening. Default
#'   \code{Sys.Date()}; an argument so tests can pin it.
#' @return Tibble, one row per ISO week: \code{iso_week},
#'   \code{week_start}, \code{units}, \code{standardglas},
#'   \code{grams}, \code{kcal}, \code{drinking_days}, \code{dry_days},
#'   \code{missing_days}, \code{week_tdee_kcal}, \code{share}. The
#'   totals and the share are NA in a week with a missing evening.
#' @export
compute_alcohol_week <- function(alcohol, health_daily = NULL,
                                 summaries = NULL, min_days_in_week = 5,
                                 today = Sys.Date()) {
  empty <- tibble::tibble(
    iso_week = character(), week_start = as.Date(character()),
    units = numeric(), standardglas = numeric(), grams = numeric(),
    kcal = numeric(), drinking_days = integer(), dry_days = integer(),
    missing_days = integer(), week_tdee_kcal = numeric(), share = numeric()
  )
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(empty)
  }
  if (!"alcohol_share" %in% names(alcohol)) {
    alcohol <- compute_alcohol_energy(alcohol, health_daily, summaries)
  }

  # Nights outside a logging-active stretch carry no information and are
  # dropped rather than counted as dry.
  keep <- !is.na(alcohol$alcohol_logging_active) &
    alcohol$alcohol_logging_active
  a <- alcohol[keep, , drop = FALSE]
  if (nrow(a) == 0) {
    return(empty)
  }

  # The week is a week of EVENINGS, so it is keyed by the drinking date,
  # which is the morning date minus one. Grouping on the morning splits a
  # Sunday-evening session out of the week it happened in and into the
  # next one, which the Monday recap has already reported. The prose says
  # "kvällar", and this is the quantity that word names.
  a$drink_date <- a$date - 1L
  a$iso_week <- format(a$drink_date, "%G-W%V")

  # Same pool as the daily share, so the two percentages cannot be
  # computed under different rules and disagree about the same week.
  energy <- .alcohol_daily_energy(
    health_daily, summaries,
    attr(alcohol, "energy_units")
  )
  energy$iso_week <- format(energy$date, "%G-W%V")
  # Mean times seven, not the raw sum. The numerator covers every
  # logging-active night in the week, up to seven, while the denominator
  # only covers the days that survived the pool filter, and the floor
  # lets that be as few as five. A raw sum therefore inflated the share
  # by 7/n: identical drinking read 4.9 % in a fully worn week and 6.8 %
  # in one where the watch was off for two days. Scaling to a full week
  # makes missing days cost precision rather than shift the level, and
  # makes this the same kind of quantity as the daily share, which
  # divides by a 28-day mean and is immune to missing days by
  # construction.
  week_energy <- energy |>
    dplyr::group_by(.data$iso_week) |>
    dplyr::summarise(
      tdee_mean = mean(.data$tdee_kcal, na.rm = TRUE),
      n_days = dplyr::n(),
      .groups = "drop"
    )
  # Scale to the days of the week that have actually happened, not a
  # flat seven. For a completed week those are the same number. For the
  # week in progress a flat seven projects expenditure across days the
  # numerator cannot cover, understating the share by elapsed over
  # seven: on a Friday, the first day the coverage floor can be met,
  # that is about 29 %. Two rows in the same table would then answer
  # slightly different questions with nothing saying which is which.
  # The denominator covers the evenings the numerator actually
  # represents. The table's last row is a morning, and its evening is the
  # day before it, so that is where the account reaches.
  last_evening <- suppressWarnings(max(a$drink_date, na.rm = TRUE))
  if (!is.finite(last_evening)) last_evening <- as.Date(today) - 1L
  week_energy$week_days <- .alcohol_week_elapsed_days(
    week_energy$iso_week,
    last_evening
  )
  week_energy$week_tdee_kcal <- week_energy$tdee_mean * week_energy$week_days
  week_energy$week_tdee_kcal[week_energy$n_days < min_days_in_week] <- NA_real_

  out <- a |>
    dplyr::group_by(.data$iso_week) |>
    dplyr::summarise(
      week_start = min(.data$drink_date),
      units = sum(.data$alcohol_night_units, na.rm = TRUE),
      standardglas = sum(.data$alcohol_standardglas, na.rm = TRUE),
      grams = sum(.data$alcohol_grams, na.rm = TRUE),
      kcal = sum(.data$alcohol_kcal, na.rm = TRUE),
      drinking_days = sum(!is.na(.data$alcohol_night_units) &
        .data$alcohol_night_units > 0),
      dry_days = sum(!is.na(.data$alcohol_night_units) &
        .data$alcohol_night_units == 0),
      missing_days = sum(is.na(.data$alcohol_night_units)),
      .groups = "drop"
    ) |>
    dplyr::left_join(week_energy[, c("iso_week", "week_tdee_kcal")],
      by = "iso_week"
    )

  out$share <- out$kcal / out$week_tdee_kcal
  out$share[!is.finite(out$share)] <- NA_real_
  # A week with an evening missing from the record has no total: the
  # sums above skip the gap, and a partial sum shown as the week's would
  # read as fewer drinks than were had. The evenings that were observed
  # still count as drinking or dry; only the totals are withheld.
  gap <- out$missing_days > 0
  out$units[gap] <- NA_real_
  out$standardglas[gap] <- NA_real_
  out$grams[gap] <- NA_real_
  out$kcal[gap] <- NA_real_
  out$share[gap] <- NA_real_
  out |> dplyr::arrange(dplyr::desc(.data$week_start))
}

# --- Alcohol-free baseline ---------------------------------------------------

# Rolling window for the alcohol-free baseline. A compromise: long
# enough to stabilise a median, short enough that fitness drift does not
# accumulate inside it.
.alcohol_baseline_window_days <- 42L

# Below this many qualifying nights the comparison is not printed at all
# rather than printed from a thin reference.
.alcohol_baseline_min_nights <- 14L

# Robust z beyond which a measure is worth a sentence.
#
# One robust standard deviation is far too low. Under the null a
# one-sided z >= 1 fires on 15.9 % of mornings per measure, and with
# three measures tested independently at least one fires on about 40 %
# of them (somewhat less in practice, since the three are correlated).
# The sentence only ever appears after a drinking evening, so every
# false flag reads as evidence for a causal story the reader is already
# primed to believe — which is exactly what gating on the signal was
# supposed to prevent.
#
# At 1.5 the per-measure rate is 6.7 % and the family rate about 19 %,
# roughly one morning in five. One threshold for all three rather than a
# lower bar for resting heart rate: the effect-size difference is
# already expressed in the order the measures are named, and a
# per-measure knob would be a tuning parameter with nothing to tune it
# against. The spread behind the z is a median absolute deviation from
# as few as 14 nights, so the denominator is noisy in both directions
# and a tighter threshold is the cheaper error.
.alcohol_deviation_z <- 1.5

# Illness thresholds for BASELINE EXCLUSION. These are their own
# numbers, deliberately more sensitive than the readiness score, which is
# low from about 0.43 degC above the baseline (.score_wrist_temp()).
#
# The two answer different questions. The readiness score tells the reader
# what pulls the day's form down. This rule only decides whether one night joins a reference
# set of ordinary nights, where the cost of wrongly excluding a night is
# one fewer observation out of at least fourteen, and the cost of
# wrongly including one is a reference contaminated by the very thing
# the comparison is trying to see. A lower bar is right for that trade,
# and a single day is enough because there is no reader to alarm.
#
# An earlier version of this comment claimed these were reused from the
# tier-1 update thresholds. They were not; .tier1_metrics carries no
# numbers at all and .tier2_thresholds does not cover these metrics.
.alcohol_illness_wrist_temp <- 0.4 # degC above the trailing 14d median
.alcohol_illness_resp_rate <- 2 # breaths/min above the trailing 7d mean

#' Robust centre and spread of a numeric vector
#'
#' Median and MAD rather than mean and SD: one very bad night must not
#' be able to move the reference the rest of the nights are compared to.
#'
#' @param x Numeric vector.
#' @return List with \code{center}, \code{spread}, \code{n}.
#' @keywords internal
.robust_stats <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) == 0) {
    return(list(center = NA_real_, spread = NA_real_, n = 0L))
  }
  s <- stats::mad(x, constant = 1.4826)
  list(
    center = stats::median(x), spread = if (is.finite(s) && s > 0) s else NA_real_,
    n = length(x)
  )
}

#' Dates that look like illness and are excluded from the baseline
#'
#' Two signals: a sleeping wrist temperature well above its own trailing
#' median, and a respiratory rate well above its trailing mean. A night
#' spent fighting something off is not a representative alcohol-free
#' night.
#'
#' Deliberately more sensitive than the readiness illness flag, and on a
#' single day rather than a sustained run. See the note on the threshold
#' constants for why the two differ.
#'
#' @param health_daily Long health tibble.
#' @return Date vector of flagged days (possibly empty).
#' @keywords internal
.alcohol_illness_dates <- function(health_daily) {
  none <- as.Date(character())
  if (is.null(health_daily) || !is.data.frame(health_daily) ||
    nrow(health_daily) == 0) {
    return(none)
  }
  flagged <- none

  series <- function(metric) {
    s <- health_daily[health_daily$metric == metric, c("date", "value"),
      drop = FALSE
    ]
    s <- s[!is.na(s$value), , drop = FALSE]
    if (nrow(s) == 0) {
      return(NULL)
    }
    s$date <- as.Date(s$date)
    s[order(s$date), , drop = FALSE]
  }

  wt <- series("apple_sleeping_wrist_temperature")
  if (!is.null(wt) && nrow(wt) >= 4) {
    for (i in seq_len(nrow(wt))) {
      win <- wt$value[wt$date < wt$date[i] & wt$date >= wt$date[i] - 14]
      if (length(win) < 3) next
      if (wt$value[i] - stats::median(win) > .alcohol_illness_wrist_temp) {
        flagged <- c(flagged, wt$date[i])
      }
    }
  }

  rr <- series("respiratory_rate")
  if (!is.null(rr) && nrow(rr) >= 4) {
    for (i in seq_len(nrow(rr))) {
      win <- rr$value[rr$date < rr$date[i] & rr$date >= rr$date[i] - 7]
      if (length(win) < 3) next
      if (rr$value[i] - mean(win) > .alcohol_illness_resp_rate) {
        flagged <- c(flagged, rr$date[i])
      }
    }
  }

  sort(unique(flagged))
}

# The three measures compared against the alcohol-free baseline. `sign`
# is the direction that counts as adverse: -1 when lower is worse.
#
# Order matters: it is the order the measures are named in the prose,
# and it runs by descending standardized effect size rather than by
# habit. Grosicki et al. (2026) report 0.61 in females and 0.52 in males
# for resting heart rate per drink above personal average, against 0.30
# and 0.26 for HRV. Resting heart rate is the larger and better-resolved
# signal, so it leads. Sleep duration is last but is a real outcome, not
# a control: the same cohort found duration declining progressively with
# intake.
.alcohol_measures <- list(
  rhr = list(
    metric = "resting_heart_rate", label = "vilopuls",
    unit = "slag", digits = 0, scale = 1, log = FALSE, sign = 1
  ),
  hrv = list(
    metric = "hrv", label = "HRV",
    unit = "ms", digits = 0, scale = 1, log = TRUE, sign = -1
  ),
  sleep = list(
    metric = "sleep_totalSleep", label = "s\u00f6mn",
    unit = "minuter", digits = 0, scale = 60, log = FALSE, sign = -1
  )
)

#' Alcohol-free baseline for HRV, resting heart rate and sleep
#'
#' Median over the alcohol-free nights in a rolling window, excluding
#' illness-flagged days. This is a descriptive reference for a daily
#' line, not a causal estimate: alcohol-free nights skew towards
#' weekdays, so nothing that generalises may rest on it.
#'
#' The readiness baselines are deliberately left alone. Those are
#' unconditional descriptions of recent state, and that is correct for
#' their purpose: after four nights of drinking, readiness should reflect
#' that the body is in fact in a degraded state.
#'
#' @param health_daily Long health tibble.
#' @param alcohol Night table (needs \code{alcohol_night_units} and
#'   \code{alcohol_logging_active}).
#' @param on_date Date to build the baseline for. Default: latest night.
#' @param window_days Rolling window length. Default 42.
#' @param min_nights Qualifying nights required. Default 14.
#' @param illness_dates Optional precomputed output of
#'   \code{.alcohol_illness_dates()}. Scanning the whole health series
#'   for illness is the expensive part of this function and its result
#'   does not depend on \code{on_date}, so a caller evaluating many
#'   dates should compute it once and pass it in.
#' @return List with one entry per measure
#'   (\code{center}, \code{spread}, \code{n}, on the reported scale) plus
#'   \code{n_nights} and \code{on_date}. Entries are NA when the window
#'   is too thin.
#' @export
compute_alcohol_baseline <- function(health_daily, alcohol, on_date = NULL,
                                     window_days = .alcohol_baseline_window_days,
                                     min_nights = .alcohol_baseline_min_nights,
                                     illness_dates = NULL) {
  # The gate fields belong here too. compute_alcohol_deviation() happens
  # to test `center` first today, so their absence is unreachable — but
  # is.finite(NULL) inside && is an error rather than FALSE, so the
  # omission would become a crash the day the guard order changed.
  empty <- list(on_date = as.Date(NA), n_nights = 0L)
  for (nm in names(.alcohol_measures)) {
    empty[[nm]] <- list(
      center = NA_real_, spread = NA_real_, n = 0L,
      gate_center = NA_real_, gate_spread = NA_real_
    )
  }
  if (is.null(alcohol) || nrow(alcohol) == 0 ||
    is.null(health_daily) || nrow(health_daily) == 0) {
    return(empty)
  }
  alcohol <- tibble::as_tibble(alcohol)
  if (is.null(on_date)) on_date <- max(alcohol$date, na.rm = TRUE)
  on_date <- as.Date(on_date)
  empty$on_date <- on_date

  dry <- alcohol$date[
    !is.na(alcohol$alcohol_night_units) & alcohol$alcohol_night_units == 0 &
      !is.na(alcohol$alcohol_logging_active) & alcohol$alcohol_logging_active &
      alcohol$date < on_date & alcohol$date >= on_date - window_days
  ]
  if (is.null(illness_dates)) illness_dates <- .alcohol_illness_dates(health_daily)
  dry <- setdiff(as.character(dry), as.character(illness_dates))
  dry <- as.Date(dry)
  if (length(dry) < min_nights) {
    empty$n_nights <- length(dry)
    return(empty)
  }

  out <- list(on_date = on_date, n_nights = length(dry))
  hd <- .with_one_hrv(health_daily, on_date)
  hd$date <- as.Date(hd$date)
  for (nm in names(.alcohol_measures)) {
    spec <- .alcohol_measures[[nm]]
    vals <- hd$value[hd$metric == spec$metric & hd$date %in% dry]
    vals <- vals[is.finite(vals)] * spec$scale
    # After the change of HRV measure the new one has few nights at first.
    if (nm == "hrv" && length(vals) < min_nights) vals <- numeric()
    # The gate runs on the log scale for HRV, as the literature analyses
    # it: a symmetric threshold on the raw scale would treat a fall and a
    # rise of the same number of ms as equally unusual.
    stats_raw <- .robust_stats(vals)
    stats_gate <- if (isTRUE(spec$log)) .robust_stats(log(vals[vals > 0])) else stats_raw
    out[[nm]] <- list(
      center = stats_raw$center, spread = stats_raw$spread,
      n = stats_raw$n,
      gate_center = stats_gate$center,
      gate_spread = stats_gate$spread
    )
  }
  out
}

#' Deviation of one morning from the alcohol-free baseline
#'
#' @param health_daily Long health tibble.
#' @param alcohol Night table.
#' @param on_date Morning to evaluate.
#' @param baseline Optional precomputed baseline from
#'   \code{compute_alcohol_baseline()}.
#' @param illness_dates Optional precomputed illness dates, passed
#'   through to \code{compute_alcohol_baseline()}.
#' @param z_threshold Robust z beyond which a measure is flagged.
#'   Default 1.5.
#' @param ... Passed to \code{compute_alcohol_baseline()}.
#' @return Tibble with one row per measure: \code{measure},
#'   \code{label}, \code{unit}, \code{value}, \code{baseline},
#'   \code{delta}, \code{z}, \code{flagged}. Measures with no reading
#'   are dropped rather than carried as placeholders.
#' @export
compute_alcohol_deviation <- function(health_daily, alcohol, on_date = NULL,
                                      baseline = NULL,
                                      z_threshold = .alcohol_deviation_z,
                                      illness_dates = NULL,
                                      ...) {
  empty <- tibble::tibble(
    measure = character(), label = character(), unit = character(),
    value = numeric(), baseline = numeric(), delta = numeric(),
    z = numeric(), flagged = logical()
  )
  if (is.null(health_daily) || nrow(health_daily) == 0) {
    return(empty)
  }
  if (is.null(baseline)) {
    baseline <- compute_alcohol_baseline(health_daily, alcohol,
      on_date = on_date,
      illness_dates = illness_dates, ...
    )
  }
  on_date <- if (is.null(on_date)) baseline$on_date else as.Date(on_date)
  if (is.na(on_date) || baseline$n_nights == 0L) {
    return(empty)
  }

  hd <- .with_one_hrv(health_daily, on_date)
  hd$date <- as.Date(hd$date)
  rows <- lapply(names(.alcohol_measures), function(nm) {
    spec <- .alcohol_measures[[nm]]
    b <- baseline[[nm]]
    if (is.null(b) || !is.finite(b$center)) {
      return(NULL)
    }
    v <- hd$value[hd$metric == spec$metric & hd$date == on_date]
    v <- v[is.finite(v)]
    if (length(v) == 0) {
      return(NULL)
    }
    v <- mean(v) * spec$scale

    gate_v <- if (isTRUE(spec$log)) {
      if (v > 0) log(v) else NA_real_
    } else {
      v
    }
    z <- if (is.finite(gate_v) && is.finite(b$gate_center) &&
      is.finite(b$gate_spread)) {
      (gate_v - b$gate_center) / b$gate_spread
    } else {
      NA_real_
    }

    tibble::tibble(
      measure = nm, label = spec$label, unit = spec$unit,
      value = v, baseline = b$center, delta = v - b$center,
      z = z,
      flagged = is.finite(z) && (z * spec$sign) >= z_threshold
    )
  })
  out <- dplyr::bind_rows(rows)
  if (nrow(out) == 0) {
    return(empty)
  }
  out
}

# --- Prose -------------------------------------------------------------------

#' Are the alcohol lines enabled?
#'
#' Their own switch, \code{TRANING_ALCOHOL_NOTIFY}. They used to sit
#' behind \code{TRANING_NOTIFY_CONTEXT}, which exists to silence the
#' streak and ACWR lines: a different feature with a different
#' rationale, and silencing those should not silence the energy account.
#' Defaults to on, like the other notification switches.
#'
#' @return Logical.
#' @keywords internal
.notify_alcohol_enabled <- function() {
  v <- tolower(Sys.getenv("TRANING_ALCOHOL_NOTIFY", unset = "true"))
  !v %in% c("false", "0", "no", "off")
}

#' Compose the alcohol lines for a morning
#'
#' One place that builds both, so the energy columns are derived once per
#' notification rather than once per line, and so the two cannot end up
#' behind different guards.
#'
#' @param health_daily Long health tibble.
#' @param summaries Session summaries, or NULL.
#' @param on_date Date being rendered.
#' @param alcohol Optional night table; defaults to the cached one.
#' @return Character vector of zero, one or two lines. Always a
#'   character vector, never NULL, so callers can concatenate or measure
#'   it without a type check.
#' @keywords internal
.alcohol_notification_lines <- function(health_daily, summaries, on_date,
                                        alcohol = NULL,
                                        status = NA_character_) {
  if (!.notify_alcohol_enabled()) {
    return(character())
  }
  if (is.null(alcohol)) {
    alcohol <- tryCatch(load_alcohol_data(), error = function(e) NULL)
  }
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(character())
  }

  enriched <- tryCatch(
    compute_alcohol_energy(alcohol, health_daily, summaries),
    error = function(e) NULL
  )
  if (is.null(enriched)) {
    return(character())
  }

  daily <- tryCatch(
    .insight_alcohol_line(enriched, health_daily, on_date,
      summaries = summaries, status = status
    ),
    error = function(e) NULL
  )
  weekly <- tryCatch(
    .alcohol_weekly_line(enriched, health_daily, on_date,
      summaries = summaries
    ),
    error = function(e) NULL
  )
  # Built up from character(), not c(daily, weekly): both lines are NULL
  # on any dry morning, and c(NULL, NULL) is NULL, so the function
  # promised a character vector and returned NULL on its most common
  # path. Harmless where the result is only concatenated, but every
  # other exit here is a character vector and a caller should not have
  # to know which day it is to know the type.
  out <- character()
  if (!is.null(daily)) out <- c(out, daily)
  if (!is.null(weekly)) out <- c(out, weekly)
  out
}

# The alcohol lines as parts of a notification. The energy figure of the
# evening outranks everything but the form; the all-clear comes last
# (docs/dev/notify-stance.md, "Längd"). The long wording adds the share of
# the energy expenditure.
.alcohol_parts <- function(lines) {
  unlist(lapply(lines, function(line) {
    if (startsWith(line, "Alkohol förra veckan")) {
      short <- sub(" Det motsvarar.*$", "", line)
      return(list(.part(5, line, short)))
    }
    at <- regexpr(" I dag: ", line, fixed = TRUE)
    intake <- if (at > 0) substr(line, 1, at - 1) else line
    today <- if (at > 0) substring(line, at + 1)
    all_clear <- isTRUE(grepl("inte sämre", today))
    list(
      .part(
        3, intake, sub(" Det motsvarar.*$", "", intake),
        # Drinks and energy alone.
        sub("^(.*? glas) \\([^)]*\\)(.*? kcal).*$", "\\1\\2.", intake)
      ),
      .part(if (all_clear) 9 else 3.5, today)
    )
  }), recursive = FALSE)
}

#' Format a kcal figure for Swedish prose
#'
#' Whole kilocalories with a space as thousands separator. False
#' precision is worse than none here: the input is a self-reported drink
#' count run through an app's constant.
#'
#' @param x Numeric.
#' @return Character scalar, NA_character_ when x is not finite.
#' @keywords internal
.fmt_kcal <- function(x) {
  if (!is.finite(x)) {
    return(NA_character_)
  }
  format(round(x), big.mark = " ", trim = TRUE, scientific = FALSE)
}

#' Render the deviation table as a Swedish clause list
#'
#' Only flagged measures are named. Measures without a reading are left
#' out entirely rather than carried as a placeholder.
#'
#' @param dev Tibble from \code{compute_alcohol_deviation()}.
#' @return Character vector of clauses (possibly empty).
#' @keywords internal
.alcohol_deviation_clauses <- function(dev) {
  if (is.null(dev) || nrow(dev) == 0) {
    return(character())
  }
  flagged <- dev[!is.na(dev$flagged) & dev$flagged, , drop = FALSE]
  if (nrow(flagged) == 0) {
    return(character())
  }
  vapply(seq_len(nrow(flagged)), function(i) {
    r <- flagged[i, ]
    if (identical(r$measure, "hrv")) {
      sprintf(
        "HRV %s ms mot %s p\u00e5 alkoholfria n\u00e4tter",
        fmt_dec_sv(r$value, digits = 0, trim_zero = TRUE),
        fmt_dec_sv(r$baseline, digits = 0, trim_zero = TRUE)
      )
    } else {
      direction <- if (identical(r$measure, "sleep")) {
        if (r$delta < 0) "kortare" else "l\u00e4ngre"
      } else {
        if (r$delta > 0) "h\u00f6gre" else "l\u00e4gre"
      }
      sprintf(
        "%s %s %s %s", r$label,
        fmt_dec_sv(abs(r$delta), digits = 0, trim_zero = TRUE),
        r$unit, direction
      )
    }
  }, character(1))
}

#' Daily alcohol line for the morning notification
#'
#' Attached additively to the morning push, not routed through the
#' single-slot context chain: the energy figure is due after every logged
#' evening, and as a candidate there it would fall silent whenever a
#' training-state line had something to say.
#'
#' Energy the morning after a logged evening, plus a recovery comparison
#' only when at least one measure clears the gate. When nothing moved,
#' the line says so plainly: an honest null is the most trust-building
#' output this feature can produce, and a sentence that only ever appears
#' when something looks bad reads as an accusation hunting for evidence.
#'
#' Silent at zero drinks (praise for abstinence is moralising through the
#' back door, and it would put an alcohol line in the notification every
#' day of the year) and silent outside a logging-active stretch, where an
#' absent sample means nothing was logged rather than nothing was drunk.
#' No imperatives: the moment the text prescribes, it is a scold, and a
#' scold is a strong reason to stop logging.
#'
#' @param alcohol Night table, raw or already through
#'   \code{compute_alcohol_energy()}.
#' @param health_daily Long health tibble.
#' @param on_date Morning to render.
#' @param summaries Optional session summaries, for the share guard.
#' @param status Today's readiness verdict; Gul/Röd drops the all-clear.
#' @return Character scalar, or NULL when there is nothing to say.
#' @keywords internal
.insight_alcohol_line <- function(alcohol, health_daily, on_date,
                                  summaries = NULL,
                                  status = NA_character_) {
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(NULL)
  }
  on_date <- as.Date(on_date)
  if (!"alcohol_share" %in% names(alcohol)) {
    alcohol <- compute_alcohol_energy(alcohol, health_daily, summaries)
  }
  row <- alcohol[!is.na(alcohol$date) & alcohol$date == on_date, , drop = FALSE]
  if (nrow(row) != 1L) {
    return(NULL)
  }
  if (!isTRUE(row$alcohol_logging_active)) {
    return(NULL)
  }

  units <- row$alcohol_night_units
  if (!is.finite(units) || units <= 0) {
    return(NULL)
  }

  glas <- fmt_dec_sv(units, digits = 1, trim_zero = TRUE)
  standard <- fmt_dec_sv(row$alcohol_standardglas, digits = 1, trim_zero = TRUE)
  parts <- sprintf("I g\u00e5r: %s glas (%s standardglas)", glas, standard)

  kcal <- row$alcohol_kcal
  if (is.finite(kcal)) {
    suffix <- if (isTRUE(row$alcohol_kcal_estimated)) " (ber\u00e4knat)" else ""
    parts <- paste0(parts, sprintf(
      ", %s kcal fr\u00e5n alkoholen%s.",
      .fmt_kcal(kcal), suffix
    ))
  } else {
    parts <- paste0(parts, ".")
  }

  share <- row$alcohol_share
  if (is.finite(share)) {
    parts <- paste0(parts, sprintf(
      " Det motsvarar %d procent av din genomsnittliga dygnsf\u00f6rbrukning.",
      as.integer(round(share * 100))
    ))
  }

  dev <- tryCatch(
    compute_alcohol_deviation(health_daily, alcohol, on_date = on_date),
    error = function(e) NULL
  )
  if (!is.null(dev) && nrow(dev) > 0) {
    clauses <- .alcohol_deviation_clauses(dev)
    if (length(clauses) > 0) {
      parts <- paste0(parts, " I dag: ", paste(clauses, collapse = ", "), ".")
    } else {
      # Every measure that has a reading, in the same order as the
      # flagged list. Sleep used to be excluded here while appearing in
      # the flagged clause, so a morning where sleep was measured and
      # normal said so about the other two and stayed quiet about sleep,
      # invisibly.
      present <- dev$label[!is.na(dev$value)]
      # "Not worse than usual" beside a Gul or Röd verdict reads as its
      # opposite (other baseline: alcohol-free nights), so stay silent.
      if (length(present) > 0 && !status %in% c("Gul", "Röd")) {
        subject <- if (length(present) == 1) {
          present
        } else {
          paste0(
            paste(utils::head(present, -1), collapse = ", "), " och ",
            utils::tail(present, 1)
          )
        }
        # "ligger inte sämre än vanligt", not "ligger på dina normala
        # nivåer". The gate is one-sided: only adverse moves are
        # flagged, so a morning with unusually GOOD HRV also lands here,
        # and calling that normal would be a small untruth in the
        # direction of the feature's own thesis.
        parts <- paste0(parts, sprintf(
          " I dag: %s ligger inte s\u00e4mre \u00e4n vanligt.", subject
        ))
      }
    }
  }
  parts
}

#' Weekly alcohol line for the Monday recap
#'
#' Reports the week that just ended, alongside the training recap.
#' Silent when no drinks were logged in it, and silent when the week's
#' expenditure data is too thin for a share (the kcal and the evening
#' count still stand on their own).
#'
#' @param alcohol Night table.
#' @param health_daily Long health tibble.
#' @param on_date Date being rendered; the recap covers the previous week.
#' @param summaries Optional session summaries.
#' @return Character scalar, or NULL.
#' @keywords internal
.alcohol_weekly_line <- function(alcohol, health_daily, on_date,
                                 summaries = NULL) {
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(NULL)
  }
  on_date <- as.Date(on_date)
  if (as.POSIXlt(on_date)$wday != 1L) {
    return(NULL)
  }

  target <- format(on_date - 7, "%G-W%V")
  weeks <- tryCatch(
    compute_alcohol_week(alcohol, health_daily, summaries),
    error = function(e) NULL
  )
  if (is.null(weeks) || nrow(weeks) == 0) {
    return(NULL)
  }
  w <- weeks[weeks$iso_week == target, , drop = FALSE]
  if (nrow(w) != 1L) {
    return(NULL)
  }
  if (!is.finite(w$drinking_days) || w$drinking_days == 0) {
    return(NULL)
  }
  # No total exists for a week with a gap, and the line is a total.
  if (isTRUE(w$missing_days > 0)) {
    return(NULL)
  }

  kvall <- if (w$drinking_days == 1) "kv\u00e4ll" else "kv\u00e4llar"
  # "Alkohol förra veckan", not "Förra veckan": on a Monday the training
  # recap already opens with the latter, and two adjacent lines starting
  # with the same three words read as one line repeating itself.
  line <- sprintf(
    "Alkohol f\u00f6rra veckan: %s kcal, f\u00f6rdelat p\u00e5 %d %s.",
    .fmt_kcal(w$kcal), as.integer(w$drinking_days), kvall
  )
  if (is.finite(w$share)) {
    line <- paste0(line, sprintf(
      " Det motsvarar %d procent av veckans energif\u00f6rbrukning.",
      as.integer(round(w$share * 100))
    ))
  }
  if (is.finite(w$dry_days) && w$dry_days > 0) {
    dag <- if (w$dry_days == 1) "alkoholfri dag" else "alkoholfria dagar"
    line <- paste0(line, sprintf(" %d %s.", as.integer(w$dry_days), dag))
  }
  line
}

# --- Reports -----------------------------------------------------------------

#' Resolve an after/before argument to a Date
#'
#' Accepts a Date, or any expression \code{parse_date_expr()} handles
#' ("2026", "2026-08", "-6m"), so the MCP layer can pass through what the
#' rest of the tool surface already accepts.
#'
#' @param x Date, character or NULL.
#' @return Date or NULL.
#' @keywords internal
.alcohol_as_date <- function(x) {
  if (is.null(x)) {
    return(NULL)
  }
  if (inherits(x, "Date")) {
    return(x)
  }
  if (is.character(x) && length(x) == 1L && nzchar(x)) {
    return(tryCatch(parse_date_expr(x), error = function(e) as.Date(x)))
  }
  as.Date(x)
}

#' Daily alcohol report
#'
#' One row per night inside a logging-active stretch: drinks in both
#' units, energy, the share of average daily expenditure, and the
#' morning's deviation from the alcohol-free baseline. Newest first.
#'
#' Nights outside a logging-active stretch are dropped rather than shown
#' as zeros: there, an absent sample means nothing was logged, which is
#' not the same as nothing was drunk. The first morning of the record
#' goes too, since its night ran before logging existed and every column
#' about it would be empty.
#'
#' @param data A traning_data bundle (or, via the legacy shim, a bare
#'   summaries data.frame with \code{health_daily = ...} folded in).
#' @param after Start date (inclusive). Date or expression. NULL = no bound.
#' @param before End date (inclusive). Date or expression. NULL = no bound.
#' @param alcohol Optional night table; defaults to the cached one.
#' @return Tibble with Swedish column names, newest first.
#' @export
report_alcohol <- function(data, after = NULL, before = NULL,
                           alcohol = NULL) {
  td <- .as_traning_data(data)
  health_daily <- td@health_daily
  summaries <- td@summaries
  if (is.null(alcohol)) {
    alcohol <- tryCatch(load_alcohol_data(), error = function(e) NULL)
  }
  empty <- tibble::tibble(
    Datum = as.Date(character()), Glas = numeric(),
    Standardglas = numeric(), Gram = numeric(), kcal = numeric(),
    "Andel %" = numeric(), "VP avvik" = numeric(), "HRV avvik" = numeric(),
    "S\u00f6mn avvik" = numeric(), "Ber\u00e4knad kcal" = logical(),
    "Avvikande enhet" = logical()
  )
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(empty)
  }

  a <- compute_alcohol_energy(alcohol, health_daily, summaries)
  a <- a[!is.na(a$alcohol_logging_active) & a$alcohol_logging_active, ,
    drop = FALSE
  ]
  # The first morning of the record has an unknowable night, since it
  # ran the evening before logging existed. Honest, but the row carries
  # nothing: every column that would say something about the night is
  # empty, and the drinks logged that day appear on the following row
  # where they belong.
  a <- a[!is.na(a$alcohol_night_units), , drop = FALSE]
  a <- filter_by_daterange(a,
    list(
      from = .alcohol_as_date(after),
      to = .alcohol_as_date(before)
    ),
    date_col = "date"
  )
  if (nrow(a) == 0) {
    return(empty)
  }

  # One deviation pass per night, not one per night per measure, and one
  # illness scan for the whole report rather than one per call. The old
  # shape ran three full baselines per row, each rescanning thirteen
  # years of wrist-temperature and respiratory-rate history.
  #
  # Indexing by position rather than iterating the Date column directly:
  # vapply() coerces with as.list(), which has no Date method, so the
  # loop variable arrived as a bare number. On R 4.3+ as.Date.numeric
  # defaults its origin and it worked by luck; on older R it raised
  # "origin must be supplied", the tryCatch swallowed it, and every
  # deviation column came back silently NA.
  illness <- tryCatch(.alcohol_illness_dates(health_daily),
    error = function(e) as.Date(character())
  )
  measures <- names(.alcohol_measures)
  deltas <- matrix(NA_real_,
    nrow = nrow(a), ncol = length(measures),
    dimnames = list(NULL, measures)
  )
  for (i in seq_along(a$date)) {
    dv <- tryCatch(
      compute_alcohol_deviation(health_daily, alcohol,
        on_date = a$date[[i]],
        illness_dates = illness
      ),
      error = function(e) NULL
    )
    if (is.null(dv) || nrow(dv) == 0) next
    hit <- match(measures, dv$measure)
    deltas[i, ] <- dv$delta[hit]
  }

  # Backtick-quoted names keep their literal characters: R rejects
  # \uXXXX inside backticks outright, so these cannot follow the escape
  # convention the rest of the file uses for Swedish strings.
  out <- tibble::tibble(
    Datum             = a$date,
    Glas              = round(a$alcohol_night_units, 1),
    Standardglas      = round(a$alcohol_standardglas, 1),
    Gram              = round(a$alcohol_grams, 1),
    kcal              = round(a$alcohol_kcal),
    `Andel %`         = round(a$alcohol_share * 100, 1),
    `VP avvik`        = round(unname(deltas[, "rhr"]), 1),
    `HRV avvik`       = round(unname(deltas[, "hrv"]), 1),
    `Sömn avvik`      = round(unname(deltas[, "sleep"])),
    `Beräknad kcal`   = a$alcohol_kcal_estimated,
    `Avvikande enhet` = a$alcohol_unit_mismatch
  )
  dplyr::arrange(out, dplyr::desc(.data$Datum))
}

#' Weekly alcohol report
#'
#' One row per ISO week, newest first. The share uses that week's own
#' summed expenditure rather than a rolling mean.
#'
#' @inheritParams report_alcohol
#' @return Tibble with Swedish column names, newest first.
#' @export
report_alcohol_weekly <- function(data, after = NULL, before = NULL,
                                  alcohol = NULL) {
  td <- .as_traning_data(data)
  health_daily <- td@health_daily
  summaries <- td@summaries
  if (is.null(alcohol)) {
    alcohol <- tryCatch(load_alcohol_data(), error = function(e) NULL)
  }
  empty <- tibble::tibble(
    Vecka = character(), Start = as.Date(character()), Glas = numeric(),
    Standardglas = numeric(), Gram = numeric(), kcal = numeric(),
    "Andel %" = numeric(), "Kv\u00e4llar" = integer(),
    "Alkoholfria dagar" = integer(), "Saknade dagar" = integer()
  )
  if (is.null(alcohol) || nrow(alcohol) == 0) {
    return(empty)
  }

  w <- compute_alcohol_week(alcohol, health_daily, summaries)
  if (nrow(w) == 0) {
    return(empty)
  }
  w <- filter_by_daterange(w,
    list(
      from = .alcohol_as_date(after),
      to = .alcohol_as_date(before)
    ),
    date_col = "week_start"
  )
  if (nrow(w) == 0) {
    return(empty)
  }

  tibble::tibble(
    Vecka = w$iso_week,
    Start = w$week_start,
    Glas = round(w$units, 1),
    Standardglas = round(w$standardglas, 1),
    Gram = round(w$grams, 1),
    kcal = round(w$kcal),
    `Andel %` = round(w$share * 100, 1),
    `Kvällar` = as.integer(w$drinking_days),
    `Alkoholfria dagar` = as.integer(w$dry_days),
    `Saknade dagar` = as.integer(w$missing_days)
  ) |>
    dplyr::arrange(dplyr::desc(.data$Start))
}
