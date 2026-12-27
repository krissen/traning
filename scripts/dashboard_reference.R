#!/usr/bin/env Rscript
# What Översikt and Träning must show, computed by R without the dashboard build.
# Used by scripts/check_dashboard_parity.py:
#   Rscript scripts/dashboard_reference.R CASES.json OUT.json
# CASES.json: [{"name": "6w", "from": null, "to": null}, ...]; from/to are only
# read for names that are not a preset.

suppressMessages(devtools::load_all(".", quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
cases <- jsonlite::fromJSON(args[1], simplifyVector = FALSE)

td <- load_session_data()
summaries <- td@summaries

# Same windows as app/tRanat/modules/mod_date_preset.R.
window_of <- function(case) {
  today <- Sys.Date()
  days <- c(
    "7d" = 7, "4w" = 28, "6w" = 42, "3m" = 90, "6m" = 182,
    "12m" = 365, "2y" = 730, "5y" = 1826
  )
  if (case$name == "all") {
    list(from = NULL, to = NULL)
  } else if (case$name %in% names(days)) {
    list(from = today - days[[case$name]], to = today)
  } else if (case$name == "ytd") {
    list(from = as.Date(format(today, "%Y-01-01")), to = today)
  } else {
    list(from = as.Date(case$from), to = as.Date(case$to))
  }
}

windows <- lapply(cases, function(case) {
  w <- window_of(case)
  readiness <- suppressMessages(report_readiness(td,
    n = .Machine$integer.max, from = w$from, to = w$to
  ))
  readiness <- readiness[!is.na(readiness$Beredskap), ]
  readiness <- readiness[order(readiness$Datum), ]

  # The weekly volume of mod_overview.R; no report_*() gives weekly sums.
  running <- summaries[which(stringr::str_detect(summaries$sport, "running")), ]
  running <- .filter_running_range(running, w$from, w$to)
  week <- lubridate::floor_date(as.Date(running$sessionStart), "week",
    week_start = 1
  )
  km <- tapply(
    as.numeric(running$distance) / 1000, format(week), sum,
    na.rm = TRUE
  )

  list(
    name = case$name,
    readiness = data.frame(
      date = format(readiness$Datum), value = readiness$Beredskap
    ),
    volume = data.frame(date = as.character(names(km)), value = as.numeric(km))
  )
})

runs <- report_runs_year_month(td, n = 10, recent = TRUE)

# The KPI values exactly as mod_overview.R picks and prints them.
pmc <- compute_pmc(summaries, health_daily = td@health_daily)
ready <- compute_readiness(td@health_daily, summaries, pmc = pmc)
volume <- compute_acwr(summaries, sport = "running", mode = "km")
acwr <- compute_acwr(summaries, sport = "all", health_daily = td@health_daily)
latest <- function(data, column) {
  data <- data[!is.na(data[[column]]), ]
  data[[column]][which.max(data$date)]
}
tsb <- round(latest(pmc, "tsb"))
kpi <- c(
  as.character(round(latest(ready, "readiness_score"))),
  paste0(fmt_dec_sv(latest(volume, "weekly_km"), trim_zero = TRUE), " km"),
  as.character(round(latest(pmc, "ctl"))),
  paste0(
    tsb, " — ",
    local({
      raw <- latest(pmc, "tsb")
      if (raw > 10) {
        "Låg belastning"
      } else if (raw >= -5) {
        "I balans"
      } else if (raw >= -20) {
        "Tyngre period"
      } else {
        "Djup belastning"
      }
    })
  ),
  fmt_dec_sv(round(latest(acwr, "acwr"), 2), digits = 2)
)

# Träning: the tables are report_*() as the Shiny app calls them; the charts
# show the same reports over every day of the window.
columns <- function(df) {
  lapply(as.list(df), function(x) I(if (inherits(x, "Date")) format(x) else x))
}
reports <- function(sport, from, to) {
  list(
    pmc = columns(report_pmc(td, from = from, to = to, sport = sport)),
    acwr = columns(report_acwr(td, from = from, to = to, sport = sport)),
    monotony = columns(report_monotony(td, from = from, to = to, sport = sport))
  )
}
sports <- unlist(lapply(.sport_choices(), unname), use.names = FALSE)
training <- lapply(stats::setNames(nm = sports), function(sport) {
  pmc <- compute_pmc(summaries, sport = sport, health_daily = td@health_daily)
  band <- ifelse(pmc$tsb > 10, "low", ifelse(pmc$tsb >= -5, "balance",
    ifelse(pmc$tsb >= -20, "heavy", "deep")
  ))
  list(
    full = reports(sport, as.Date("1900-01-01"), NULL),
    band = as.list(stats::setNames(band, format(pmc$date))),
    windows = lapply(cases, function(case) {
      w <- window_of(case)
      # The data of the Shiny chart itself; an empty chart has none.
      pace <- fetch.plot.pace_week_delta(summaries,
        from = w$from, to = w$to, sport = sport
      )$data
      if (!is.data.frame(pace) || !"delta" %in% names(pace)) {
        pace <- data.frame(week_start = as.Date(character(0)), delta = numeric(0))
      }
      c(
        reports(sport, w$from, w$to),
        list(pace = columns(pace[c("week_start", "delta")]))
      )
    })
  )
})

jsonlite::write_json(
  list(
    training = training,
    windows = windows,
    kpi = kpi,
    runs = data.frame(
      Datum = sprintf("%d-%02d-%02d", runs$`År`, runs$`Mån`, runs$Dag),
      Km = runs$Km, Tempo = runs$Tempo, HR = runs$HR
    ),
    facts = unname(vapply(
      compute_fun_facts(summaries), function(f) as.character(f$string),
      character(1)
    ))
  ),
  args[2],
  auto_unbox = TRUE, na = "null", digits = 8
)
