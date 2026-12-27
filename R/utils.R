# Shared utility functions

#' @importFrom rlang %||%
NULL

#' @importFrom dplyr %>%
NULL

# --- Output defaults from environment ----------------------------------------

#' Read output defaults from environment variables
#'
#' Reads \code{TRANING_OUTPUT_DIR}, \code{TRANING_PLOT_FORMAT},
#' \code{TRANING_TABLE_FORMAT}, and \code{TRANING_OPEN} from the environment.
#' These can be set in \code{.Renviron}.
#'
#' @return A list with elements: \code{output_dir}, \code{plot_format},
#'   \code{table_format}, \code{open}.
#' @export
get_output_defaults <- function() {
  traning_data <- Sys.getenv("TRANING_DATA", "")
  list(
    output_dir = Sys.getenv(
      "TRANING_OUTPUT_DIR",
      file.path(traning_data, "output")
    ),
    plot_format = Sys.getenv("TRANING_PLOT_FORMAT", "pdf"),
    table_format = Sys.getenv("TRANING_TABLE_FORMAT", "csv"),
    open = tolower(Sys.getenv("TRANING_OPEN", "true")) %in%
      c("true", "1", "yes")
  )
}

# --- File opening ------------------------------------------------------------

#' Open a file with the system default application
#' @param path Character. File path.
#' @export
open_file <- function(path) {
  sys <- Sys.info()[["sysname"]]
  cmd <- switch(sys,
    Darwin  = "open",
    Linux   = "xdg-open",
    Windows = "start",
    "open"
  )
  system2(cmd, shQuote(path), wait = FALSE)
}

# --- Plot output -------------------------------------------------------------

#' Save a ggplot to file
#'
#' When \code{output} is provided, saves to that path (format inferred from
#' extension).  When \code{output} is NULL, auto-generates a path using
#' \code{default_name}, the current timestamp, and the format from
#' \code{TRANING_PLOT_FORMAT} (default: \code{"pdf"}).
#'
#' @param p A ggplot2 object.
#' @param output Character path or NULL.  If NULL, auto-generates a path.
#' @param default_name Character.  Base name for auto-generated filename.
#' @param format Character or NULL.  Override format (e.g. \code{"png"}).
#'   When NULL, inferred from \code{output} extension or env default.
#' @param open Logical or NULL.  Open file after saving.  When NULL, uses
#'   \code{TRANING_OPEN} env var (default TRUE).
#' @param width Numeric.  Plot width in inches.  Default 10.
#' @param height Numeric.  Plot height in inches.  Default 6.
#' @return The output path (invisibly).
#' @export
save_plot <- function(p, output = NULL, default_name = "plot",
                      format = NULL, open = NULL, width = 10, height = 6) {
  defaults <- get_output_defaults()

  if (is.null(open)) open <- defaults$open
  if (is.null(format)) format <- defaults$plot_format

  if (is.null(output)) {
    out_dir <- file.path(defaults$output_dir, "plots")
    if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
    output <- file.path(
      out_dir,
      paste0(
        default_name, "_", format(Sys.time(), "%Y%m%d_%H%M%S"),
        ".", format
      )
    )
  }

  ggplot2::ggsave(output, plot = p, width = width, height = height)
  cat("Sparad:", output, "\n")
  if (open) open_file(output)
  invisible(output)
}

# --- Table output ------------------------------------------------------------

