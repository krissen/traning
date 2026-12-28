#!/usr/bin/env Rscript
# How often the 21:30 summary called a day with sessions a rest day, what each
# evening limit for "no sessions have come in" would have changed, and on how
# many evenings a corrected summary would have been sent.
#
#   Rscript scripts/analysis/notify_stance/evening.R LOG ARRIVALS SUMMARIES [N]
#
#   LOG        notifications.jsonl
#   ARRIVALS   git log of the data repo, one block per workout push:
#              git log --date=iso-strict-local --format='%H%x09%ad%x09%s' \
#                --name-only -- kristian/health_export/workouts
#   SUMMARIES  cache/summaries.RData as it is now, with the late sessions
#   N          number of evenings, counted from the latest summary (90)
#
# Read-only. A push without workouts leaves no commit and is not counted.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) stop("Ange LOG, ARRIVALS och SUMMARIES")
n_days <- if (length(args) > 3) as.integer(args[4]) else 90L
stamp <- function(x) as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%dT%H:%M:%S")

log <- jsonlite::stream_in(file(args[1]), verbose = FALSE)
log$at <- stamp(log$ts)

raw <- readLines(args[2])
raw <- raw[nzchar(raw)]
head_line <- grepl("^[0-9a-f]{40}\t", raw)
pushed <- stamp(vapply(strsplit(raw[head_line], "\t"), `[`, "", 2))
files <- data.frame(at = pushed[cumsum(head_line)], file = raw)[!head_line, ]
files <- files[order(files$at), ]
files <- files[!duplicated(files$file), ] # first delivery of each workout
files$day <- as.Date(sub(".*-([0-9]{8})_[0-9]{6}\\.json$", "\\1", files$file), "%Y%m%d")

env <- new.env()
load(args[3], envir = env)
start <- env$summaries$sessionStart

evenings <- utils::tail(log[log$trigger == "day_summary", ], n_days)
garmin <- log$at[grepl("^garmin", log$trigger)]
last_before <- function(x, day, limit) {
  x <- x[!is.na(x) & as.Date(x, tz = "") == day & x < limit]
  if (length(x) == 0) NA_real_ else as.numeric(difftime(max(x), as.POSIXct(paste(day, "00:00")), units = "hours"))
}
out <- do.call(rbind, lapply(seq_len(nrow(evenings)), function(i) {
  at <- evenings$at[i]
  day <- as.Date(at, tz = "")
  own <- files$at[files$day %in% day]
  data.frame(
    day = day,
    said = if (grepl("^Vilodag", evenings$message[i])) {
      "vilodag"
    } else if (grepl("^Dagens pass", evenings$message[i])) "pass" else "övrigt",
    sessions = sum(as.Date(start, tz = "") == day & start < at, na.rm = TRUE),
    push = last_before(pushed, day, at),
    garmin = last_before(garmin, day, at),
    first_own = if (length(own)) format(min(own), "%m-%d %H:%M") else "",
    next_push = if (any(pushed > at)) format(min(pushed[pushed > at]), "%m-%d %H:%M") else "",
    # New to the server after the summary, imported before midnight (10 min
    # debounce).
    late_new = sum(own > at & own < as.POSIXct(paste(day, "23:49")))
  )
}))
out$wrong <- out$said == "vilodag" & out$sessions > 0

cat("Kvällar:", nrow(out), format(min(out$day)), "till", format(max(out$day)), "\n")
print(table(sagt = out$said, `pass finns i dag` = out$sessions > 0))
cat("\nKvällar med vilodag (push, garmin: senaste leverans före summeringen, timme):\n")
print(out[out$said == "vilodag", ], row.names = FALSE, digits = 4)

latest <- pmax(out$push, out$garmin, na.rm = TRUE)
rest <- out$said == "vilodag"
cat("\nPer gräns: vad de kvällar som sade vilodag hade sagt\n")
print(do.call(rbind, lapply(c(0, 12, 15:21), function(h) {
  quiet <- rest & (is.na(latest) | latest < h)
  data.frame(
    gräns = h, pass = sum(!rest), inga_inkomna = sum(quiet),
    vilodag = sum(rest & !quiet), fel_vilodag_kvar = sum(out$wrong & !quiet),
    fångade_fel = sum(out$wrong & quiet), äkta_vila_omskriven = sum(quiet & !out$wrong)
  )
})), row.names = FALSE)

cat("\nSenaste workouts-push före 21:30, alla kvällar (timme):\n")
print(table(cut(out$push, c(0, 6, 12, 15, 18, 20, 21.5), right = FALSE), useNA = "ifany"))
cat("\nKvällar med rättad summering (nya pass från dagen före midnatt):", sum(out$late_new > 0), "\n")
print(out[out$late_new > 0, c("day", "said", "sessions", "late_new", "first_own")], row.names = FALSE)
