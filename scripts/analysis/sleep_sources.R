#!/usr/bin/env Rscript
# What do AutoSleep, Sleep Cycle and the Apple Watch say about the same night?
#
#   Rscript scripts/analysis/sleep_sources.R METRICS_DIR [from] [out.csv] [FILE ...]
#
#   METRICS_DIR  health_export/metrics, or a copy
#   from         first night (default: all)
#   FILE ...     more exports, e.g. raw sleep fetched from the phone
#
# Read-only. The sources are read straight from the exports, without the
# parser's choice between them, so the result does not depend on its order
# and no source is taken as the truth. Hours are the union of the segments
# asleep, which leaves out duplicates and overlaps. Raw segments are used
# where a night has them, else the phone's own aggregate. A night is sleep
# that began between 18:00 and noon; later naps are left out. "kankad" is the
# watch under its earlier name.
#
# Output: 1. period and nights per source; 2. pairwise differences in hours,
# start and end (first minus second); 3. short nights in one source that are
# long in the other; 4. which source ends more than an hour before the
# others; 5. the known faults, per year; 6. steps and heart rate in the
# minutes the sources disagree on, from ../canonical, which is measured by the
# sensors and not by any of the three. out.csv has a row per night and source.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("Ange METRICS_DIR")
from <- as.Date(if (length(args) > 1) args[2] else "2000-01-01")
files <- c(list.files(args[1], "\\.json$", full.names = TRUE), args[-(1:3)])

pick <- function(samples, ...) {
  keys <- c(...)
  vapply(samples, function(s) {
    v <- unlist(s[keys])
    if (length(v)) as.character(v[[1]]) else NA_character_
  }, "")
}
clock <- function(x) as.POSIXct(x, format = "%Y-%m-%d %H:%M:%S %z", tz = "Europe/Stockholm")
rows <- lapply(files, function(f) {
  raw <- jsonlite::read_json(f)
  metrics <- raw$data$metrics %||% raw$metrics
  samples <- unlist(lapply(metrics, function(m) {
    if (identical(m$name, "sleep_analysis")) m$data
  }), recursive = FALSE)
  if (length(samples) == 0) {
    return(NULL)
  }
  data.frame(
    file = basename(f), source = pick(samples, "source"),
    aggregated = !is.na(pick(samples, "totalSleep")),
    value = pick(samples, "value"), hours = as.numeric(pick(samples, "totalSleep")),
    start = clock(pick(samples, "sleepStart", "startDate", "start")),
    end = clock(pick(samples, "sleepEnd", "endDate", "end")),
    bed = clock(pick(samples, "inBedStart"))
  )
})
d <- do.call(rbind, rows)
d$source <- trimws(gsub("\u00a0", " ", d$source))
d$source[d$source %in% c("Apple Watch för Kristian", "kankad")] <- "Klockan"
d <- d[d$source %in% c("AutoSleep", "Sleep Cycle", "Klockan") & !is.na(d$start) & !is.na(d$end), ]
hour <- as.numeric(format(d$start, "%H"))
d <- d[d$aggregated | hour >= 18 | hour < 12, ]
hour <- as.numeric(format(d$start, "%H"))
d$night <- as.Date(format(d$start, "%Y-%m-%d")) + (hour >= 18)
d <- d[d$night >= from, ]

stage <- .sleep_stage_map[d$value]
in_bed <- d[!d$aggregated & stage %in% "inBed", ]
asleep <- d[!d$aggregated & stage %in% c("core", "deep", "rem", "asleep"), ]
asleep$stage <- .sleep_stage_map[asleep$value]
union_hours <- function(start, end) {
  o <- order(start)
  s <- as.numeric(start)[o]
  e <- cummax(as.numeric(end)[o])
  sum(pmax(0, e - pmax(s, c(-Inf, utils::head(e, -1))))) / 3600
}
per_night <- function(x) {
  do.call(rbind, lapply(split(x, list(x$night, x$source), drop = TRUE), function(n) {
    u <- unique(n[c("start", "end", "stage")])
    data.frame(
      night = n$night[1], source = n$source[1], kind = "rå",
      hours = union_hours(u$start, u$end), start = min(u$start), end = max(u$end),
      blocks = nrow(u), staged = any(u$stage != "asleep"),
      sum = sum(as.numeric(u$end - u$start, units = "hours")),
      sum_all = sum(as.numeric(n$end - n$start, units = "hours")) / length(unique(n$file)),
      longest = max(as.numeric(u$end - u$start, units = "hours"))
    )
  }))
}
raw_nights <- per_night(asleep)
a <- d[d$aggregated & d$hours > 0, ]
a <- a[order(a$night, a$source, -a$hours), ]
a <- a[!duplicated(a[c("night", "source")]), ]
a <- data.frame(
  night = a$night, source = a$source, kind = "aggregerad", hours = a$hours,
  start = a$start, end = a$end, blocks = NA, staged = NA, sum = NA, sum_all = NA, longest = NA
)
n <- rbind(raw_nights, a)
n <- n[!duplicated(n[c("night", "source")]), ]
n <- n[order(n$night, n$source), ]
bed <- stats::aggregate(start ~ night + source, in_bed, min)
n$bed <- bed$start[match(paste(n$night, n$source), paste(bed$night, bed$source))]

