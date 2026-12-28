#!/usr/bin/env Rscript
# Does the text put a component under "OK:" while its score lowers the verdict?
#
#   TRANING_DATA=<copy of the data dir> \
#     Rscript --vanilla scripts/analysis/notify_stance/components.R [end] [days] [out.csv]
#
# Defaults: end = the last day in the health cache, days = 365. Reads the
# caches under $TRANING_DATA, writes nothing there. "Flag" is the *_flag
# columns of compute_readiness(), which is what the text goes by; "score" is
# the *_score columns, the numbers that are weighted into the verdict. Days
# without a verdict are left out. Run at two commits to compare two rules.
#
# Output, in order:
#   1. per component: the scores under "OK:" and "Drar ner:" when the flag
#      decides
#   2. per rule: how the day reads. `utan_orsak` is Gul/Röd with an empty
#      "Drar ner:"; `grön_med` is Grön with something in it; the last columns
#      count days on which the component is under "Drar ner:"
# out.csv gets one row per day, to pick examples from.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
td <- Sys.getenv("TRANING_DATA")
s <- my_dbs_load(
  file.path(td, "cache", "summaries.RData"),
  file.path(td, "cache", "myruns.RData")
)[["summaries"]]
h <- load_health_data()
r <- suppressMessages(compute_readiness(h, s))
end <- if (length(args) > 0) as.Date(args[1]) else max(h$date)
n_days <- if (length(args) > 1) as.integer(args[2]) else 365L
r <- r[r$date > end - n_days & r$date <= end & !is.na(r$readiness_status), ]

keys <- c(HRV = "hrv", sömn = "sleep", vilopuls = "rhr", belastning = "trimp", handledstemp = "wrist_temp")
score <- sapply(keys, function(k) r[[paste0(k, "_score")]])
flag <- sapply(keys, function(k) r[[paste0(if (k == "trimp") "load" else k, "_flag")]] %in% TRUE)
low <- r$readiness_status != "Grön"

cat("Dagar med dom:", nrow(r), format(min(r$date)), "till", format(max(r$date)), "\n")
print(table(r$readiness_status))

cat("\n1a. Under \"OK:\" (ingen flagga): poängens fördelning, antal och andel\n")
under <- c(25, 40, 50, 60, 70)
print(do.call(rbind, lapply(names(keys), function(k) {
  x <- score[!flag[, k] & !is.na(score[, k]), k]
  n <- vapply(under, function(u) sum(x < u), 0)
  data.frame(
    del = k, ok_dagar = length(x),
    as.list(stats::setNames(sprintf("%d (%.0f%%)", n, 100 * n / length(x)), paste0("under_", under)))
  )
})), row.names = FALSE)

cat("\n1b. Under \"Drar ner:\" (flagga): antal, median, och hur många med hög poäng\n")
print(do.call(rbind, lapply(names(keys), function(k) {
  x <- score[flag[, k] & !is.na(score[, k]), k]
  data.frame(
    del = k, flagga_dagar = length(x), median = round(stats::median(x)),
    minst_50 = sum(x >= 50), minst_60 = sum(x >= 60), minst_70 = sum(x >= 70)
  )
})), row.names = FALSE)

below <- function(limit) !is.na(score) & score < limit
rules <- c(
  list(`flaggan i koden` = flag & !is.na(score)),
  stats::setNames(lapply(c(40, 50, 60, 70), below), paste("poäng <", c(40, 50, 60, 70))),
  list(
    `<50, Gul/Röd <70` = below(50) | (below(70) & low),
    `<50, annars lägst <70` = {
      x <- below(50)
      none <- low & rowSums(x) == 0
      lowest <- score == do.call(pmin, c(as.data.frame(score), na.rm = TRUE)) & !is.na(score)
      x | (lowest & none)
    }
  )
)
cat("\n2. Regler: dagar\n")
print(do.call(rbind, lapply(names(rules), function(n) {
  x <- rules[[n]]
  data.frame(
    regel = n, utan_orsak = sum(low & rowSums(x) == 0), av = sum(low),
    grön_med = sum(!low & rowSums(x) > 0), av = sum(!low),
    per_dag = round(mean(rowSums(x)), 2), as.list(colSums(x)), check.names = FALSE
  )
})), row.names = FALSE)

cat("\n3. Belastningen: gårdagens volym mot dagssnittet, per poängband\n")
print(tapply(
  r$trimp_yesterday / r$atl, cut(score[, "belastning"], c(0, 40, 50, 60, 70, 100), right = FALSE),
  function(x) sprintf("%d dagar, %.2f-%.2f", length(x), min(x), max(x))
))

if (length(args) > 2) {
  utils::write.csv(data.frame(
    date = r$date, status = r$readiness_status, total = round(r$readiness_score),
    round(score), flag = apply(flag, 1, function(f) paste(names(keys)[f], collapse = "+")),
    sleep = round(r$sleep_total, 1), rhr_dev = round(r$rhr_deviation, 1),
    ratio = round(r$trimp_yesterday / r$atl, 2), quality = r$data_quality
  ), args[3], row.names = FALSE)
}
