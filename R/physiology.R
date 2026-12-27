# Physiological parameters: HRmax, HRrest, and Apple Watch resting HR import

# Internal helper: resolve the resting HR cache path.
# Uses $TRANING_DATA/cache/resting_hr.RData by default.
.rhr_cache_path <- function(cache_path = NULL) {
  if (!is.null(cache_path)) {
    return(cache_path)
  }
  data_root <- Sys.getenv("TRANING_DATA", unset = NA_character_)
  if (is.na(data_root) || nchar(data_root) == 0) {
    warning("TRANING_DATA env var not set — cannot resolve cache path")
    return(NULL)
  }
  file.path(data_root, "cache", "resting_hr.RData")
}

#' Import resting heart rate from Apple Watch CSV export
#'
#' Reads the Vilo_hjartfrekvens.csv, filters out non-Apple Watch sources
#' (removes "Connect" entries), removes physiological outliers, and returns
#' a clean daily time series with one row per day.
#'
#' Sources retained: rows whose Source contains "kankad" or "Apple Watch".
#' Sources removed: rows whose Source contains "Connect".
#'
#' When multiple readings exist for the same calendar day, the minimum value
#' is kept (resting heart rate is the lowest reliable reading of the day).
#'
#' @param csv_path Path to Vilo_hjartfrekvens.csv
#' @return Tibble with columns: date (Date), rhr (numeric, bpm),
#'   source (character). Returns an empty tibble with a warning if the file
#'   does not exist.
#' @export
import_resting_hr <- function(csv_path) {
  if (!file.exists(csv_path)) {
    warning("Resting HR CSV not found: ", csv_path)
    return(tibble::tibble(
      date   = as.Date(character(0)),
      rhr    = numeric(0),
      source = character(0)
    ))
  }

  message("Reading resting HR data from: ", csv_path)

  raw <- utils::read.csv(
    csv_path,
    stringsAsFactors = FALSE,
    check.names      = FALSE,
    encoding         = "UTF-8"
  )

  # Normalise column names: the CSV has "Date/Time", "Vilo hjärtfrekvens (count/min)", "Source"
  colnames(raw) <- c("datetime_str", "bpm", "source_raw")

  result <- raw %>%
    # Trim whitespace from source field (entries like "kankad " have trailing space)
    dplyr::mutate(source_raw = stringr::str_trim(source_raw)) %>%
    # Keep only Apple Watch sources; drop Garmin Connect entries
    dplyr::filter(
      stringr::str_detect(source_raw, "kankad|Apple Watch"),
      !stringr::str_detect(source_raw, "Connect")
    ) %>%
    # Remove physiological outliers
    dplyr::filter(bpm >= 30, bpm <= 100) %>%
    # Parse datetime to date
    dplyr::mutate(
      date = as.Date(datetime_str)
    ) %>%
    # One row per day: keep the minimum (lowest = most resting)
    dplyr::group_by(date) %>%
    dplyr::slice_min(order_by = bpm, n = 1, with_ties = FALSE) %>%
    dplyr::ungroup() %>%
    dplyr::select(date, rhr = bpm, source = source_raw) %>%
    dplyr::arrange(date)

  message(
    "Imported ", nrow(result), " daily resting HR observations ",
    "(", format(min(result$date)), " to ", format(max(result$date)), ")"
  )

  result
}

