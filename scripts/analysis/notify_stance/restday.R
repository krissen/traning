#!/usr/bin/env Rscript
# How many days would count as rest days at different limits for an easy
# walk, and how often would "gasa" fire (rest day, Grön, TSB above 10)?
#
#   TRANING_DATA=<copy of the data dir> \
#     Rscript --vanilla scripts/analysis/notify_stance/restday.R [end] [days] [arrivals]
#
# Defaults: end = newest health day, days = 365. `arrivals` is the git log of
# the data repo described in evening.R; with it, the gasa days that had a
# workouts push at 18:00 or later are counted too (what production can confirm).
# Read-only. Walk-only day: every session of the day is walking.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
td <- Sys.getenv("TRANING_DATA")
s <- my_dbs_load(
  file.path(td, "cache", "summaries.RData"),
  file.path(td, "cache", "myruns.RData")
)[["summaries"]]
h <- load_health_data()
end <- if (length(args) > 0) as.Date(args[1]) else max(h$date)
n_days <- if (length(args) > 1) as.integer(args[2]) else 365L
days <- seq(end - n_days + 1L, end, by = "day")
hr_max <- get_hr_max(s, sport = "all")

w <- as.data.frame(s)
w$day <- as.Date(w$sessionStart)
w$min <- as.numeric(w$durationMoving, units = "mins")
w$hr <- as.numeric(w$avgHeartRateMoving)
w <- w[w$day %in% days & is.finite(w$min) & w$min > 0, ]
pmc <- compute_pmc(s, health_daily = h)
ready <- compute_readiness(h, s)

per_day <- do.call(rbind, lapply(split(w, w$day), function(d) {
  walk <- tolower(d$sport) %in% "walking"
  hr <- d$hr[is.finite(d$hr) & d$hr > 0]
  data.frame(
    day = d$day[1], walk_only = all(walk), n = nrow(d), min = sum(d$min),
    longest = max(d$min), km = sum(as.numeric(d$distance), na.rm = TRUE) / 1000,
    hr_pct = if (length(hr)) 100 * stats::weighted.mean(d$hr, d$min, na.rm = TRUE) / hr_max else NA,
    hr_top = if (length(hr)) 100 * max(hr) / hr_max else NA
  )
}))
# The load the rest-day rule reads (NA: not walk-only, or a walk without HR).
per_day$trimp <- vapply(seq_len(nrow(per_day)), function(i) {
  .walk_day_trimp(s, per_day$day[i], health_daily = h, hr_max = hr_max)
}, numeric(1))
walks <- per_day[per_day$walk_only, ]
none <- days[!days %in% per_day$day]

cat("Period:", format(days[1]), "till", format(end), "| HRmax", round(hr_max), "\n")
cat("Dagar utan registrerat pass:", length(none), "\n")
cat("Dagar med pass:", nrow(per_day), "| varav enbart gång:", nrow(walks), "\n\n")
cat("Dagar med enbart gång, fördelning (kvantiler):\n")
print(round(t(sapply(walks[c("n", "min", "longest", "km", "hr_pct", "hr_top", "trimp")],
  stats::quantile, c(0, .1, .25, .5, .75, .9, .95, 1),
  na.rm = TRUE
)), 1))
cat("Utan puls:", sum(is.na(walks$hr_pct)), "\n")
ran <- unique(as.Date(.filter_sport(s, "running")$sessionStart))
load <- compute_trimp(s, hr_max = hr_max)
cat("TRIMP på dagar med löppass (kvantiler):\n")
print(round(stats::quantile(
  load$daily_trimp[load$date %in% ran & load$date %in% days], c(0, .05, .1, .25, .5)
), 1))

r <- ready[match(days, ready$date), ]
p <- pmc[match(days, pmc$date), ]
green_fresh <- r$readiness_status %in% "Grön" & !is.na(p$tsb) & p$tsb > 10
cat("\nGröna dagar med TSB > 10, alla passdagar:", sum(green_fresh), "\n")

late <- NULL
if (length(args) > 2) {
  raw <- readLines(args[3])
  head_line <- grepl("^[0-9a-f]{40}\t", raw)
  at <- as.POSIXct(substr(vapply(strsplit(raw[head_line], "\t"), `[`, "", 2), 1, 19),
    format = "%Y-%m-%dT%H:%M:%S"
  )
  late <- unique(as.Date(at[format(at, "%H") >= "18"], tz = ""))
  cat("Arkivets första leverans:", format(min(at)), "\n")
}

limits <- list("ingen gång alls (före ändringen)" = integer(0))
rule <- function(name, keep) limits[[name]] <<- walks$day[keep]
for (m in c(30, 45, 60, 90, 120, 180)) rule(sprintf("tid <= %d min", m), walks$min <= m)
for (x in c(10, 20, 30, 40, 60)) rule(sprintf("TRIMP <= %d", x), walks$trimp %in% walks$trimp[which(walks$trimp <= x)])
for (x in c(55, 60, 65, 70)) {
  rule(sprintf("medelpuls < %d %%", x), !is.na(walks$hr_pct) & walks$hr_pct < x)
}
for (m in c(60, 90, 120)) {
  rule(sprintf("tid <= %d och puls < 65 %%", m), walks$min <= m & (is.na(walks$hr_pct) | walks$hr_pct < 65))
}
rule("all gång", rep(TRUE, nrow(walks)))

tab <- do.call(rbind, lapply(names(limits), function(name) {
  rest <- days %in% c(none, limits[[name]])
  gasa <- days[rest & green_fresh]
  data.frame(
    gräns = name, gångdagar = length(limits[[name]]), vilodagar = sum(rest),
    gasa = length(gasa),
    `gasa, push efter 18` = if (is.null(late)) NA else sum(gasa %in% late),
    check.names = FALSE
  )
}))
cat("\nPer gräns:\n")
print(tab, row.names = FALSE)

chosen <- days[days %in% c(none, walks$day[walks$trimp <= .EASY_WALK_MAX_TRIMP]) &
  green_fresh]
cat("\n\"gasa\"-dagar vid TRIMP <=", .EASY_WALK_MAX_TRIMP, "(", length(chosen), "):\n")
hit <- match(chosen, walks$day)
print(format(data.frame(
  dag = chosen, pass = walks$n[hit], min = walks$min[hit], trimp = walks$trimp[hit],
  tsb = pmc$tsb[match(chosen, pmc$date)],
  push18 = if (is.null(late)) NA else chosen %in% late
), digits = 3), row.names = FALSE)

cat("\nAlla dagar med enbart gång:\n")
show <- walks[order(walks$day), c("day", "n", "min", "km", "hr_pct", "trimp")]
show$status <- ready$readiness_status[match(show$day, ready$date)]
show$tsb <- round(pmc$tsb[match(show$day, pmc$date)], 1)
show$push18 <- if (is.null(late)) NA else show$day %in% late
print(format(show, digits = 3), row.names = FALSE)
