#!/usr/bin/env Rscript
# How often would each "gasa" sentence have fired? A gasa day is a rest day
# with a trustworthy Grön verdict and TSB above 10; the sentence then depends
# on whether CTL held over 28 days.
#
#   TRANING_DATA=<copy of the data dir> \
#     Rscript --vanilla scripts/analysis/notify_stance/gasa_branches.R [end] [days]
#
# Defaults: end = today, days = 365. Reads the caches under $TRANING_DATA.
# Also counts what two silencing rules would leave of the second sentence.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
end <- if (length(args) > 0) as.Date(args[1]) else Sys.Date()
n_days <- if (length(args) > 1) as.integer(args[2]) else 365L

td <- Sys.getenv("TRANING_DATA")
s <- my_dbs_load(
  file.path(td, "cache", "summaries.RData"),
  file.path(td, "cache", "myruns.RData")
)[["summaries"]]
h <- load_health_data()
pmc <- compute_pmc(s, health_daily = h)
ready <- compute_readiness(h, s)

days <- seq(end - n_days + 1L, end, by = "day")
minutes <- vapply(split(
  as.numeric(s$durationMoving, units = "mins"), as.Date(s$sessionStart)
), sum, numeric(1), na.rm = TRUE)
rest <- !(as.character(days) %in% names(minutes)[minutes >= 1])
r <- ready[match(days, ready$date), ]
p <- pmc[match(days, pmc$date), ]
green <- r$readiness_status %in% "Grön" & !r$data_quality %in% "minimal"
gasa <- rest & green & !is.na(p$tsb) & p$tsb > 10
held <- vapply(seq_along(days), function(i) {
  isTRUE(.ctl_held(p$ctl[i] - .ctl_near(pmc, days[i] - 28L)))
}, logical(1))
go <- gasa & held
down <- gasa & !held

runs <- rle(down)
once_a_week <- as.Date(character())
for (d in as.character(days[down])) {
  d <- as.Date(d)
  if (length(once_a_week) == 0 || d - max(once_a_week) >= 7) {
    once_a_week <- c(once_a_week, d)
  }
}

cat("Period:", format(days[1]), "till", format(end), "\n")
cat("Pass till:", format(max(as.Date(s$sessionStart), na.rm = TRUE)), "\n")
cat("Vilodagar:", sum(rest), "\n")
cat("Vilodagar med Grön dagsform:", sum(rest & green), "\n")
cat("Vilodagar med TSB > 10 (alla dagsformer):", sum(rest & p$tsb > 10, na.rm = TRUE), "\n")
cat("Gasa, CTL håller:", sum(go), "\n")
cat("Gasa, CTL har sjunkit:", sum(down), "\n")
cat("  sviter i följd (bara första dagen):", sum(runs$values), "\n")
cat("  längsta svit:", max(c(0, runs$lengths[runs$values])), "\n")
cat("  högst en gång per 7 dagar:", length(once_a_week), "\n")
cat("\nPer månad:\n")
print(table(
  månad = format(days[gasa], "%Y-%m"),
  gren = ifelse(held[gasa], "håller", "sjunkit")
))
