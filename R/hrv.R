# HRV: from the watch's measurements to one value per night.
#
# The watch delivers two different quantities, SDNN and (from watchOS 27)
# RMSSD. They are never mixed: each has its own metric name, its own series
# and its own baseline. The decision and what supports it are in
# docs/dev/hrv-definition.md.

# Measure -> metric name, from inst/metric_taxonomy.json (see .onLoad).
.hrv_metrics <- character(0)

# How the week is judged. That a week's mean is compared with the person's
# own normal zone, and that a week needs a few nights, has support. The
# numbers for the baseline are conventions; hrv-definition.md has the
# measurements behind them.
.hrv_week_min <- 4 # nights of 7
.hrv_baseline_days <- 42 # convention: the days before the week
.hrv_baseline_min <- 14 # convention: nights needed among them
.hrv_zone_sd <- 0.5 # convention: half-width of the normal zone, in SD

.hrv_tz <- "Europe/Stockholm"

#' Read every HRV measurement of one metric
#'
#' A canonical file holds everything known about its day. Days without one
#' are taken from the exports, which hold what was fetched past the receiver
#' (\code{traning fetch health}) or saved before canonical/ existed.
#'
#' @param dir Path to \code{canonical/<metric>/}.
#' @param exports HAE export files that contain HRV.
#' @return Tibble with \code{at} (instant), \code{ms} and \code{source}.
#' @keywords internal
.read_hrv_samples <- function(dir, exports = character()) {
  files <- list.files(dir, pattern = "\\.json$", full.names = TRUE)
  days <- lapply(files, function(f) .read_hrv_json(f)$samples)

  exported <- unlist(lapply(exports, function(f) {
    raw <- .read_hrv_json(f)
    metrics <- .coalesce_scalar(raw$data$metrics, raw$metrics)
    unlist(lapply(metrics, function(m) {
      if (identical(m$name, basename(dir))) m$data
    }), recursive = FALSE)
  }), recursive = FALSE)
  if (length(exported) > 0) {
    day <- as.character(.sample_dates(exported))
    new <- !is.na(day) & !day %in% sub("\\.json$", "", basename(files))
    days <- c(days, split(exported[new], day[new]))
  }

  days <- lapply(days, .hrv_measurements)
  tibble::tibble(
    at = as.POSIXct(
      as.character(unlist(lapply(days, `[[`, "text"))),
      format = "%Y-%m-%d %H:%M:%S %z", tz = .hrv_tz
    ),
    ms = as.numeric(unlist(lapply(days, `[[`, "ms"))),
    source = as.character(unlist(lapply(days, `[[`, "source")))
  ) |>
    dplyr::filter(!is.na(.data$at)) |>
    # Exports overlap.
    dplyr::distinct()
}

.read_hrv_json <- function(path) {
  tryCatch(
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    error = function(e) {
      warning("Kunde inte l\u00e4sa HRV-fil, hoppar \u00f6ver: ", path,
        " (", conditionMessage(e), ")",
        call. = FALSE
      )
      NULL
    }
  )
}

# The measurements among one day's samples. Some exports hold the day's mean
# as a sample at 00:00:00. It is not a measurement, and is told apart from
# one by its value, by being all there is, or by the other samples having
# seconds. (The mean can be of other samples than those that are here.)
.hrv_measurements <- function(samples) {
  if (length(samples) == 0) {
    return(NULL)
  }
  text <- vapply(samples, function(x) {
    as.character(.coalesce_scalar(x$date, NA_character_))
  }, character(1))
  ms <- .sample_numbers(samples, "qty")
  midnight <- substr(text, 12, 19) == "00:00:00"
  has_seconds <- any(substr(text, 18, 19) != "00", na.rm = TRUE)
  is_mean <- midnight & (all(midnight) | has_seconds |
    abs(ms - mean(ms[!midnight])) < 0.5)
  keep <- !(is_mean %in% TRUE) & is.finite(ms) & ms > 0
  list(
    text = text[keep], ms = ms[keep], source = .sample_sources(samples)[keep]
  )
}