cat("1. Nätter per källa\n")
print(do.call(rbind, lapply(split(n, n$source), function(x) {
  data.frame(
    källa = x$source[1], nätter = nrow(x), rå = sum(x$kind == "rå"), från = min(x$night),
    till = max(x$night), median_h = round(stats::median(x$hours), 2),
    under_2h = sum(x$hours < 2), över_12h = sum(x$hours > 12)
  )
})), row.names = FALSE)
w <- stats::reshape(
  transform(n[c("night", "source", "hours", "start", "end")], start = as.numeric(start), end = as.numeric(end)),
  idvar = "night", timevar = "source", direction = "wide"
)
pairs <- list(c("AutoSleep", "Klockan"), c("AutoSleep", "Sleep Cycle"), c("Sleep Cycle", "Klockan"))
q <- function(x) sprintf("%.2f [%.2f, %.2f]", stats::median(x), stats::quantile(x, .25), stats::quantile(x, .75))
cat("\n2. Parvis, första minus andra: median [kvartiler]\n")
print(do.call(rbind, lapply(pairs, function(p) {
  g <- function(f) w[[paste(f, p[1], sep = ".")]] - w[[paste(f, p[2], sep = ".")]]
  h <- g("hours")
  ok <- !is.na(h)
  s <- g("start")[ok] / 60
  e <- g("end")[ok] / 60
  data.frame(
    par = paste(p, collapse = " - "), nätter = sum(ok), timmar = q(h[ok]),
    över_1h = sprintf("%.0f%%", 100 * mean(abs(h[ok]) > 1)),
    insomning_min = q(s), uppvakning_min = q(e),
    slut_över_1h = sprintf("%.0f%%", 100 * mean(abs(e) > 60))
  )
})), row.names = FALSE)

cat("\n3. Under 5 h i en källa, över 6 h i en annan\n")
print(do.call(rbind, lapply(c(pairs, lapply(pairs, rev)), function(p) {
  x <- w[[paste0("hours.", p[1])]]
  y <- w[[paste0("hours.", p[2])]]
  data.frame(kort = p[1], lång = p[2], nätter = sum(!is.na(x + y)), antal = sum(x < 5 & y > 6, na.rm = TRUE))
})), row.names = FALSE)

cat("\n4. Slutar mer än en timme före, och mer än en timme efter, alla andra källor den natten\n")
ends <- as.matrix(w[paste0("end.", c("AutoSleep", "Klockan", "Sleep Cycle"))]) / 3600
for (sel in c("minst två källor", "alla tre")) {
  x <- ends[rowSums(!is.na(ends)) >= if (sel == "alla tre") 3 else 2, , drop = FALSE]
  cat(sel, ":", nrow(x), "nätter\n")
  print(sapply(seq_len(3), function(i) {
    y <- x[!is.na(x[, i]), , drop = FALSE]
    others <- y[, -i, drop = FALSE]
    c(
      finns = nrow(y), före = sum(y[, i] < do.call(pmin, c(as.data.frame(others), na.rm = TRUE)) - 1),
      efter = sum(y[, i] > do.call(pmax, c(as.data.frame(others), na.rm = TRUE)) + 1)
    )
  }) |> `colnames<-`(c("AutoSleep", "Klockan", "Sleep Cycle")))
}

