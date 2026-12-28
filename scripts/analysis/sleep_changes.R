#!/usr/bin/env Rscript
# What changes in the stored history when sleep is imported again, and why?
# (sleep_sources.R compares the sources; this compares two caches.)
#
#   Rscript scripts/analysis/sleep_changes.R METRICS_DIR OLD.RData NEW.RData [to] [out.csv]
#
#   METRICS_DIR  health_export/metrics, or a copy: the files NEW was built from
#   OLD.RData    health_daily before, NEW.RData after (a forced import)
#   to           last night included (default: all)
#   out.csv      a row per night (and *_last30.csv, the table of the last 30)
#
# TRANING_DATA must point at the data whose summaries.RData readiness is to be
# computed with.
#
# Read-only. A night's change is split in two: what the parser now makes of the
# source that was chosen before (parse = its record now minus the old value)
# and the choice of another source (switch = new minus its record now). The
# larger part names the cause. A block is sleep with no gap over 30 minutes;
# the main block is the night's longest.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) stop("Ange METRICS_DIR OLD.RData NEW.RData")
to <- as.Date(if (length(args) > 3 && nzchar(args[4])) args[4] else "2100-01-01")
files <- list.files(args[1], "^sleep.*\\.json$", full.names = TRUE)

load_sleep <- function(path) {
  e <- new.env()
  load(path, envir = e)
  d <- as.data.frame(get(ls(e)[1], e))
  d <- d[grepl("^sleep_", d$metric) & d$date <= to, ]
  d$source <- gsub("\u00a0", " ", d$source)
  d
}
night_values <- function(d) {
  total <- d[d$metric == "sleep_totalSleep", ]
  staged <- unique(d$date[d$metric %in% .sleep_stages & d$value > 0])
  data.frame(
    date = total$date, hours = total$value, source = total$source,
    staged = total$date %in% staged
  )
}
old <- night_values(load_sleep(args[2]))
new <- night_values(load_sleep(args[3]))

records <- suppressMessages(lapply(files, function(f) {
  r <- .read_health_rows(f)
  r[grepl("^sleep_", r$metric), ]
}))
per_source <- as.data.frame(.longest_sleep_records(records))
per_source <- per_source[per_source$metric == "sleep_totalSleep", ]

# The asleep segments the parser counts, merged to blocks per night and source.
segments <- suppressMessages(do.call(rbind, lapply(files, function(f) {
  raw <- jsonlite::read_json(f)
  metrics <- raw$data$metrics %||% raw$metrics
  samples <- unlist(lapply(metrics, function(m) {
    if (identical(m$name, "sleep_analysis")) m$data
  }), recursive = FALSE)
  is_raw <- vapply(samples, function(s) is.null(s$totalSleep) && is.character(s$value), TRUE)
  if (!any(is_raw)) {
    return(NULL)
  }
  s <- as.data.frame(.segments_in_bed(.sleep_segments(samples[is_raw])))
  s <- s[s$metric_suffix %in% c("core", "deep", "rem", "asleep") & !is.na(s$from) & !is.na(s$to), ]
  s[c("date", "source", "from", "to")]
})))
segments <- unique(segments)
blocks <- do.call(rbind, lapply(split(segments, paste(segments$date, segments$source)), function(x) {
  x <- x[order(x$from), ]
  id <- cumsum(c(TRUE, x$from[-1] - utils::head(cummax(x$to), -1) > 1800))
  do.call(rbind, lapply(split(x, id), function(b) {
    end <- cummax(b$to)
    data.frame(
      date = b$date[1], source = b$source[1], from = min(b$from), to = max(b$to),
      hours = sum(pmax(0, b$to - pmax(b$from, c(-Inf, utils::head(end, -1))))) / 3600
    )
  }))
}))
at <- function(x) format(as.POSIXct(x, origin = "1970-01-01"), "%H:%M", tz = "Europe/Stockholm")
blocks$begins <- as.integer(substr(at(blocks$from), 1, 2))
blocks$key <- paste(blocks$date, blocks$source)
# Gap in hours between a block and its night's main block, edge to edge.
blocks <- do.call(rbind, lapply(split(blocks, blocks$key), function(x) {
  m <- x[which.max(x$hours), ]
  x$main <- x$from == m$from
  x$gap <- pmax(0, x$from - m$to, m$from - x$to) / 3600
  x
}))