# The export files that contain HRV. Any export can, whatever its name, and
# searching the text is much faster than parsing it.
.hrv_exports <- function(files) {
  Filter(function(f) {
    text <- readChar(f, file.size(f), useBytes = TRUE)
    any(vapply(.hrv_metrics, function(metric) {
      grepl(paste0("\"", metric, "\""), text, fixed = TRUE, useBytes = TRUE)
    }, logical(1)))
  }, files)
}

#' When each night's sleep began and ended
#'
#' @param health_daily Long health tibble with the \code{sleep_sleepStart}
#'   and \code{sleep_sleepEnd} clock hours.
#' @return Tibble with \code{date} (the morning), \code{from} and \code{to}.
#'   Nights without both times are absent.
#' @keywords internal
.sleep_windows <- function(health_daily) {
  hours <- function(name) {
    d <- health_daily[health_daily$metric == name, c("date", "value")]
    d[!duplicated(d$date) & is.finite(d$value), ]
  }
  w <- dplyr::inner_join(
    hours("sleep_sleepStart"), hours("sleep_sleepEnd"),
    by = "date", suffix = c("_from", "_to")
  )
  # Hours from 18 belong to the evening before the date of the night.
  evening <- w$value_from >= 18
  w$from <- .clock_time(w$date - evening, w$value_from)
  w$to <- .clock_time(w$date, w$value_to)
  w <- w[!is.na(w$from) & !is.na(w$to) & w$from < w$to, ]
  w[, c("date", "from", "to")]
}

# Read as a clock, not as hours after midnight: on the two nights a year
# when the clocks change the two differ by an hour.
.clock_time <- function(date, hours) {
  s <- round(hours * 3600)
  as.POSIXct(
    sprintf("%s %02d:%02d:%02d", date, s %/% 3600, s %/% 60 %% 60, s %% 60),
    format = "%Y-%m-%d %H:%M:%S", tz = .hrv_tz
  )
}

#' One value per night: the mean of ln(measurement) while asleep
#'
#' The window is the night's sleep record. A night without one gets
#' 01:00-05:00, once that has passed: on nights with a record, 0.5 percent
#' of the measurements in those hours were taken awake.
#'
#' @param samples Output of \code{.read_hrv_samples()}.
#' @param windows Output of \code{.sleep_windows()}.
#' @param now The time of the import.
#' @return Tibble with \code{date}, \code{value} (ms, the exponential of the
#'   mean) and \code{source}.
#' @keywords internal
.hrv_night_values <- function(samples, windows, now = Sys.time()) {
  unrecorded <- unique(as.Date(format(samples$at, "%Y-%m-%d")))
  unrecorded <- as.Date(setdiff(unrecorded, windows$date))
  clock <- tibble::tibble(
    date = unrecorded,
    from = .clock_time(unrecorded, rep(1, length(unrecorded))),
    to = .clock_time(unrecorded, rep(5, length(unrecorded)))
  )
  clock <- clock[clock$to <= now, ]
  dplyr::inner_join(
    samples, dplyr::bind_rows(windows, clock),
    by = dplyr::join_by(dplyr::between("at", "from", "to"))
  ) |>
    dplyr::summarise(
      value = exp(mean(log(.data$ms))), source = dplyr::first(.data$source),
      .by = "date"
    )
}

# Replace the HRV rows with night values computed from all measurements, so
# that a whole series always has one definition. Takes about a second.
# `files` are exports to read besides those in metrics/.
.with_hrv_nights <- function(health_daily, files = character(),
                             now = Sys.time()) {
  windows <- .sleep_windows(health_daily)
  metrics_dir <- file.path(.hae_dir(), "metrics")
  exports <- .hrv_exports(unique(c(
    list.files(metrics_dir, pattern = "\\.json$", full.names = TRUE), files
  )))
  for (metric in .hrv_metrics) {
    samples <- .read_hrv_samples(
      file.path(.hae_dir(), "canonical", metric), exports
    )
    if (nrow(samples) == 0) next
    nights <- .hrv_night_values(samples, windows, now)
    nights$metric <- rep(metric, nrow(nights))
    health_daily <- dplyr::bind_rows(
      health_daily[health_daily$metric != metric, ],
      nights[, c("date", "metric", "value", "source")]
    )
  }
  dplyr::arrange(health_daily, .data$date, .data$metric)
}

