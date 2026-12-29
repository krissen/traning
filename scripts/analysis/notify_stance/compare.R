#!/usr/bin/env Rscript
# Which notifications differ between two replays (replay.R before and after a
# change), per trigger, with examples.
#
#   Rscript scripts/analysis/notify_stance/compare.R before.jsonl after.jsonl [n]
#
# Messages are matched on day, trigger and their order within the two. Prints
# the counts, then up to n (5) pairs per trigger, spread over the period.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) stop("Ange filen före och filen efter")
n <- if (length(args) > 2) as.integer(args[3]) else 5L
read <- function(path) {
  x <- jsonlite::stream_in(file(path), verbose = FALSE)
  x$nr <- stats::ave(seq_len(nrow(x)), x$ts, x$trigger, FUN = seq_along)
  x[c("ts", "trigger", "nr", "message")]
}
m <- merge(read(args[1]), read(args[2]),
  by = c("ts", "trigger", "nr"), all = TRUE, suffixes = c("_old", "_new")
)
m[is.na(m)] <- "(ingen notis)"
changed <- m$message_old != m$message_new
print(data.frame(
  notiser = c(table(m$trigger)),
  ändrade = c(tapply(changed, m$trigger, sum))
))
for (t in unique(m$trigger[changed])) {
  d <- m[changed & m$trigger == t, ]
  d <- d[unique(round(seq(1, nrow(d), length.out = min(n, nrow(d))))), ]
  cat("\n==", t, "\n")
  cat(sprintf(
    "%s\n  före:  %s\n  efter: %s\n", substr(d$ts, 1, 10), d$message_old, d$message_new
  ), sep = "")
}