#' Save a table (tibble/data.frame) to file
#'
#' Supports CSV, JSON, JSONL, and XLSX formats.  When \code{output} is NULL,
#' auto-generates a path using \code{default_name} and the format from
#' \code{TRANING_TABLE_FORMAT} (default: \code{"csv"}).
#'
#' @param tbl A data.frame or tibble.
#' @param output Character path or NULL.  If NULL, auto-generates a path.
#' @param default_name Character.  Base name for auto-generated filename.
#' @param format Character or NULL.  One of \code{"csv"}, \code{"json"},
#'   \code{"jsonl"}, \code{"xlsx"}.  When NULL, inferred from \code{output}
#'   extension or \code{TRANING_TABLE_FORMAT} env var.
#' @param open Logical or NULL.  Open file after saving.
#' @return The output path (invisibly).
#' @export
save_table <- function(tbl, output = NULL, default_name = "table",
                       format = NULL, open = NULL) {
  defaults <- get_output_defaults()

  if (is.null(open)) open <- defaults$open
  if (is.null(format) && !is.null(output)) {
    format <- tolower(tools::file_ext(output))
  }
  if (is.null(format) || format == "") format <- defaults$table_format

  if (is.null(output)) {
    out_dir <- file.path(defaults$output_dir, "tables")
    if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
    output <- file.path(
      out_dir,
      paste0(
        default_name, "_", format(Sys.time(), "%Y%m%d_%H%M%S"),
        ".", format
      )
    )
  }

  switch(format,
    csv = utils::write.csv(tbl, output, row.names = FALSE),
    json = {
      json_str <- jsonlite::toJSON(tbl, pretty = TRUE, auto_unbox = TRUE)
      writeLines(json_str, output)
    },
    jsonl = {
      lines <- apply(tbl, 1, function(row) {
        jsonlite::toJSON(as.list(row), auto_unbox = TRUE)
      })
      writeLines(lines, output)
    },
    xlsx = {
      if (!requireNamespace("writexl", quietly = TRUE)) {
        stop(
          "Paketet 'writexl' krävs för XLSX-export. ",
          "Installera med: install.packages('writexl')"
        )
      }
      writexl::write_xlsx(tbl, output)
    },
    stop("Okänt format: '", format, "'. Välj csv, json, jsonl eller xlsx.")
  )

  cat("Sparad:", output, "\n")
  if (open) open_file(output)
  invisible(output)
}

# --- Atomic save -------------------------------------------------------------

#' Atomically save R objects to a file
#'
#' Wraps \code{base::save()} with a write-then-rename pattern so concurrent
#' readers never observe a half-written file. Writes to \code{<file>.tmp} and
#' then renames atomically (POSIX guarantee on the same filesystem). On rename
#' failure the partial temp file is removed.
#'
#' @param ... Objects to save (passed through to \code{save()}).
#' @param file Destination path.
#' @param envir Environment to look up names in (default: caller).
#' @return The destination path (invisibly).
#' @export
save_atomic <- function(..., file, envir = parent.frame()) {
  # Forced here: parent.frame() would resolve differently inside the closure.
  force(envir)
  .write_atomic(file, function(tmp) save(..., file = tmp, envir = envir))
}

# Call write(tmp) and rename the result onto `file`, so that a reader sees
# either the old file or the new one.
.write_atomic <- function(file, write) {
  tmp <- paste0(file, ".tmp.", Sys.getpid())
  on.exit(if (file.exists(tmp)) unlink(tmp), add = TRUE)
  write(tmp)
  if (!file.rename(tmp, file)) {
    stop("save_atomic: rename failed for ", file)
  }
  invisible(file)
}

# --- Locale-independent Swedish names ----------------------------------------

# Use these instead of month.name / format(..., "%B") in user-facing strings.
# The systemd-launched Shiny renderer runs in C locale, where R's built-in
# month.name is English ("May") even when the rest of the prose is Swedish.
.swedish_months <- c(
  "januari", "februari", "mars", "april", "maj", "juni",
  "juli", "augusti", "september", "oktober", "november",
  "december"
)

# --- Utility -----------------------------------------------------------------