n <- merge(old, new, by = "date", all = TRUE, suffixes = c("_old", "_new"))
n$same_now <- per_source$value[match(paste(n$date, n$source_old), paste(per_source$date, per_source$source))]
n$delta <- n$hours_new - n$hours_old
n$parse <- n$same_now - n$hours_old
n$switched <- n$hours_new - n$same_now
count <- table(blocks$key)
n$blocks_old <- as.integer(count[paste(n$date, n$source_old)])
n$year <- format(n$date, "%Y")
n$cause <- with(n, ifelse(is.na(same_now), "annat: källan saknas nu",
  ifelse(source_old != source_new & abs(switched) >= abs(parse), "byte av källa",
    ifelse(parse < 0, "överlapp/dubbletter rensas",
      ifelse(staged_old, "annat (stadier)",
        ifelse(!is.na(blocks_old) & blocks_old > 1, "flera block räknas", "flera segment i samma block")
      )
    )
  )
))

both <- n[!is.na(n$delta), ]
cat(
  "Nätter:", nrow(both), "gemensamma;", sum(is.na(n$hours_old)), "bara nya;",
  sum(is.na(n$hours_new)), "bara gamla. Byter källa:", sum(both$source_old != both$source_new), "\n"
)
for (dir in c(1, -1)) {
  x <- both[dir * both$delta > 1, ]
  cat("\n== Mer än 1 h", if (dir > 0) "längre" else "kortare", ":", nrow(x), "nätter\n")
  if (nrow(x) == 0) next
  cat("Orsak per år\n")
  print(stats::addmargins(table(x$cause, x$year)))
  cat("\nOrsak per ny källa\n")
  print(stats::addmargins(table(x$cause, x$source_new)))
  cat("\nFrån källa (rad) till källa (kolumn)\n")
  print(stats::addmargins(table(x$source_old, x$source_new)))
}
cat("\n== Nätter över 10 h och 12 h, gammalt och nytt, per år\n")
over <- function(h) tapply(h, both$year, sum)
print(cbind(
  old_10 = over(both$hours_old > 10), new_10 = over(both$hours_new > 10),
  old_12 = over(both$hours_old > 12), new_12 = over(both$hours_new > 12)
))
cat(
  "Totalt: över 10 h", sum(both$hours_old > 10), "->", sum(both$hours_new > 10),
  "; över 12 h", sum(both$hours_old > 12), "->", sum(both$hours_new > 12), "\n"
)
cat("Nätter nu över 10 h per ny källa\n")
print(table(both$source_new[both$hours_new > 10]))

# Blocks of the record each night now takes its hours from.
chosen <- blocks[blocks$key %in% paste(both$date, both$source_new), ]
chosen$delta <- both$delta[match(chosen$date, both$date)]
extra <- chosen[!chosen$main, ]
extra$daytime <- extra$begins >= 10 & extra$begins < 18
extra$gapclass <- cut(extra$gap, c(-1, 1, 2, 3, 4, 6, Inf), c("<=1", "1-2", "2-3", "3-4", "4-6", ">6"))
cat(
  "\n== Block utöver huvudblocket i vald post:", nrow(extra), "block,", round(sum(extra$hours)),
  "h på", length(unique(extra$date)), "nätter (nätter med segment:", length(unique(chosen$date)), ")\n"
)
cat(
  "Varav på nätter som blir >1 h längre:", sum(extra$delta > 1), "block,",
  round(sum(extra$hours[extra$delta > 1])), "h\n"
)
hour_of <- factor(extra$begins, c(18:23, 0:17))
cat("Antal block per starttimme\n")
print(table(hour_of))
cat("Timmar per starttimme\n")
print(round(tapply(extra$hours, hour_of, sum, default = 0)))
cat("Antal block per avstånd till huvudblocket (h) och dagtid (börjar 10-18)\n")
print(stats::addmargins(table(avstånd = extra$gapclass, dagtid = extra$daytime)))