#' The HRV series that is in use on each date
#'
#' RMSSD from the first night it exists, SDNN before that. A night without
#' RMSSD after the change is missing; it is never filled with SDNN.
#'
#' @param health_daily Long health tibble.
#' @return Tibble with \code{date}, \code{measure} and \code{value} (ms),
#'   in date order.
#' @keywords internal
.hrv_series <- function(health_daily) {
  d <- health_daily[
    health_daily$metric %in% .hrv_metrics & is.finite(health_daily$value) &
      health_daily$value > 0,
  ]
  measure <- names(.hrv_metrics)[match(d$metric, .hrv_metrics)]
  date <- as.Date(d$date)
  start <- min(date[measure == "RMSSD"], as.Date("9999-12-31"))
  out <- tibble::tibble(date = date, measure = measure, value = d$value)
  out <- out[(measure == "RMSSD") == (date >= start), ]
  out[order(out$date), ]
}

# The same data with the HRV rows of one measure only, named "hrv": the
# measure in use on `on_date` (default: the latest). For readers that
# compare a day with the days before it.
.with_one_hrv <- function(health_daily, on_date = NULL) {
  hrv <- .hrv_series(health_daily)
  upto <- if (is.null(on_date)) hrv else hrv[hrv$date <= as.Date(on_date), ]
  hrv <- hrv[hrv$measure == utils::tail(c("", upto$measure), 1), ]
  dplyr::bind_rows(
    health_daily[!health_daily$metric %in% .hrv_metrics, ],
    tibble::tibble(date = hrv$date, metric = "hrv", value = hrv$value)
  )
}

#' Judge each night's HRV: the week's mean against the normal zone
#'
#' The baseline is the 42 days before the 7-day week, within one measure.
#' Until it holds 14 nights there is no judgement (\code{hrv_z} is NA).
#'
#' @param health_daily Long health tibble.
#' @return Tibble with one row per night: \code{date}, \code{hrv_measure},
#'   \code{hrv_ms} (the night), \code{hrv_7d}, \code{hrv_base},
#'   \code{hrv_low} and \code{hrv_high} (the normal zone), all in ms, and
#'   \code{hrv_z}, the week's distance from the baseline in SD of ln(ms).
#' @keywords internal
.hrv_assessment <- function(health_daily) {
  s <- .hrv_series(health_daily)
  ln <- log(s$value)
  stats <- vapply(seq_len(nrow(s)), function(i) {
    age <- as.numeric(s$date[i] - s$date)
    same <- s$measure == s$measure[i]
    week <- ln[same & age >= 0 & age < 7]
    base <- ln[same & age >= 7 & age < 7 + .hrv_baseline_days]
    enough <- length(base) >= .hrv_baseline_min
    c(
      if (length(week) >= .hrv_week_min) mean(week) else NA,
      if (enough) mean(base) else NA,
      if (enough) stats::sd(base) else NA
    )
  }, numeric(3))
  week <- stats[1, ]
  base <- stats[2, ]
  sd <- ifelse(stats[3, ] > 0, stats[3, ], NA)
  tibble::tibble(
    date = s$date, hrv_measure = s$measure, hrv_ms = s$value,
    hrv_7d = exp(week), hrv_base = exp(base),
    hrv_low = exp(base - .hrv_zone_sd * sd),
    hrv_high = exp(base + .hrv_zone_sd * sd),
    hrv_z = (week - base) / sd
  )
}