#' Get HRmax estimate
#'
#' Returns HRmax using the first available source in this priority order:
#' \enumerate{
#'   \item \code{HR_MAX} environment variable (explicit override).
#'   \item Data-driven: 98th percentile of \code{garmin_maxHR} from
#'     sessions matching \code{sport} that are longer than 20 min,
#'     when \code{summaries} is non-NULL and contains the column.
#'   \item \code{BIRTH_YEAR} environment variable + Tanaka formula
#'     (208 - 0.7 * age) — same source as \code{\link{get_hr_max_at}},
#'     so a consistent estimate is produced when only birth year is
#'     configured.
#'   \item \code{AGE} environment variable + Tanaka formula.
#'   \item Fallback: 185 bpm with a warning.
#' }
#'
#' @param summaries Summaries tibble, optionally with a \code{garmin_maxHR}
#'   column (added by \code{add_my_columns()}). May be \code{NULL}.
#' @param sport Sport bucket used for the data-driven estimate
#'   (default \code{"running"}). Different sports may have different
#'   max-HR ceilings — cycling typically lower than running — so passing
#'   the relevant sport gives a more representative estimate.
#' @return Numeric scalar (beats per minute)
#' @export
get_hr_max <- function(summaries = NULL, sport = "running") {
  # 1. Explicit env var takes priority
  hr_max_env <- suppressWarnings(as.numeric(Sys.getenv("HR_MAX", unset = "")))
  if (!is.na(hr_max_env) && hr_max_env > 0) {
    return(hr_max_env)
  }

  # 2. Data-driven: 98th percentile of garmin_maxHR from sessions > 20 min
  if (!is.null(summaries) && "garmin_maxHR" %in% colnames(summaries)) {
    max_hr_vals <- .filter_sport(summaries, sport) %>%
      dplyr::filter(
        # duration is a difftime (typically in minutes from trackeR)
        as.numeric(duration, units = "mins") > 20
      ) %>%
      dplyr::pull(garmin_maxHR) %>%
      as.numeric()

    max_hr_vals <- max_hr_vals[!is.na(max_hr_vals) & max_hr_vals > 0]

    if (length(max_hr_vals) >= 10) {
      estimate <- stats::quantile(max_hr_vals, probs = 0.98, names = FALSE)
      message("HRmax estimated from data (98th percentile): ", round(estimate), " bpm")
      return(round(estimate))
    }
  }

  # 3. BIRTH_YEAR + Tanaka formula (preferred — same source as get_hr_max_at)
  birth_year <- suppressWarnings(
    as.numeric(Sys.getenv("BIRTH_YEAR", unset = ""))
  )
  if (!is.na(birth_year) && birth_year > 1900) {
    age <- as.numeric(format(Sys.Date(), "%Y")) - birth_year
    estimate <- 208 - 0.7 * age
    return(round(estimate))
  }

  # 4. AGE env var (snapshot — doesn't decline over time)
  age_env <- suppressWarnings(as.numeric(Sys.getenv("AGE", unset = "")))
  if (!is.na(age_env) && age_env > 0) {
    estimate <- 208 - 0.7 * age_env
    message(
      "HRmax estimated via Tanaka formula (age=", age_env, "): ",
      round(estimate), " bpm"
    )
    return(round(estimate))
  }

  # 5. Ultimate fallback
  warning(
    "HRmax could not be determined (set HR_MAX, BIRTH_YEAR or AGE env ",
    "var, or provide summaries with garmin_maxHR). ",
    "Returning 185 bpm as default."
  )
  185
}

# Daily resting heart rate: the series in health_daily, preceded by
# resting_hr.RData (the old CSV export) for dates before it begins. NULL
# reads health_daily from its cache, so that a caller without health data at
# hand still gets the measured baseline.
#
# Same screening as import_resting_hr(): Garmin Connect values and values
# outside 30-100 bpm are not a resting pulse (Connect rows of 125-133 bpm
# occur).
.resting_hr_series <- function(health_daily = NULL) {
  if (is.null(health_daily) && nzchar(Sys.getenv("TRANING_DATA"))) {
    health_daily <- load_health_data()
  }
  series <- tibble::tibble(date = as.Date(character(0)), rhr = numeric(0))
  if (!is.null(health_daily) && nrow(health_daily) > 0) {
    series <- health_daily %>%
      dplyr::filter(
        .data$metric == "resting_heart_rate",
        .data$value >= 30, .data$value <= 100,
        !stringr::str_detect(dplyr::coalesce(.data$source, ""), "Connect")
      ) %>%
      dplyr::transmute(date = .data$date, rhr = .data$value)
  }
  history <- load_resting_hr()
  if (!is.null(history)) {
    if (nrow(series) > 0) history <- history[history$date < min(series$date), ]
    series <- dplyr::bind_rows(history[, c("date", "rhr")], series)
  }
  series
}

