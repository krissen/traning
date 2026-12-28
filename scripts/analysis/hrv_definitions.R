#!/usr/bin/env Rscript
# Measure the HRV series: how many measurements each night has, what to do on
# a night without sleep data, how much the values vary, how long the baseline
# has to be, and what other definitions of the day's value would do to the
# readiness colour.
#
#   Rscript scripts/analysis/hrv_definitions.R [--days=365] [--csv=FILE]
#
# Reads $TRANING_DATA (canonical HRV files, sleep windows and training load)
# and writes nothing there. RMSSD is measured from its first day, SDNN over
# the year before. "vaken_pct" is the share of measurements a clock window
# would take in outside the recorded sleep. "slump_pct" is how often a week
# falls below the normal zone when nothing has changed (the nights shuffled).
# The last table compares with the night mean that is stored, over --days.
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

health <- load_health_data()
windows <- .sleep_windows(health)
set.seed(1)
switch_date <- as.Date("2026-09-26") # first day with RMSSD

# --- Night window: how many measurements, and what to do without sleep data ---

# Clock window on every morning in `dates`, "HH" to "HH".
fixed_window <- function(dates, from_h, to_h) {
  tibble::tibble(
    date = dates, from = .clock_time(dates, from_h), to = .clock_time(dates, to_h)
  )
}
# The median window of the 28 days before, in hours from midnight.
usual_window <- function(dates) {
  at <- function(x, d) {
    as.numeric(difftime(x, .clock_time(d, 0), units = "hours"))
  }
  from_h <- at(windows$from, windows$date)
  to_h <- at(windows$to, windows$date)
  rows <- lapply(dates, function(d) {
    near <- windows$date < d & windows$date >= d - 28
    start <- stats::median(from_h[near])
    if (sum(near) < 7) {
      return(NULL)
    }
    tibble::tibble(
      date = d,
      from = .clock_time(d - (start < 0), start %% 24),
      to = .clock_time(d, stats::median(to_h[near]))
    )
  })
  dplyr::bind_rows(rows)
}

in_window <- function(samples, w) {
  dplyr::inner_join(samples, w,
    by = dplyr::join_by(dplyr::between("at", "from", "to"))
  )
}

nights_table <- function(samples, from, to) {
  dates <- seq(from, to, by = "day")
  known <- windows[windows$date %in% dates, ]
  lost <- as.Date(setdiff(dates, known$date))
  rules <- list(
    "bara somnfil" = NULL, "00-06" = fixed_window(dates, 0, 6),
    "01-05" = fixed_window(dates, 1, 5), "egen vana 28 d" = usual_window(dates)
  )
  dplyr::bind_rows(lapply(names(rules), function(rule) {
    r <- rules[[rule]]
    extra <- if (is.null(r)) known[0, ] else r[r$date %in% lost, ]
    got <- in_window(samples, dplyr::bind_rows(known, extra))
    # Awake: what the rule would take in outside the sleep on known nights.
    leak <- NA_real_
    if (!is.null(r)) {
      tried <- in_window(samples, r[r$date %in% known$date, ])
      asleep <- dplyr::semi_join(tried, in_window(samples, known), by = "at")
      leak <- 1 - nrow(asleep) / nrow(tried)
    }
    data.frame(
      utan_somndata = rule, dygn = length(dates),
      med_natt = dplyr::n_distinct(got$date), vaken_pct = round(100 * leak, 1)
    )
  }))
}

baseline_table <- function(ln, draws = 4000) {
  below <- function(n) {
    mean(replicate(draws, {
      x <- sample(ln, n + 7, replace = n + 7 > length(ln))
      base <- x[seq_len(n)]
      (mean(x[-seq_len(n)]) - mean(base)) / stats::sd(base) < -.hrv_zone_sd
    }))
  }
  n <- c(7, 10, 14, 21, 28, 42, 60)
  data.frame(
    natter_i_basen = n, slump_pct = round(100 * vapply(n, below, numeric(1)), 1)
  )
}

sd_step <- function(date, x) {
  o <- order(date)
  step <- as.numeric(diff(date[o])) == 1
  stats::sd(diff(x[o])[step], na.rm = TRUE)
}

# The day's value under each definition, in ms.
other_definitions <- function(s, measure) {
  asleep <- in_window(s, windows) |>
    dplyr::summarise(nattmedian = stats::median(.data$ms), .by = "date")
  s |>
    dplyr::summarise(
      forsta = .data$ms[which.min(.data$at)], dygnsmedel = mean(.data$ms),
      dygnsmedian = stats::median(.data$ms), .by = "day"
    ) |>
    dplyr::left_join(asleep, by = c(day = "date")) |>
    dplyr::mutate(metric = .hrv_metrics[[measure]])
}