cat("\n== Om block lades åt sidan: nätter vars timmar minskar, och över 10/12 h därefter\n")
rules <- list(
  "ingen regel" = logical(nrow(extra)),
  "börjar 10-18" = extra$daytime, "börjar 12-18" = extra$begins >= 12 & extra$begins < 18,
  "avstånd > 2 h" = extra$gap > 2, "avstånd > 3 h" = extra$gap > 3,
  "avstånd > 4 h" = extra$gap > 4, "avstånd > 6 h" = extra$gap > 6,
  "börjar 10-18 och avstånd > 2 h" = extra$daytime & extra$gap > 2,
  "börjar 10-18 eller avstånd > 6 h" = extra$daytime | extra$gap > 6
)
print(do.call(rbind, lapply(names(rules), function(r) {
  y <- extra[rules[[r]], ]
  less <- tapply(y$hours, as.character(y$date), sum)
  cut_h <- less[as.character(both$date)]
  h <- both$hours_new - ifelse(is.na(cut_h), 0, cut_h)
  data.frame(
    regel = r, block = nrow(y), timmar = round(sum(y$hours)), nätter = length(less),
    minskar_30min = sum(less > 0.5), över_10h = sum(h > 10), över_12h = sum(h > 12),
    blir_1h_längre = sum(h - both$hours_old > 1)
  )
})), row.names = FALSE)

night_blocks <- function(date, source) {
  b <- blocks[blocks$key == paste(date, source), ]
  if (nrow(b) == 0) {
    return("(inga segment)")
  }
  b <- b[order(b$from), ]
  paste(sprintf("%s-%s (%.1f)", at(b$from), at(b$to), b$hours), collapse = ", ")
}
# A night whose own main block begins in the daytime: no rule on the other
# blocks touches it.
day <- chosen[chosen$main & chosen$begins >= 10 & chosen$begins < 18, ]
cat("\n== Nätter vars huvudblock börjar 10-18:", nrow(day), "\n")
for (i in seq_len(nrow(day))) {
  r <- both[match(day$date[i], both$date), ]
  others <- setdiff(blocks$source[blocks$date == r$date], r$source_new)
  cat(sprintf(
    "%s | %.1f %s -> %.1f %s: %s\n", r$date, r$hours_old, r$source_old, r$hours_new,
    r$source_new, night_blocks(r$date, r$source_new)
  ))
  for (o in others) cat("   även", o, ":", night_blocks(r$date, o), "\n")
}

cat("\n== De 20 största ändringarna\n")
top <- utils::head(both[order(-abs(both$delta)), ], 20)
for (i in seq_len(nrow(top))) {
  r <- top[i, ]
  cat(sprintf(
    "%s | %.1f %s -> %.1f %s | %s\n   ny: %s\n", r$date, r$hours_old, r$source_old,
    r$hours_new, r$source_new, r$cause, night_blocks(r$date, r$source_new)
  ))
  if (r$source_old != r$source_new) cat("   gamla källan:", night_blocks(r$date, r$source_old), "\n")
}
changed <- both[abs(both$delta) > 0.05, ]
cat("\n== Ändrade nätter (över 3 min):", nrow(changed), "\n")
if (nrow(changed) < 50) {
  for (i in seq_len(nrow(changed))) {
    r <- changed[i, ]
    cat(sprintf(
      "%s %.1f %s -> %.1f %s | ny: %s\n", r$date, r$hours_old, r$source_old, r$hours_new,
      r$source_new, night_blocks(r$date, r$source_new)
    ))
  }
}

# What a night that lost an hour was made of, for judging the new value.
in_bed <- load_sleep(args[3])
in_bed <- in_bed[in_bed$metric == "sleep_inBed", ]
cat("\n== Alla nätter mer än 1 h kortare\n")
short <- both[both$delta < -1, ]
for (i in seq_len(nrow(short))) {
  r <- short[i, ]
  others <- per_source[per_source$date == r$date, ]
  cat(sprintf(
    "%s %.1f %s -> %.1f %s | %s | i sängen %.1f | alla källor: %s\n   ny: %s\n",
    r$date, r$hours_old, r$source_old, r$hours_new, r$source_new, r$cause,
    in_bed$value[match(r$date, in_bed$date)],
    paste(sprintf("%s %.1f", others$source, others$value), collapse = ", "),
    night_blocks(r$date, r$source_new)
  ))
}
cat("\n== Nätter över 12 h nu\n")
for (i in which(both$hours_new > 12)) {
  r <- both[i, ]
  cat(sprintf(
    "%s %.1f (före %.1f) %s: %s\n", r$date, r$hours_new, r$hours_old, r$source_new,
    night_blocks(r$date, r$source_new)
  ))
}