#' Get resting heart rate for a given date or date vector
#'
#' Returns time-varying HRrest: the mean of the measured resting heart rate
#' over the 30 days preceding each target date. Dates with no measurement in
#' that window get the \code{HR_REST} env var, or else 50 bpm. That is
#' expected for the years before the first measurement; a warning is given
#' when it happens because the series is missing or has ended.
#'
#' @param date Date vector (Date or character "YYYY-MM-DD"). Can be length > 1.
#' @param rhr_data Optional tibble with \code{date} and \code{rhr}, e.g. from
#'   \code{import_resting_hr()}. Used as it is when supplied.
#' @param health_daily Optional tibble from \code{load_health_data()} to take
#'   the series from. If both are \code{NULL} it is read from the cache.
#' @return Numeric vector of the same length as \code{date} (bpm).
#' @export
get_hr_rest <- function(date, rhr_data = NULL, health_daily = NULL) {
  date <- as.Date(date)
  if (is.null(rhr_data)) rhr_data <- .resting_hr_series(health_daily)

  # Determine fallback value from env var or fixed default
  fallback_env <- suppressWarnings(as.numeric(Sys.getenv("HR_REST", unset = "")))
  fallback <- if (!is.na(fallback_env) && fallback_env > 0) fallback_env else 50

  # Compute the backward-looking 30-day rolling mean per *unique* date,
  # then map back to the requested vector. Callers like compute_trimp
  # pass one date per session — often multiple sessions per day — so
  # the previous per-element loop redid the same window-mean for every
  # session on the same date.
  uniq <- sort(unique(date))
  # Each window is found by binary search: comparing the whole series for every
  # date was most of the run time of compute_trimp().
  known <- rhr_data[!is.na(rhr_data$date), ]
  known <- known[order(known$date), ]
  days <- as.numeric(known$date)
  after <- findInterval(as.numeric(uniq) - 1, days)
  before <- findInterval(as.numeric(uniq) - 30, days, left.open = TRUE)
  uniq_vals <- vapply(seq_along(uniq), function(i) {
    mean(known$rhr[before[i] + seq_len(after[i] - before[i])], na.rm = TRUE)
  }, numeric(1))

  missing <- is.nan(uniq_vals)
  uniq_vals[missing] <- fallback
  # -Inf for an empty series, so that every date is past its end.
  last <- if (nrow(rhr_data) == 0) -Inf else as.numeric(max(rhr_data$date))
  past_end <- uniq[missing & as.numeric(uniq) > last]
  if (length(past_end) > 0) {
    warning(
      "Vilopuls saknas: reservv\u00e4rdet ", fallback, " slag/min anv\u00e4nds f\u00f6r ",
      length(past_end), " datum (", min(past_end), " till ", max(past_end), ").",
      call. = FALSE
    )
  }

  uniq_vals[match(date, uniq)]
}