#' Format a decimal number for Swedish prose
#'
#' Swedish writes decimals with a comma. Every number a human reads in
#' a notification, a CLI report or a dashboard label goes through this
#' one function, so no sentence can end up mixing "26.0 km" with
#' "9,8 h" — and so the next prose surface added doesn't have to
#' rediscover the convention.
#'
#' Deliberately \strong{not} for machine-read output. Anything written
#' to JSON, a log line, a filename or a CSV keeps the decimal point: a
#' comma there breaks parsing. The boundary is "text a human reads".
#'
#' Integers and percentages are unaffected — call it only where a
#' decimal is actually rendered.
#'
#' @param x Numeric (scalar or vector).
#' @param digits Decimals to keep (default 1).
#' @param signed Prefix a plus sign for positive values (used for
#'   deltas such as the CTL trend).
#' @param trim_zero Drop a trailing zero decimal, so 7 renders as "7"
#'   rather than "7,0". Matches what \code{round()} did at call sites
#'   that used to interpolate the number directly, keeping this a
#'   change of separator only.
#' @return Character of the same length as \code{x}; \code{NA_character_}
#'   where \code{x} is not finite.
#' @export
fmt_dec_sv <- function(x, digits = 1, signed = FALSE, trim_zero = FALSE) {
  x <- as.numeric(x)
  fmt <- paste0("%", if (signed) "+" else "", ".", digits, "f")
  out <- rep(NA_character_, length(x))
  ok <- is.finite(x)
  if (any(ok)) {
    out[ok] <- sub(".", ",", sprintf(fmt, x[ok]), fixed = TRUE)
    if (trim_zero) {
      # Strip trailing zeros inside the decimal part only, then a bare
      # trailing comma: "170,0" → "170", "26,50" → "26,5", "7,2" → "7,2".
      out[ok] <- sub("(,[0-9]*?)0+$", "\\1", out[ok])
      out[ok] <- sub(",$", "", out[ok])
    }
  }
  out
}

#' Convert a decimal-minutes scalar to M:SS format
#'
#' Scalar in, character scalar out. Vector input is rejected with an
#' error rather than silently misbehaving (the previous implementation
#' relied on \code{is.na()} / \code{is.finite()} producing scalar
#' booleans for the if-clause).
#'
#' @param myint Numeric scalar, minutes as decimal (e.g. \code{5.5}).
#'   May also be \code{NA}, \code{NaN}, \code{Inf} or \code{numeric(0)}.
#' @return Character scalar in \code{"M:SS"} format, or \code{"—"} when
#'   \code{myint} is missing, non-finite, empty, or so large that
#'   \code{as.integer(myint*60)} would overflow.
#' @export
dec_to_mmss <- function(myint) {
  # Empty input → dash. Vector input → error (was a silent failure mode
  # before: is.na(c(1,NA)) returns c(FALSE,TRUE) and the if-clause warns).
  if (length(myint) == 0) {
    return("—")
  }
  if (length(myint) > 1) {
    stop("dec_to_mmss() expects a scalar; got length ", length(myint))
  }
  if (is.na(myint) || !is.finite(myint)) {
    return("—")
  }
  # Guard against integer overflow when a stray bad row in the cache
  # produces an astronomical pace value (e.g. avgPaceMoving = 2.4e11
  # has occurred in legacy cycling rows). as.integer(x*60) silently
  # coerces overflow to NA, which the if-clause below can't evaluate.
  total_secs <- myint * 60
  if (abs(total_secs) > .Machine$integer.max) {
    return("—")
  }
  secs <- as.integer(total_secs)
  # Minutes are not wrapped at 60: a 139-minute run is "139:21", not "19:21".
  sprintf("%d:%02d", secs %/% 60L, secs %% 60L)
}

# A duration in minutes as M:SS, or H:MM:SS from one hour.
.fmt_duration <- function(mins) {
  if (!isTRUE(mins >= 60) || !is.finite(mins)) {
    return(as.character(dec_to_mmss(mins)))
  }
  secs <- as.integer(mins * 60)
  sprintf("%d:%02d:%02d", secs %/% 3600L, secs %/% 60L %% 60L, secs %% 60L)
}
