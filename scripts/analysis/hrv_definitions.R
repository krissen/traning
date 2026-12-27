#!/usr/bin/env Rscript
# Compare ways of reducing a day's HRV measurements to one value, and what
# each would do to the readiness colour.
#
#   Rscript scripts/analysis/hrv_definitions.R [--days=365] [--csv=FILE]
#
# Reads $TRANING_DATA (canonical HRV files, sleep windows and training load)
# and writes nothing there. "lagrat" is the value in health_daily.RData. The
# other definitions are computed from the files: the day's mean and median,
# and the mean and median of the measurements inside the sleep window (which
# may start the evening before). The period ends at the newest HRV file.
# --csv writes one row per day with every value, score and colour.

args <- commandArgs(trailingOnly = TRUE)
option <- function(name, default) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) == 1) sub("^[^=]*=", "", hit) else default
}
n_days <- as.integer(option("days", "365"))
csv <- option("csv", "")

script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])
pkgload::load_all(file.path(dirname(normalizePath(script)), "..", ".."),
  quiet = TRUE
)

files <- list.files(
  file.path(.hae_dir(), "canonical", "heart_rate_variability"),
  pattern = "^\\d{4}-\\d{2}-\\d{2}\\.json$", full.names = TRUE
)
file_dates <- as.Date(sub("\\.json$", "", basename(files)))
to <- max(file_dates)
from <- to - n_days + 1
# A month more than the period, so that the rolling baselines are filled.
files <- files[file_dates >= from - 31]

# Early 2026 the export put the day's mean first, as a sample at 00:00:00.
# It is not a measurement and is told apart by its value.
read_samples <- function(path) {
  s <- jsonlite::fromJSON(path, simplifyVector = FALSE)$samples
  d <- tibble::tibble(
    at = as.POSIXct(substr(.pluck(s, "date"), 1, 19), tz = "UTC"),
    ms = as.numeric(.pluck(s, "qty"))
  )
  midnight <- format(d$at, "%H:%M:%S") == "00:00:00"
  if (sum(midnight) == 1 && !all(midnight)) {
    is_mean <- abs(d$ms[midnight] - mean(d$ms[!midnight])) < 0.5
    if (is_mean) d <- d[!midnight, ]
    d$had_mean <- is_mean
  } else {
    d$had_mean <- FALSE
  }
  d
}
.pluck <- function(samples, field) {
  vapply(samples, function(s) as.character(s[[field]]), character(1))
}

samples <- dplyr::bind_rows(lapply(files, read_samples))
samples$day <- as.Date(samples$at)
health <- load_health_data()

window <- health[
  health$metric %in% c("sleep_sleepStart", "sleep_sleepEnd"),
  c("date", "metric", "value")
] |>
  tidyr::pivot_wider(names_from = "metric", values_from = "value")
midnight <- as.POSIXct(paste(window$date, "00:00:00"), tz = "UTC")
# Hours after 18 belong to the evening before the date of the night.
start_h <- window$sleep_sleepStart - ifelse(window$sleep_sleepStart >= 18, 24, 0)
window$from <- midnight + start_h * 3600
window$to <- midnight + window$sleep_sleepEnd * 3600
night <- dplyr::inner_join(
  samples, window[, c("date", "from", "to")],
  by = dplyr::join_by(dplyr::between("at", "from", "to"))
)

per_day <- samples |>
  dplyr::summarise(
    n = dplyr::n(), had_mean = any(.data$had_mean),
    dygnsmedel = mean(.data$ms), dygnsmedian = stats::median(.data$ms),
    morgonmedel = mean(.data$ms[as.integer(format(.data$at, "%H")) < 7]),
    .by = "day"
  ) |>
  dplyr::rename(date = "day")
per_night <- night |>
  dplyr::summarise(
    n_natt = dplyr::n(),
    nattmedel = mean(.data$ms), nattmedian = stats::median(.data$ms),
    .by = "date"
  )
stored <- health[
  health$metric == "heart_rate_variability", c("date", "value")
]
names(stored)[2] <- "lagrat"
values <- stored |>
  dplyr::inner_join(per_day, by = "date") |>
  dplyr::left_join(per_night, by = "date")