cat("\n5. Kända fel, bara rådata, per år\n")
r <- raw_nights
r$year <- format(r$night, "%Y")
print(do.call(rbind, lapply(split(r, list(r$source, r$year), drop = TRUE), function(x) {
  data.frame(
    källa = x$source[1], år = x$year[1], nätter = nrow(x),
    # Union against the plain sum of distinct segments: overlaps.
    överlapp = sum(x$sum > x$hours + 0.1), över_16h_summerat = sum(x$sum > 16),
    under_2h = sum(x$hours < 2), utan_stadier = sum(!x$staged),
    # What the longest single block misses when a night has several.
    längsta_blocket_saknar_30min = sum(!x$staged & x$hours - x$longest > 0.5)
  )
})), row.names = FALSE)
cat("\n6. Minuter där källorna är oense, mot steg och puls (nätter med tidsatta steg)\n")
canonical <- file.path(dirname(normalizePath(args[1])), "canonical")
minute_values <- function(metric, field, day) {
  f <- file.path(canonical, metric, paste0(c(day - 1, day), ".json"))
  x <- unlist(lapply(f[file.exists(f)], function(p) jsonlite::read_json(p)$samples), recursive = FALSE)
  x <- x[substr(pick(x, "date"), 12, 19) != "00:00:00"]
  data.frame(at = as.numeric(clock(pick(x, "date"))) %/% 60, v = as.numeric(pick(x, field)))
}
timed <- as.Date(sub("\\.json$", "", list.files(file.path(canonical, "step_count"))))
minutes <- do.call(rbind, lapply(split(asleep, asleep$night), function(x) {
  day <- x$night[1]
  if (!all(c(day - 1, day) %in% timed) || day < as.Date("2026-04-08")) {
    return(NULL)
  }
  m <- seq(as.numeric(as.POSIXct(paste(day - 1, "18:00"))) / 60, by = 1, length.out = 18 * 60)
  is_asleep <- function(source) {
    y <- x[x$source == source, ]
    if (nrow(y) == 0) {
      return(rep(NA, length(m)))
    }
    rowSums(outer(m * 60 + 30, as.numeric(y$start), ">=") & outer(m * 60 + 30, as.numeric(y$end), "<")) > 0
  }
  steps <- minute_values("step_count", "qty", day)
  pulse <- minute_values("heart_rate", c("Avg", "avg", "qty"), day)
  if (nrow(steps) == 0) {
    return(NULL)
  }
  data.frame(
    night = day, m = m, AutoSleep = is_asleep("AutoSleep"), Klockan = is_asleep("Klockan"),
    `Sleep Cycle` = is_asleep("Sleep Cycle"), step = m %in% steps$at[steps$v > 0],
    pulse = pulse$v[match(m, pulse$at)], check.names = FALSE
  )
}))
for (p in pairs) {
  x <- minutes[!is.na(minutes[[p[1]]]) & !is.na(minutes[[p[2]]]), ]
  a <- x[[p[1]]]
  b <- x[[p[2]]]
  first <- stats::ave(ifelse(a & b, x$m, NA), x$night, FUN = function(v) min(v, Inf, na.rm = TRUE))
  last <- stats::ave(ifelse(a & b, x$m, NA), x$night, FUN = function(v) max(v, -Inf, na.rm = TRUE))
  part <- ifelse(x$m < first, "före", ifelse(x$m > last, "efter", "under"))
  said <- ifelse(a & b, "båda sover", ifelse(a, paste("bara", p[1]), ifelse(b, paste("bara", p[2]), NA)))
  # The hour after both have ended, as a scale for being awake.
  end <- stats::ave(ifelse(a | b, x$m, NA), x$night, FUN = function(v) max(v, -Inf, na.rm = TRUE))
  said[is.na(said) & x$m > end & x$m <= end + 60] <- "timmen efter båda"
  g <- interaction(said, ifelse(said %in% c("båda sover", "timmen efter båda"), "", part), drop = TRUE, sep = " ")
  cat("\n", paste(p, collapse = " mot "), ":", length(unique(x$night)), "nätter\n")
  print(do.call(rbind, lapply(split(x, g), function(y) {
    data.frame(
      timmar = round(nrow(y) / 60), minuter_med_steg = sprintf("%.1f%%", 100 * mean(y$step)),
      medianpuls = round(stats::median(y$pulse, na.rm = TRUE))
    )
  })))
}
if (length(args) > 2 && nzchar(args[3])) utils::write.csv(n, args[3], row.names = FALSE)
