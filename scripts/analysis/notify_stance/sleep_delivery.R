#!/usr/bin/env Rscript
# How often does today's sleep change after its first delivery, and can an
# unfinished night be told from the first delivery alone?
#
#   Rscript scripts/analysis/notify_stance/sleep_delivery.R DATA_REPO [from]
#
#   DATA_REPO  the git repo with kristian/health_export; every push from the
#              phone is a commit, so each version of a night's file has a time
#   from       first night (2026-04-07, when the receiver took over)
#
# Read-only: uses git log and git show. The value is parsed as the import
# does. A night counts when a delivery came the same day.
#
# Output: 1. nights whose value changed the same day, and by how much; 2. per
# rule for "unfinished", how many nights it holds back and how many of those
# grew by at least half an hour; 3. the nights that grew. `gap` is hours from
# the end of sleep to the delivery, `hour` the time of the first delivery.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("Ange DATA_REPO")
repo <- path.expand(args[1])
from <- as.Date(if (length(args) > 1) args[2] else "2026-04-07")
git <- function(...) system2("git", c("-C", shQuote(repo), ...), stdout = TRUE)

raw <- git(
  "log", "--reverse", "--date=iso-strict-local", shQuote("--format=C%x09%H%x09%ad"),
  "--name-only", "--diff-filter=AM", "--", shQuote("kristian/health_export/metrics/sleep_analysis_2*")
)
raw <- raw[nzchar(raw)]
is_head <- startsWith(raw, "C\t")
at <- strsplit(raw[is_head], "\t")
versions <- data.frame(
  sha = vapply(at, `[`, "", 2)[cumsum(is_head)],
  at = vapply(at, `[`, "", 3)[cumsum(is_head)], file = raw
)[!is_head, ]
versions$at <- as.POSIXct(substr(versions$at, 1, 19), format = "%Y-%m-%dT%H:%M:%S")

tmp <- tempfile(fileext = ".json")
deliveries <- do.call(rbind, lapply(seq_len(nrow(versions)), function(i) {
  v <- versions[i, ]
  day <- as.Date(v$at, tz = "")
  if (day < from) {
    return(NULL)
  }
  writeLines(git("show", shQuote(paste0(v$sha, ":", v$file))), tmp)
  metric <- Filter(function(m) m$name == "sleep_analysis", jsonlite::read_json(tmp)$data$metrics)
  if (length(metric) == 0) {
    return(NULL)
  }
  samples <- unlist(lapply(metric, function(m) m$data), recursive = FALSE)
  parsed <- .parse_sleep(samples)
  hours <- parsed$value[parsed$metric == "sleep_totalSleep" & parsed$date == day]
  ends <- unlist(lapply(samples, function(s) s$sleepEnd %||% s$endDate))
  ends <- as.POSIXct(substr(ends, 1, 19), format = "%Y-%m-%d %H:%M:%S")
  ends <- ends[as.Date(ends, tz = "") == day]
  if (length(hours) == 0 || is.na(hours[1])) {
    return(NULL)
  }
  data.frame(
    day = day, at = v$at, hours = hours[1],
    end = if (length(ends)) max(ends) else as.POSIXct(NA)
  )
}))
deliveries <- deliveries[order(deliveries$at), ]
nights <- do.call(rbind, lapply(split(deliveries, deliveries$day), function(d) {
  data.frame(
    day = d$day[1], at = format(d$at[1], "%H:%M"), n = nrow(d),
    first = round(d$hours[1], 1), last = round(d$hours[nrow(d)], 1),
    change = round(d$hours[nrow(d)] - d$hours[1], 2),
    end = format(d$end[1], "%H:%M"), last_end = format(d$end[nrow(d)], "%H:%M"),
    gap = round(as.numeric(difftime(d$at[1], d$end[1], units = "hours")), 2),
    hour = as.numeric(format(d$at[1], "%H")) + as.numeric(format(d$at[1], "%M")) / 60
  )
}))
grew <- nights$change >= 0.5

cat("Nätter med leverans samma dag:", nrow(nights), format(min(nights$day)), "till", format(max(nights$day)), "\n")
cat("Fler än en leverans:", sum(nights$n > 1), "\n")
cat("\n1. Ändring från första till sista leveransen samma dag (timmar)\n")
print(table(cut(nights$change, c(-Inf, -0.5, -0.05, 0.05, 0.5, 1, 2, Inf), right = FALSE)))

cat("\n2. Regler på första leveransen\n")
rules <- list(
  `före 05` = nights$hour < 5, `före 06` = nights$hour < 6, `före 07` = nights$hour < 7,
  `slut < 15 min före` = nights$gap < 0.25, `slut < 30 min före` = nights$gap < 0.5,
  `slut < 60 min före` = nights$gap < 1,
  `före 06 och < 60 min` = nights$hour < 6 & nights$gap < 1,
  `före 07 och < 30 min` = nights$hour < 7 & nights$gap < 0.5,
  `under 4 h` = nights$first < 4, `före 07 och under 5 h` = nights$hour < 7 & nights$first < 5
)
print(do.call(rbind, lapply(names(rules), function(n) {
  x <- rules[[n]] %in% TRUE
  data.frame(
    regel = n, hålls_inne = sum(x), växte = sum(x & grew),
    växte_missade = sum(!x & grew), i_onödan = sum(x & !grew)
  )
})), row.names = FALSE)

cat("\n3. Nätter som växte minst en halvtimme\n")
print(nights[grew, ], row.names = FALSE)
cat("\nFörsta leveransen före 06\n")
print(nights[nights$hour < 6, ], row.names = FALSE)