values <- NULL
for (measure in names(.hrv_metrics)) {
  s <- .read_hrv_samples(
    file.path(.hae_dir(), "canonical", .hrv_metrics[[measure]])
  )
  s$day <- as.Date(format(s$at, "%Y-%m-%d"))
  values <- dplyr::bind_rows(values, other_definitions(s, measure))
  if (measure == "RMSSD") {
    period <- c(switch_date, max(s$day))
  } else {
    period <- switch_date - c(365, 1)
  }
  dates <- seq(period[1], period[2], by = "day")
  s <- s[s$day >= period[1] - 1 & s$day <= period[2], ]
  cat(sprintf(
    "== %s %s till %s: %d dygn, %d med matning ==\n", measure, period[1],
    period[2], length(dates), sum(dates %in% s$day)
  ))
  night <- in_window(s, windows[windows$date %in% dates, ]) |>
    dplyr::summarise(n = dplyr::n(), ln = mean(log(.data$ms)), .by = "date")
  day <- s[s$day %in% dates, ] |>
    dplyr::summarise(
      n_dygn = dplyr::n(), ln_dygn = mean(log(.data$ms)),
      ln_forsta = log(.data$ms[which.min(.data$at)]), .by = "day"
    )
  both <- dplyr::inner_join(night, day, by = c(date = "day"))
  q <- stats::quantile(night$n, c(0, 0.1, 0.5, 0.9, 1))
  cat(sprintf(
    "Matningar i somnfonstret: min %g, p10 %g, median %g, p90 %g, max %g\n",
    q[1], q[2], q[3], q[4], q[5]
  ))
  cat(sprintf(
    "Natter med 1 matning: %d, under 3: %d. Median per dygn: %g\n",
    sum(night$n == 1), sum(night$n < 3), stats::median(day$n_dygn)
  ))
  cat(sprintf(
    "Nattmedel (ln) %.2f = %.1f ms, dygnsmedel %.2f = %.1f ms, korr %.2f\n",
    mean(both$ln), exp(mean(both$ln)), mean(both$ln_dygn),
    exp(mean(both$ln_dygn)), stats::cor(both$ln, both$ln_dygn)
  ))
  cat(sprintf(
    paste0(
      "SD mellan dygn / fran dag till dag (ln): natt %.3f / %.3f, ",
      "dygn %.3f / %.3f, forsta %.3f / %.3f\n\n"
    ),
    stats::sd(night$ln), sd_step(night$date, night$ln),
    stats::sd(day$ln_dygn), sd_step(day$day, day$ln_dygn),
    stats::sd(day$ln_forsta), sd_step(day$day, day$ln_forsta)
  ))
  print(nights_table(s, period[1], period[2]), row.names = FALSE)
  cat("\n")
  print(baseline_table(night$ln), row.names = FALSE)
  cat("\n")
}

definitions <- c(
  "nattmedel", "nattmedian", "dygnsmedel", "dygnsmedian", "forsta"
)
summaries <- my_dbs_load(
  file.path(Sys.getenv("TRANING_DATA"), "cache", "summaries.RData"), "",
  load_myruns = FALSE
)$summaries
pmc <- compute_pmc(summaries, health_daily = health)
to <- max(health$date[health$metric %in% .hrv_metrics])
from <- to - n_days + 1

readiness <- function(definition) {
  h <- health
  if (definition != "nattmedel") {
    h <- dplyr::bind_rows(
      h[!h$metric %in% .hrv_metrics, ],
      dplyr::select(
        values, "metric",
        date = "day", value = dplyr::all_of(definition)
      )
    )
  }
  compute_readiness(h, summaries, pmc = pmc, after = from, before = to)
}
results <- lapply(stats::setNames(definitions, definitions), readiness)
base <- results$nattmedel

cat(sprintf("== Dagsform %s till %s med andra dygnsvarden ==\n", from, to))
print(dplyr::bind_rows(lapply(definitions, function(d) {
  r <- results[[d]][match(base$date, results[[d]]$date), ]
  colour <- factor(r$readiness_status, c("Grön", "Gul", "Röd"))
  data.frame(
    definition = d, bedomda = sum(!is.na(r$hrv_z)),
    hrv_flagga = sum(r$hrv_score < 50, na.rm = TRUE),
    gron = sum(colour == "Grön", na.rm = TRUE),
    gul = sum(colour == "Gul", na.rm = TRUE),
    rod = sum(colour == "Röd", na.rm = TRUE),
    byter_farg = sum(base$readiness_status != r$readiness_status, na.rm = TRUE)
  )
})), row.names = FALSE)

if (nzchar(csv)) {
  daily <- base["date"]
  for (d in definitions) {
    r <- results[[d]][match(base$date, results[[d]]$date), ]
    daily[[paste0("ms_", d)]] <- round(r$hrv_ms, 1)
    daily[[paste0("poang_", d)]] <- round(r$readiness_score, 1)
    daily[[paste0("farg_", d)]] <- r$readiness_status
  }
  utils::write.csv(daily, csv, row.names = FALSE)
  cat("Per dygn: ", csv, "\n", sep = "")
}
