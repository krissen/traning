#!/usr/bin/env Rscript
# Measure, and optionally repair, which recording sits on which session in a
# workout cache.
#
#   Rscript scripts/myruns_pairing.R [CACHE_DIR] [--apply]
#
# CACHE_DIR defaults to $TRANING_DATA/cache. Without --apply nothing is
# written. "Rätt pass" should equal "Inspelningar"; every other recording
# belongs to another session and gives that session's zones and decoupling
# to the wrong row. "Garmin-pass utan inspelning" are filled from the TCX
# files by `traning import garmin --repair`, after --apply. Exit status 1
# means mispaired recordings remain on disk.

args <- commandArgs(trailingOnly = TRUE)
apply_changes <- "--apply" %in% args
unknown <- setdiff(grep("^-", args, value = TRUE), "--apply")
cache_dir <- grep("^-", args, value = TRUE, invert = TRUE)
if (length(unknown) > 0 || length(cache_dir) > 1) {
  stop("usage: Rscript scripts/myruns_pairing.R [CACHE_DIR] [--apply]")
}
if (length(cache_dir) == 0) {
  cache_dir <- file.path(Sys.getenv("TRANING_DATA", "."), "cache")
}

script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])
pkgload::load_all(file.path(dirname(normalizePath(script)), ".."), quiet = TRUE)

report <- function(label) {
  m <- .measure_myruns_pairing(cache_dir)
  if (is.null(m)) stop("Hittar inte summaries.RData och myruns.RData i ", cache_dir)
  cat(label, " (", cache_dir, ")\n", sep = "")
  cat(sprintf(
    "  %s %d\n",
    format(c(
      "Inspelningar", "Rätt pass", "Fel pass",
      "Går att flytta rätt", "Saknar eget pass (tas bort)",
      "Garmin-pass utan inspelning"
    )),
    c(
      m$n_runs, m$n_paired, m$n_mispaired, m$n_moved, length(m$dropped),
      m$n_rows_without_run
    )
  ), sep = "")
  if (length(m$dropped) > 0) {
    cat("  Tas bort: ", paste(m$dropped, collapse = ", "), "\n", sep = "")
  }
  m
}

m <- report("Före")
if (m$n_mispaired > 0 && apply_changes) {
  db_summaries <- file.path(cache_dir, "summaries.RData")
  db_myruns <- file.path(cache_dir, "myruns.RData")
  db <- my_dbs_load(db_summaries, db_myruns)
  my_dbs_save(db_summaries, db_myruns, db$summaries, db$myruns)
  m <- report("Efter")
} else if (m$n_mispaired > 0) {
  cat("Inget skrivet. Kör med --apply för att para om.\n")
}
quit(status = if (m$n_mispaired > 0) 1L else 0L, save = "no")
