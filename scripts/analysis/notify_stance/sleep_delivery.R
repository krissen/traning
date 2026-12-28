#!/usr/bin/env Rscript
# Was the night over when its first delivery came, and can that be told from
# the delivery alone?
#
#   Rscript scripts/analysis/notify_stance/sleep_delivery.R DATA_REPO NIGHTS [from]
#
#   DATA_REPO  the git repo with kristian/health_export; every push from the
#              phone is a commit, so each version of a night's file has a time
#   NIGHTS     out.csv from scripts/analysis/sleep_sources.R, run on raw sleep
#              fetched afterwards: the finished nights. The repo itself cannot
#              say, since the receiver kept the first version of each source
#              until 2026-12-28
#   from       first night (2026-05-06, when the deliveries became aggregates)
#
# Read-only: uses git log and git show. The first delivery is judged by the
# source the import would take from it. A night "was going on" when the
# finished night (same choice of source) ends more than 15 minutes after the
# delivery.
#
# Output: 1. the sources in the first delivery; 2. per rule for "not over",
# how many nights it holds back, how many of those were going on, and how
# many going on it misses; 3. the nights delivered before six or going on.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) stop("Ange DATA_REPO och NIGHTS")
repo <- path.expand(args[1])
from <- as.Date(if (length(args) > 2) args[3] else "2026-05-06")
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

clock <- function(x) as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%d %H:%M:%S")
versions$day <- as.Date(versions$at, tz = "")
versions <- versions[versions$day >= from, ]
# One long row set per night, as the import reads it.
read_version <- function(v) {
  tmp <- tempfile(fileext = ".json")
  on.exit(unlink(tmp))
  writeLines(git("show", shQuote(paste0(v$sha, ":", v$file))), tmp)
  metric <- Filter(function(m) m$name == "sleep_analysis", jsonlite::read_json(tmp)$data$metrics)
  d <- .parse_sleep(unlist(lapply(metric, function(m) m$data), recursive = FALSE))
  d[d$date == v$day, ]
}
end_of <- function(d) {
  h <- d$value[d$metric == "sleep_sleepEnd"][1]
  as.POSIXct(paste(d$date[1], "00:00:00")) + 3600 * (if (h >= 18) h - 24 else h)
}
first <- list()
for (i in seq_len(nrow(versions))) {
  key <- as.character(versions$day[i])
  if (!is.null(first[[key]])) next
  d <- read_version(versions[i, ])
  if (!any(d$metric == "sleep_totalSleep" & d$value > 0)) next
  one <- .one_sleep_night(d)
  first[[key]] <- data.frame(
    day = versions$day[i], at = versions$at[i],
    sources = paste(sort(unique(d$source[d$metric == "sleep_totalSleep"])), collapse = " + "),
    source = one$source[one$metric == "sleep_totalSleep"],
    first = one$value[one$metric == "sleep_totalSleep"], end = end_of(one)
  )
}
first <- do.call(rbind, first)

n <- utils::read.csv(args[2])
n <- n[n$kind == "rå", ]
hours_after_midnight <- function(x) {
  as.numeric(format(x, "%H")) + as.numeric(format(x, "%M")) / 60
}
long <- function(metric, value) {
  tibble::tibble(
    date = as.Date(n$night), metric = metric, value = value,
    source = ifelse(n$source == "Klockan", "Apple Watch för Kristian", n$source)
  )
}
final <- .one_sleep_night(rbind(
  long("sleep_totalSleep", n$hours), long("sleep_asleep", n$hours),
  long("sleep_sleepEnd", hours_after_midnight(clock(n$end)))
))
of <- function(metric) {
  d <- final[final$metric == metric, ]
  d$value[match(first$day, d$date)]
}
first$final <- of("sleep_totalSleep")
last_end <- of("sleep_sleepEnd")
first$left <- (last_end - hours_after_midnight(first$at)) * 60
first <- first[!is.na(first$final), ]
going_on <- first$left > 15
hour <- hours_after_midnight(first$at)
gap <- as.numeric(difftime(first$at, first$end, units = "mins"))

cat("Nätter:", nrow(first), format(min(first$day)), "till", format(max(first$day)), "\n")
cat("Pågick vid första leveransen:", sum(going_on), "\n\n1. Källor i första leveransen\n")
print(table(källor = first$sources, pågick = going_on))
cat("\n2. Regler på första leveransen\n")
rules <- list(
  `före 05` = hour < 5, `före 06` = hour < 6, `före 07` = hour < 7, `före 08` = hour < 8,
  `slut < 30 min före` = gap < 30, `slut < 60 min före` = gap < 60,
  `under 5 h` = first$first < 5, `utan AutoSleep` = !grepl("AutoSleep", first$sources)
)
print(do.call(rbind, lapply(names(rules), function(r) {
  x <- rules[[r]]
  data.frame(regel = r, hålls_inne = sum(x), pågick = sum(x & going_on), missas = sum(!x & going_on))
})), row.names = FALSE)
cat("\n3. Levererade före 06, eller pågick\n")
show <- first[hour < 6 | going_on, ]
print(transform(show[order(show$at), ],
  at = format(at, "%H:%M"), end = format(end, "%H:%M"), first = round(first, 1),
  final = round(final, 1), left = round(left)
), row.names = FALSE)