# Several nights on one date: sleep of a source outside its own time in bed,
# before the parser drops any of it. A block that overlaps other sleep of the
# source is a moved copy.
samples <- unlist(lapply(files, function(f) {
  raw <- jsonlite::read_json(f)
  unlist(lapply(raw$data$metrics %||% raw$metrics, function(m) {
    if (identical(m$name, "sleep_analysis")) m$data
  }), recursive = FALSE)
}), recursive = FALSE)
samples <- samples[vapply(samples, function(s) is.null(s$totalSleep) && is.character(s$value), TRUE)]
field <- function(name) vapply(samples, function(s) as.character(s[[name]] %||% s$date), "")
starts <- field("startDate")
ends <- field("endDate")
seg <- data.frame(
  date = as.Date(substr(ends, 1, 10)), source = gsub("\u00a0", " ", field("source")),
  stage = unname(.sleep_stage_map[field("value")]),
  from = as.numeric(lubridate::ymd_hms(starts, quiet = TRUE)),
  to = as.numeric(lubridate::ymd_hms(ends, quiet = TRUE))
)
evening <- as.integer(substr(starts, 12, 13)) >= 18
seg$date[evening] <- as.Date(substr(starts[evening], 1, 10)) + 1
seg <- unique(seg[!is.na(seg$stage) & seg$stage != "awake" & !is.na(seg$from) & !is.na(seg$to), ])
sleep <- seg[seg$stage != "inBed", ]
found <- list()
for (x in split(seg, paste(seg$date, seg$source))) {
  bed <- .time_in_bed(x$from[x$stage == "inBed"], x$to[x$stage == "inBed"])
  y <- x[x$stage != "inBed", ]
  out <- is.finite(bed[1]) & (y$to <= bed[1] | y$from >= bed[2])
  if (!any(out) || all(out)) next
  inside <- .covered(y$from[!out], y$to[!out]) / 3600
  o <- y[out, ]
  o <- o[order(o$from), ]
  id <- cumsum(c(TRUE, o$from[-1] - utils::head(cummax(o$to), -1) > 1800))
  for (b in split(o, id)) {
    hours <- .covered(b$from, b$to) / 3600
    if (hours < 1) next
    rest <- sleep[sleep$source == b$source[1] &
      !paste(sleep$from, sleep$to) %in% paste(b$from, b$to), ]
    over <- rest$from < max(b$to) & rest$to > min(b$from)
    found[[length(found) + 1]] <- data.frame(
      date = b$date[1], source = b$source[1], hours = hours, inside = inside,
      overlap = .covered(pmax(rest$from[over], min(b$from)), pmin(rest$to[over], max(b$to))) / 3600 * any(over),
      starts = as.integer(substr(at(min(b$from)), 1, 2))
    )
  }
}
found <- do.call(rbind, found)
found$kind <- with(found, ifelse(overlap > 0, "kopia (överlappar annan sömn)",
  ifelse(hours > inside, "enda posten, längre än i sängen", "enda posten, kortare")
))
cat("\n== Block om minst 1 h utanför källans tid i sängen:", nrow(found), "\n")
print(table(found$source, format(found$date, "%Y")))
print(table(found$source, found$kind))
print(stats::aggregate(cbind(hours, inside, overlap, starts) ~ kind, found, stats::median))
cat("\n")
print(format(found[found$kind == "enda posten, längre än i sängen", ], digits = 2), row.names = FALSE)

