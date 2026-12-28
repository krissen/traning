#!/usr/bin/env Rscript
# Do the nights depend on how the sleep samples are filed?
#
#   PYTHON=python/.venv/bin/python Rscript --vanilla \
#     scripts/analysis/sleep_filing.R FILE.json [...]
#
# Run from the repository root. The files are imported three ways into
# temporary data directories, never into $TRANING_DATA: as they are at once,
# as they are in random batches, and pushed through the receiver, which files
# one night to a file (needs its dependencies in $PYTHON). Each way must give
# the sleep rows of the first; differing rows are listed, values to the
# minute. TRANING_EXCEPTIONS names an exception file to use.

suppressMessages(devtools::load_all(".", quiet = TRUE))
files <- normalizePath(commandArgs(TRUE))
stopifnot(length(files) > 0)
exceptions <- Sys.getenv("TRANING_EXCEPTIONS")

data_dir <- function() {
  d <- tempfile("filing")
  dir.create(file.path(d, "kristian", "health_export", "metrics"), recursive = TRUE)
  dir.create(file.path(d, "cache"))
  if (nzchar(exceptions)) {
    file.copy(exceptions, file.path(d, "kristian", "sleep_exceptions.csv"))
  }
  Sys.setenv(TRANING_DATA = d)
  file.path(d, "kristian", "health_export", "metrics")
}
import <- function() {
  d <- suppressWarnings(suppressMessages(import_health_export(verbose = FALSE)))
  d <- as.data.frame(d[grepl("^sleep_", d$metric), c("date", "metric", "value", "source")])
  d$value <- round(d$value * 60) / 60
  d[order(d$date, d$metric), ]
}
compare <- function(label, x, whole) {
  key <- function(d) paste(d$date, d$metric, d$value, d$source)
  gone <- whole[!key(whole) %in% key(x), ]
  new <- x[!key(x) %in% key(whole), ]
  cat(label, ":", nrow(x), "rader mot", nrow(whole), "; avviker:", nrow(gone), "/", nrow(new), "\n")
  if (nrow(gone) + nrow(new) > 0) {
    print(utils::head(rbind(cbind(gone, i = rep("i ett svep", nrow(gone))), cbind(new, i = rep(label, nrow(new)))), 40))
  }
}

metrics <- data_dir()
invisible(file.copy(files, metrics))
whole <- import()

metrics <- data_dir()
set.seed(1)
for (batch in split(sample(files), rep_len(1:8, length(files)))) {
  file.copy(batch, metrics)
  incremental <- import()
}
compare("i omgångar", incremental, whole)

metrics <- data_dir()
push <- paste(
  "import json, sys, pathlib",
  "from traning_cli.server.storage import _save_sleep",
  "for f in sys.argv[2:]:",
  "    d = json.load(open(f, encoding='utf-8'))",
  "    for m in (d.get('data') or d).get('metrics', []):",
  "        if m.get('name') == 'sleep_analysis':",
  "            failed = []",
  "            _save_sleep('sleep_analysis', m.get('units', 'hr'), m['data'], pathlib.Path(sys.argv[1]), failed)",
  "            assert not failed, failed",
  sep = "\n"
)
status <- system2(Sys.getenv("PYTHON", "python3"),
  c("-c", shQuote(push), shQuote(metrics), shQuote(files)),
  env = paste0("PYTHONPATH=", shQuote(normalizePath("python")))
)
stopifnot(status == 0)
cat("mottagaren:", length(list.files(metrics)), "nattfiler av", length(files), "filer\n")
compare("per natt", import(), whole)