#' Get time-varying HRmax for a date vector
#'
#' Returns HRmax that declines with age, using one of these strategies:
#' \enumerate{
#'   \item \code{HR_MAX} env var → fixed value for all dates (user override)
#'   \item \code{BIRTH_YEAR} env var + Tanaka formula (208 - 0.7 * age)
#'   \item \code{garmin_maxHR} data → linear fit of yearly 98th percentile,
#'     extrapolated for years without data
#'   \item Fallback: fixed 185 bpm with warning
#' }
#'
#' @param date Date vector (Date or character).
#' @param summaries Optional summaries tibble with \code{garmin_maxHR}.
#' @param sport Sport bucket used for the data-driven estimate
#'   (default \code{"running"}).
#' @return Numeric vector of same length as \code{date} (bpm, rounded).
#' @export
get_hr_max_at <- function(date, summaries = NULL, sport = "running") {
  date <- as.Date(date)

  # 1. Explicit override → fixed for all dates
  hr_max_env <- suppressWarnings(as.numeric(Sys.getenv("HR_MAX", unset = "")))
  if (!is.na(hr_max_env) && hr_max_env > 0) {
    return(rep(hr_max_env, length(date)))
  }

  target_years <- as.numeric(format(date, "%Y"))

  # 2. BIRTH_YEAR + Tanaka formula (preferred — simple and physiologically sound)
  birth_year <- suppressWarnings(
    as.numeric(Sys.getenv("BIRTH_YEAR", unset = ""))
  )
  if (!is.na(birth_year) && birth_year > 1900) {
    ages <- target_years - birth_year
    result <- round(208 - 0.7 * ages)
    return(result)
  }

  # 3. Data-driven: yearly 98th percentile with linear fit
  if (!is.null(summaries) && "garmin_maxHR" %in% colnames(summaries)) {
    yearly <- .filter_sport(summaries, sport) %>%
      dplyr::filter(
        as.numeric(duration, units = "mins") > 20
      ) %>%
      dplyr::mutate(
        year     = as.numeric(format(sessionStart, "%Y")),
        max_hr_v = as.numeric(garmin_maxHR)
      ) %>%
      dplyr::filter(!is.na(max_hr_v), max_hr_v > 0) %>%
      dplyr::group_by(year) %>%
      dplyr::filter(dplyr::n() >= 5) %>%
      dplyr::summarise(
        hr_max = stats::quantile(max_hr_v, probs = 0.98, names = FALSE),
        .groups = "drop"
      )

    if (nrow(yearly) >= 2) {
      fit <- stats::lm(hr_max ~ year, data = yearly)
      predicted <- stats::predict(fit,
        newdata = data.frame(year = target_years)
      )
      return(round(pmax(predicted, 150)))
    }
  }

  # 4. AGE env → snapshot (not ideal for 20-year span)
  age_env <- suppressWarnings(as.numeric(Sys.getenv("AGE", unset = "")))
  if (!is.na(age_env) && age_env > 0) {
    estimate <- round(208 - 0.7 * age_env)
    return(rep(estimate, length(date)))
  }

  # 5. Fallback
  warning(
    "Kan inte ber\u00e4kna tidsvarierande HRmax. ",
    "S\u00e4tt BIRTH_YEAR i .Renviron (t.ex. BIRTH_YEAR=1980)."
  )
  rep(185, length(date))
}

#' Cache resting HR data to an RData file
#'
#' Saves the tibble returned by \code{import_resting_hr()} so subsequent
#' calls to \code{get_hr_rest()} can load it without re-reading the CSV.
#'
#' @param rhr_data Tibble from \code{import_resting_hr()}
#' @param cache_path Path to save to. Defaults to
#'   \code{$TRANING_DATA/cache/resting_hr.RData}.
#' @return Invisibly returns \code{cache_path}.
#' @export
save_resting_hr <- function(rhr_data, cache_path = NULL) {
  cache_path <- .rhr_cache_path(cache_path)
  if (is.null(cache_path)) {
    warning("Cannot save resting HR cache: no path resolved")
    return(invisible(NULL))
  }
  cache_dir <- dirname(cache_path)
  if (!dir.exists(cache_dir)) {
    dir.create(cache_dir, recursive = TRUE)
    message("Created cache directory: ", cache_dir)
  }
  save_atomic(rhr_data, file = cache_path)
  message("Resting HR cache saved to: ", cache_path)
  invisible(cache_path)
}

#' Load cached resting HR data
#'
#' Loads the tibble previously saved by \code{save_resting_hr()}.
#'
#' @param cache_path Path to load from. Defaults to
#'   \code{$TRANING_DATA/cache/resting_hr.RData}.
#' @return Tibble (as from \code{import_resting_hr()}), or \code{NULL} if the
#'   cache file does not exist.
#' @export
load_resting_hr <- function(cache_path = NULL) {
  cache_path <- .rhr_cache_path(cache_path)
  if (is.null(cache_path) || !file.exists(cache_path)) {
    return(NULL)
  }
  env <- new.env(parent = emptyenv())
  load(cache_path, envir = env)
  if (exists("rhr_data", envir = env)) {
    return(env$rhr_data)
  }
  warning("Cache file exists but does not contain rhr_data object: ", cache_path)
  NULL
}
