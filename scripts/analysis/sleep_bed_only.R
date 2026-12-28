#!/usr/bin/env Rscript
# Nights whose sleep is only the time in bed.
#
#   Rscript --vanilla scripts/analysis/sleep_bed_only.R CACHE_DIR
#
# Run from the repository root, with TRANING_DATA set for the exception file.
# Reads health_daily.RData and sleep_candidates.RData in CACHE_DIR, writes
# nothing. A record "without sleep measured" has no stages, no asleep and time
# in bed; its total is either the time in bed or a figure of its own.

suppressMessages(devtools::load_all(".", quiet = TRUE))
dir <- commandArgs(TRUE)[1]
load(file.path(dir, "health_daily.RData"))
load(file.path(dir, "sleep_candidates.RData"))

# One row per record: date, source, total, inBed, whether sleep was measured.
records <- function(d) {
  d <- d[grepl("^sleep_", d$metric), ]
  d$record <- paste(d$record_of, d$date, d$source, sep = "|")
  r <- dplyr::distinct(d, .data$record, .data$date, .data$source, .data$record_of)
  for (m in c("totalSleep", "inBed", "asleep", "core", "deep", "rem")) {
    r[[m]] <- dplyr::coalesce(.sleep_values(d, r$record, paste0("sleep_", m)), 0)
  }
  none <- r$core + r$deep + r$rem == 0 & r$asleep == 0 & r$inBed > 0
  r$kind <- ifelse(!none, "measured",
    ifelse(r$totalSleep >= r$inBed - 0.02, "total = bed",
      ifelse(r$totalSleep > 0, "own total below bed", "no total")
    )
  )
  r
}

raw <- .sleep_from_segments(sleep_parts$segments)
raw$record_of <- rep("raw", nrow(raw))
aggregated <- sleep_parts$aggregates
aggregated$record_of <- aggregated$version
candidates <- records(dplyr::bind_rows(raw, aggregated))
candidates$format <- ifelse(candidates$record_of == "raw", "raw", "aggregate")
cat("== Candidates by format and kind\n")
print(table(candidates$format, candidates$kind))

chosen <- health_daily
chosen$record_of <- "cache"
chosen <- records(chosen)
chosen$year <- format(chosen$date, "%Y")
cat("\n== Chosen nights by kind\n")
print(table(chosen$kind))
bed <- chosen[chosen$kind != "measured", ]
cat("\n== Chosen without measured sleep, by kind, source and year\n")
print(stats::addmargins(table(paste(bed$kind, bed$source, sep = " / "), bed$year)))

measured <- candidates[candidates$kind == "measured" & candidates$totalSleep > 0, ]
key <- function(d) paste(d$date, d$source)
lost <- bed[bed$kind == "total = bed" & key(bed) %in% key(measured), ]
any_source <- bed[bed$kind == "total = bed" & bed$date %in% measured$date, ]
cat("\n== Total is the time in bed although the same source measured sleep:", nrow(lost), "\n")
cat("== ... although any source measured sleep:", nrow(any_source), "\n")
show <- function(x) {
  if (nrow(x) == 0 || nrow(x) >= 50) {
    return(invisible())
  }
  x$measured <- vapply(seq_len(nrow(x)), function(i) {
    m <- measured[measured$date == x$date[i], ]
    paste(sprintf("%s %.1f", m$source, m$totalSleep), collapse = ", ")
  }, "")
  print(as.data.frame(x[c("date", "source", "kind", "totalSleep", "inBed", "measured")]), digits = 3)
}
show(lost)
cat("\n== Chosen nights with total = bed\n")
show(bed[bed$kind == "total = bed", ])