definitions <- c(
  "lagrat", "dygnsmedel", "dygnsmedian", "nattmedel", "nattmedian"
)
summaries <- my_dbs_load(
  file.path(Sys.getenv("TRANING_DATA"), "cache", "summaries.RData"), "",
  load_myruns = FALSE
)$summaries
pmc <- compute_pmc(summaries, health_daily = health)

readiness <- function(definition) {
  with_values <- health |>
    dplyr::left_join(
      dplyr::select(values, "date", new = dplyr::all_of(definition)),
      by = "date"
    ) |>
    dplyr::filter(
      .data$metric != "heart_rate_variability" | .data$date >= from - 31
    ) |>
    dplyr::mutate(value = ifelse(
      .data$metric == "heart_rate_variability", .data$new, .data$value
    )) |>
    dplyr::filter(!is.na(.data$value)) |>
    dplyr::select(-"new")
  r <- compute_readiness(with_values, summaries, pmc = pmc)
  r[r$date >= from & r$date <= to, ]
}
results <- lapply(stats::setNames(definitions, definitions), readiness)

period <- values[values$date >= from & values$date <= to, ]
base <- results$lagrat
cat(sprintf(
  "%s till %s: %d dygn med HRV, median %g mätningar per dygn, %g per natt\n",
  from, to, nrow(period), stats::median(period$n),
  stats::median(period$n_natt, na.rm = TRUE)
))
cat(sprintf(
  "Dygn där filens första värde är exportens dygnsmedel: %d\n\n",
  sum(period$had_mean)
))

out <- lapply(definitions, function(d) {
  r <- results[[d]]
  r <- r[match(base$date, r$date), ]
  both <- !is.na(base$readiness_status) & !is.na(r$readiness_status)
  day_to_day <- stats::sd(diff(log(period[[d]][order(period$date)])), na.rm = TRUE)
  data.frame(
    definition = d,
    dygn = sum(!is.na(period[[d]])),
    medel_ms = round(mean(period[[d]], na.rm = TRUE), 1),
    avvik_pct = round(100 * stats::median(
      abs(period$lagrat / period[[d]] - 1),
      na.rm = TRUE
    ), 1),
    korr = round(stats::cor(period$lagrat, period[[d]], use = "complete"), 2),
    sd_dag_till_dag = round(day_to_day, 3),
    hrv_flagga = sum(r$hrv_flag, na.rm = TRUE),
    gron = sum(r$readiness_status == "Grön", na.rm = TRUE),
    gul = sum(r$readiness_status == "Gul", na.rm = TRUE),
    rod = sum(r$readiness_status == "Röd", na.rm = TRUE),
    byter_farg = sum(base$readiness_status[both] != r$readiness_status[both]),
    andrad_poang = round(mean(abs(
      base$readiness_score[both] - r$readiness_score[both]
    )), 1)
  )
})
print(dplyr::bind_rows(out), row.names = FALSE)

cat("\nFärg med lagrat värde (rader) mot varje definition (kolumner):\n")
for (d in definitions[-1]) {
  r <- results[[d]]
  cat("\n", d, "\n", sep = "")
  print(table(base$readiness_status, r$readiness_status[match(base$date, r$date)]))
}

moved <- abs(period$morgonmedel / period$dygnsmedel - 1)
cat(sprintf(
  paste0(
    "\nDygnsmedel kl. 07 mot hela dygnet: %.1f procent i median, ",
    "över 10 procent %d av %d dygn\n"
  ),
  100 * stats::median(moved, na.rm = TRUE),
  sum(moved > 0.1, na.rm = TRUE), sum(!is.na(moved))
))

if (nzchar(csv)) {
  daily <- period[order(period$date), setdiff(names(period), "had_mean")]
  for (d in definitions) {
    i <- match(daily$date, results[[d]]$date)
    daily[[paste0("poang_", d)]] <- round(results[[d]]$readiness_score[i], 1)
    daily[[paste0("farg_", d)]] <- results[[d]]$readiness_status[i]
  }
  utils::write.csv(daily, csv, row.names = FALSE)
  cat("Per dygn: ", csv, "\n", sep = "")
}