# The stage share of the score, taken of the stages' own sum or of the total.
cat("\n== Sömnpoäng som ändras av att stadiernas andel tas på deras egen summa\n")
for (i in 2:3) {
  d <- load_sleep(args[i])
  w <- stats::reshape(d[c("date", "metric", "value")], idvar = "date", timevar = "metric", direction = "wide")
  g <- function(m) w[[paste0("value.sleep_", m)]] %||% rep(NA_real_, nrow(w))
  total <- g("totalSleep")
  a <- .score_sleep(total, g("deep"), g("rem"))
  b <- .score_sleep(total, g("deep"), g("rem"), dplyr::coalesce(g("deep") + g("rem") + g("core"), total))
  year <- w$date >= min(to, max(w$date)) - 364
  diff <- (abs(a - b) > 1e-9) %in% TRUE
  unstaged <- (g("deep") + g("rem") + dplyr::coalesce(g("core"), 0) == 0) %in% TRUE
  cat(
    c("gammal cache", "ny cache")[i - 1], "(utan stadier men med nollor:", sum(diff & unstaged), ")", ": senaste året", sum(diff & year), "dagar av", sum(year),
    "; hela historiken", sum(diff), "av", nrow(w), "\n"
  )
}

# The readiness of each day with either cache; needs $TRANING_DATA/cache.
cat("\n== Senaste 30 nätterna (timmar och källa; beredskap) och årets byten av färg\n")
e <- new.env()
load(file.path(Sys.getenv("TRANING_DATA"), "cache", "summaries.RData"), envir = e)
readiness <- lapply(args[2:3], function(path) {
  h <- new.env()
  load(path, envir = h)
  suppressMessages(compute_readiness(get(ls(h)[1], h), get(ls(e)[1], e), before = min(to, Sys.Date())))
})
last <- max(n$date)
day <- seq(last - 364, last, by = 1)
for (i in 1:2) {
  r <- readiness[[i]][match(day, readiness[[i]]$date), ]
  status <- as.character(r$readiness_status)
  r <- ifelse(is.na(status), "saknas", paste(status, round(r$readiness_score)))
  readiness[[i]] <- r
}
colour <- function(x) sub(" .*", "", x)
cat("Byten (gammal -> ny):\n")
changed <- colour(readiness[[1]]) != colour(readiness[[2]])
print(table(paste(colour(readiness[[1]]), "->", colour(readiness[[2]]))[changed]))
cat("Totalt", sum(changed), "av", length(day), "dagar\n")

# The last year: the source, the hours and the HRV that sleep's window gives.
year <- n[n$date > last - 365 & !is.na(n$delta), ]
cat("Byter källa:", sum(year$source_old != year$source_new), "av", nrow(year), "nätter\n")
cat(
  "Ändring i timmar, median [5 %, 95 %]:",
  sprintf("%+.2f [%+.2f, %+.2f]", stats::median(year$delta), stats::quantile(year$delta, .05), stats::quantile(year$delta, .95)), "\n"
)
hrv <- lapply(args[2:3], function(path) {
  h <- new.env()
  load(path, envir = h)
  as.data.frame(get(ls(h)[1], h))
})
for (metric in c("heart_rate_variability", "heart_rate_variability_rmssd")) {
  a <- hrv[[1]][hrv[[1]]$metric == metric & hrv[[1]]$date %in% day, ]
  b <- hrv[[2]][hrv[[2]]$metric == metric, ]
  ratio <- b$value[match(a$date, b$date)] / a$value
  moved <- ratio[which(abs(ratio - 1) > 1e-9)]
  cat(sprintf(
    "%s: %d av %d nätter ändras, %d mer än 10 %%, mediankvot %.3f\n",
    metric, length(moved), length(ratio), sum(abs(moved - 1) > .1), stats::median(moved)
  ))
}
short <- c("Apple Watch för Kristian" = "ur", "Sleep Cycle" = "SC", AutoSleep = "AS")
night <- function(h, src) ifelse(is.na(h), "saknas", sprintf("%.1f %s", h, short[src]))
m <- n[match(utils::tail(day, 30), n$date), ]
table30 <- data.frame(
  natt = utils::tail(day, 30), före = night(m$hours_old, m$source_old), efter = night(m$hours_new, m$source_new),
  beredskap_före = utils::tail(readiness[[1]], 30), beredskap_efter = utils::tail(readiness[[2]], 30)
)
print(table30, row.names = FALSE)
if (length(args) > 4) {
  utils::write.csv(n, args[5], row.names = FALSE)
  utils::write.csv(table30, sub("\\.csv$", "_last30.csv", args[5]), row.names = FALSE)
}
