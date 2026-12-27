#!/usr/bin/env Rscript
# Compare the daily totals in health_daily.RData (steps, distance, energy,
# ...) with the canonical files they come from, and optionally re-import the
# days that differ.
#
#   Rscript scripts/health_day_totals.R [--after=YYYY-MM-DD] [--apply]
#
# Reads $TRANING_DATA. Without --apply nothing is written. Every line is a
# day where the cache and the file disagree; an empty list means the cache is
# right. The current day may differ until the next import. Exit status 1
# means differences remain.

args <- commandArgs(trailingOnly = TRUE)
apply_changes <- "--apply" %in% args
after <- sub("^--after=", "", grep("^--after=", args, value = TRUE))
if (length(setdiff(args, c("--apply", paste0("--after=", after)))) > 0) {
  stop("usage: Rscript scripts/health_day_totals.R [--after=YYYY-MM-DD] [--apply]")
}
after <- if (length(after) == 1) as.Date(after) else as.Date("1970-01-01")

script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])
pkgload::load_all(file.path(dirname(normalizePath(script)), ".."), quiet = TRUE)

files <- list.files(
  file.path(.hae_dir(), "canonical", intersect(.sum_metrics, .import_metrics)),
  pattern = "^\\d{4}-\\d{2}-\\d{2}\\.json$", full.names = TRUE
)
files <- files[as.Date(sub("\\.json$", "", basename(files))) >= after]

in_files <- dplyr::bind_rows(lapply(files, function(f) {
  dplyr::mutate(read_canonical_file(f), path = f)
}))

compare <- function() {
  joined <- dplyr::left_join(
    in_files, load_health_data(),
    by = c("date", "metric"), suffix = c("_file", "_cache")
  )
  differs <- abs(joined$value_file - dplyr::coalesce(joined$value_cache, -1)) > 0.5
  joined[differs %in% TRUE, ]
}

show <- function(d) {
  cat(length(files), " dygnsfiler jämförda, ", nrow(d), " avviker\n", sep = "")
  if (nrow(d) > 0) {
    d <- d[order(d$metric, d$date), ]
    print(data.frame(
      datum = d$date, metrik = d$metric,
      cache = round(d$value_cache, 1), fil = round(d$value_file, 1)
    ), row.names = FALSE)
  }
}

d <- compare()
show(d)
if (nrow(d) > 0 && apply_changes) {
  import_health_export(path = unique(d$path), verbose = FALSE)
  d <- compare()
  cat("Efter omläsning: ")
  show(d)
} else if (nrow(d) > 0) {
  cat("Inget skrivet. Kör med --apply för att läsa om dygnen.\n")
}
quit(status = if (nrow(d) > 0) 1L else 0L, save = "no")
