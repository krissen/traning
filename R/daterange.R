# Date range parsing and filtering

#' Parse a flexible date expression into a Date object
#'
#' Supported formats:
#' \itemize{
#'   \item \code{"2023"} — start of year (2023-01-01)
#'   \item \code{"2023-03"} — start of month (2023-03-01)
#'   \item \code{"2023-03-04"} — exact date
#'   \item \code{"-3w"} — 3 weeks before reference
#'   \item \code{"-1y"} — 1 year before reference
#'   \item \code{"-6m"} — 6 months before reference
#'   \item \code{"-10d"} — 10 days before reference
#'   \item \code{"3m"} — 3 months after reference (span expression)
#'   \item \code{"1y"} — 1 year after reference (span expression)
#' }
#'
#' @param expr Character string, a date expression.
#' @param reference Date, the reference date for relative expressions. Defaults to \code{Sys.Date()}.
#' @param end Logical. \code{TRUE} when the expression ends a period: a bare
#'   year or month then means its last day.
#' @return A \code{Date} object.
#' @export
parse_date_expr <- function(expr, reference = Sys.Date(), end = FALSE) {
  if (!nzchar(expr)) {
    stop(
      "Invalid date expression: empty string. ",
      "Valid formats: '2023', '2023-03', '2023-03-04', '-3w', '-1y', '-6m', '-10d', '3m', '1y'"
    )
  }

  # Relative expressions: optional leading minus, number, unit
  if (grepl("^-?[0-9]+(d|w|m|y)$", expr)) {
    negative <- grepl("^-", expr)
    clean <- sub("^-", "", expr)
    n <- as.integer(sub("(d|w|m|y)$", "", clean))
    unit <- sub("^[0-9]+", "", clean)

    delta <- switch(unit,
      d = lubridate::days(n),
      w = lubridate::weeks(n),
      m = lubridate::period(n, "month"),
      y = lubridate::years(n)
    )

    if (negative) {
      return(as.Date(reference - delta))
    } else {
      return(as.Date(reference + delta))
    }
  }

  # Absolute: year only
  if (grepl("^[0-9]{4}$", expr)) {
    return(as.Date(paste0(expr, if (end) "-12-31" else "-01-01")))
  }

  # Absolute: year-month
  if (grepl("^[0-9]{4}-[0-9]{2}$", expr)) {
    first <- as.Date(paste0(expr, "-01"))
    if (end) {
      return(seq(first, by = "month", length.out = 2)[2] - 1)
    }
    return(first)
  }

  # Absolute: year-month-day
  if (grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", expr)) {
    parsed <- as.Date(expr)
    if (is.na(parsed)) {
      stop("Invalid date expression: '", expr, "' could not be parsed as a date.")
    }
    return(parsed)
  }

  stop(
    "Invalid date expression: '", expr, "'. ",
    "Valid formats: '2023', '2023-03', '2023-03-04', '-3w', '-1y', '-6m', '-10d', '3m', '1y'"
  )
}

#' Build a date range from CLI flag values
#'
#' Returns a list with \code{from} and \code{to} as \code{Date} objects or \code{NULL}.
#'
#' @param after Character string or NULL. Start of range (inclusive). Parsed by \code{parse_date_expr()}.
#' @param before Character string or NULL. Last day of the range (inclusive). A
#'   year or month means its last day. Parsed by \code{parse_date_expr()}.
#' @param span Character string or NULL. Duration from \code{after}. Requires \code{after};
#'   incompatible with \code{before}. E.g. \code{"3m"}, \code{"1y"}.
#' @return A list with elements \code{from} (Date or NULL) and \code{to} (Date or NULL).
#' @export
build_date_range <- function(after = NULL, before = NULL, span = NULL) {
  if (!is.null(span) && !is.null(before)) {
    stop("--span and --before are mutually exclusive")
  }
  if (!is.null(span) && is.null(after)) {
    stop("--span requires --after")
  }

  from <- if (!is.null(after)) parse_date_expr(after) else NULL
  to <- if (!is.null(before)) parse_date_expr(before, end = TRUE) else NULL

  if (!is.null(span)) {
    # Both ends are part of the range, so a span ends the day before.
    to <- parse_date_expr(span, reference = from) - 1
  }

  if (!is.null(from) && !is.null(to) && from > to) {
    warning("Date range is empty: 'from' (", from, ") is after 'to' (", to, ")")
  }

  list(from = from, to = to)
}

# The calendar day of each value: a session time in its own time zone (never
# UTC, which as.Date() would pick and which moves sessions near midnight).
.calendar_day <- function(x) {
  if (inherits(x, "POSIXt")) as.Date(x, tz = lubridate::tz(x)) else as.Date(x)
}

# TRUE where x falls in the period. Both ends are calendar days and both are
# part of the period; NULL leaves an end open. Every end date in the package
# is applied here.
.in_period <- function(x, from = NULL, to = NULL) {
  day <- .calendar_day(x)
  keep <- !is.na(day)
  if (!is.null(from)) keep <- keep & day >= as.Date(from)
  if (!is.null(to)) keep <- keep & day <= as.Date(to)
  keep
}

#' Filter a data frame by a date range on a given column
#'
#' Single source of truth for date-window filtering. Both \code{from} and
#' \code{to} are calendar days and both are included, whether \code{date_col}
#' holds dates or session times. See \code{docs/dev/filter-consistency.md}.
#'
#' @param summaries A tibble with a date-like column named \code{date_col}.
#' @param date_range A list with \code{from} and \code{to} elements, as returned by
#'   \code{build_date_range()}. Either element may be \code{NULL}.
#' @param date_col Character, name of the date-like column to filter on.
#'   Defaults to \code{"sessionStart"}.
#' @return The filtered tibble.
#' @export
filter_by_daterange <- function(summaries, date_range, date_col = "sessionStart") {
  from <- date_range$from
  to <- date_range$to
  if (is.null(from) && is.null(to)) {
    return(summaries)
  }
  dplyr::filter(summaries, .in_period(.data[[date_col]], from, to))
}

# Filter a data frame by date range on date_col, or fall back to the last
# n rows (by date_col) when no from/to bound was given. Always returns
# rows ordered newest first — callers display top-to-bottom.
.filter_or_tail <- function(data, n, from, to, date_col) {
  if (!is.null(from) || !is.null(to)) {
    data <- filter_by_daterange(data, list(from = from, to = to), date_col = date_col)
  } else {
    data <- utils::tail(data, n = n)
  }
  dplyr::arrange(data, dplyr::desc(.data[[date_col]]))
}
