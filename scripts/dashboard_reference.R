#!/usr/bin/env Rscript
# What the dashboard tabs must show, computed by R without the dashboard build.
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
  local({
    # The latest day, also when it has no score.
    score <- ready$readiness_score[which.max(ready$date)]
    if (is.na(score)) "—" else as.character(round(score))
  }),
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

# Utveckling and Löpprofil: the tables are report_*(), the charts the data of
# the Shiny plots. Where the dashboard deliberately selects sessions otherwise
# (cumulative km, heat map, ISO weeks), the values are computed here.
frame <- function(df) columns(as.data.frame(df))
# A Shiny plot that fails or is empty has no data to compare with.
plot_data <- function(expr, pick = function(p) p$data) {
  tryCatch(
    {
      data <- suppressWarnings(suppressMessages(pick(expr)))
      if (is.data.frame(data) && nrow(data) > 0 && ncol(data) > 0) frame(data) else NULL
    },
    error = function(e) NULL
  )
}
today <- Sys.Date()
periods <- c(
  lapply(c(7, 30, 90, 180, 365), function(n) c(today - n, today)),
  list(c(as.Date(min(summaries$sessionStart, na.rm = TRUE)), today)),
  lapply(cases[!vapply(cases, function(c) is.null(c$from), logical(1))], function(c) {
    as.Date(c(c$from, c$to))
  })
)
profile <- lapply(stats::setNames(nm = sports), function(sport) {
  s <- .filter_sport(summaries, sport)
  s <- s[!is.na(s$sessionStart), ]
  km <- as.numeric(s$distance) / 1000
  month_start <- as.Date(format(today, "%Y-%m-01"))
  recent <- report_runs_year_month(td,
    from = month_start, to = seq(month_start, by = "month", length.out = 2)[2],
    sport = sport, recent = TRUE
  )
  since <- format(s$sessionStart, "%G") >= "2005"
  weeks <- tapply(km[since], format(s$sessionStart[since], "%G-%V"), sum, na.rm = TRUE)
  list(
    monthstatus = frame(report_monthstatus(td, sport = sport)),
    monthlast = frame(report_monthlast(td, sport = sport)),
    yearstatus = frame(report_yearstatus(td, sport = sport)),
    yearstop = frame(report_yearstop(td, sport = sport)),
    month_this = columns(data.frame(
      Datum = sprintf("%d-%02d-%02d", recent$`År`, recent$`Mån`, recent$Dag),
      Km = recent$Km, Tempo = recent$Tempo, HR = recent$HR
    )),
    periods = lapply(periods, function(p) {
      from <- p[1]
      to <- p[2]
      shown <- which(s$sessionStart >= from & s$sessionStart < to)
      days <- as.numeric(to - from)
      bars <- if (length(shown) == 0) {
        NULL
      } else if (days >= 60 && days / 30.44 < 18) {
        sums <- tapply(km[shown], format(s$sessionStart[shown], "%G-V%V"), sum, na.rm = TRUE)
        columns(data.frame(period = names(sums), km = as.numeric(sums)))
      } else {
        plot_data(plot_datesum(td, from, to, sport = sport))
      }
      table <- suppressWarnings(report_datesum(td, from, to, sport = sport))
      list(from = format(from), to = format(to), table = frame(table), bars = bars)
    }),
    pace_year = plot_data(fetch.plot.pace_year(summaries, sport = sport)),
    milestones = plot_data(
      fetch.plot.pace_year(summaries, sport = sport), function(p) p$layers[[4]]$data
    ),
    ridges = plot_data(
      fetch.plot.pace_year_ridges(summaries, sport = sport),
      function(p) ggplot2::ggplot_build(p)$data[[1]][c("group", "x", "density")]
    ),
    tertiles = plot_data(fetch.plot.pace_tertile_share(summaries, sport = sport)),
    longest = plot_data(fetch.plot.longest_runs_year(summaries, sport = sport)),
    season = plot_data(fetch.plot.season_pace(summaries, sport = sport)),
    loess = plot_data(
      fetch.plot.season_pace(summaries, sport = sport),
      function(p) {
        layers <- ggplot2::ggplot_build(p)$data
        smooth <- Filter(function(l) "ymin" %in% names(l) && "se" %in% names(l), layers)[[1]]
        # The y axis is reversed, so the built values are negated.
        data.frame(x = smooth$x, y = -smooth$y, half = abs(smooth$ymax - smooth$ymin) / 2)
      }
    ),
    heatmap = columns(data.frame(week = as.character(names(weeks)), km = as.numeric(weeks))),
    eras = plot_data(
      fetch.plot.distance_pace_era(summaries, sport = sport),
      function(p) {
        bins <- p$layers[[1]]$data[c("era", "km_bin", "pace_bin", "count")]
        # Rounding leaves the longest session outside the last bin in Shiny.
        bins$km_bin[is.na(bins$km_bin)] <- 30L
        bins <- stats::aggregate(count ~ era + km_bin + pace_bin, bins, sum)
        bins
      }
    )
  )
})

# Hälsa: the tables of the Shiny page, but all of them follow the window, and
# loess() at the x values the page draws.
health_daily <- td@health_daily
hrv_all <- .hrv_assessment(health_daily)
metric_rows <- function(metric, w) {
  rows <- health_daily[health_daily$metric == metric, ]
  if (!is.null(w$from)) rows <- rows[rows$date >= w$from, ]
  if (!is.null(w$to)) rows <- rows[rows$date <= w$to, ]
  rows[order(rows$date, decreasing = TRUE), ]
}
curve <- function(date, value, span) {
  ok <- !is.na(value)
  x <- as.numeric(date[ok])
  y <- value[ok]
  if (length(y) < 5) {
    return(NULL)
  }
  grid <- seq(min(x), max(x), length.out = 80)
  # surface = "direct" is the fit itself. ggplot2 draws the default, which
  # interpolates between a few vertices and strays further than the tolerance.
  fit <- suppressWarnings(stats::loess(y ~ x,
    span = span,
    control = stats::loess.control(surface = "direct")
  ))
  I(as.numeric(stats::predict(fit, data.frame(x = grid))))
}
health <- lapply(cases, function(case) {
  w <- window_of(case)
  open <- is.null(w$from) && is.null(w$to)
  days <- if (is.null(w$from) || is.null(w$to)) 365 else as.numeric(w$to - w$from)
  span <- function(long) if (days <= 30) 0.75 else if (days <= 90) 0.3 else long
  readiness <- suppressMessages(report_readiness(td,
    n = if (open) 14 else Inf, from = w$from, to = w$to
  ))
  scores <- suppressMessages(report_readiness(td,
    n = Inf, from = w$from, to = w$to
  ))
  scores <- scores[!is.na(scores$Beredskap), ]
  rhr <- metric_rows("resting_heart_rate", w)
  sleep <- as.data.frame(get_readiness(health_daily, after = w$from, before = w$to))
  stages <- paste0("sleep_", c("totalSleep", "deep", "rem", "core", "awake"))
  for (stage in setdiff(stages, names(sleep))) sleep[[stage]] <- rep(NA_real_, nrow(sleep))
  sleep <- sleep[rowSums(!is.na(sleep[stages])) > 0, c("date", stages)]
  sleep <- sleep[order(sleep$date), ]
  period <- if (days >= 365) {
    lubridate::floor_date(sleep$date, "month")
  } else if (days >= 60) {
    lubridate::floor_date(sleep$date, "week")
  } else {
    sleep$date
  }
  bars <- lapply(stats::setNames(nm = stages[5:2]), function(stage) {
    v <- sleep[[stage]]
    keep <- !is.na(v) & v > 0
    means <- tapply(v[keep], format(period[keep]), mean)
    list(date = I(as.character(names(means))), value = I(as.numeric(means)))
  })
  vo2 <- metric_rows("vo2_max", w)
  garmin <- summaries
  class(garmin) <- "data.frame"
  garmin <- garmin[!is.na(garmin$garmin_vO2MaxValue) & !is.na(garmin$sessionStart), ]
  gdate <- as.Date(garmin$sessionStart)
  keep <- (is.null(w$from) | gdate >= (w$from %||% gdate)) &
    (is.null(w$to) | gdate <= (w$to %||% gdate))
  hrv <- hrv_all
  if (!is.null(w$from)) hrv <- hrv[hrv$date >= w$from, ]
  if (!is.null(w$to)) hrv <- hrv[hrv$date <= w$to, ]
  week <- function(measure) {
    rows <- hrv[hrv$hrv_measure == measure & !is.na(hrv$hrv_7d), ]
    list(date = I(format(rows$date)), value = I(rows$hrv_7d))
  }
  bounds <- .plot_date_bounds(w$from, w$to, rhr$date)
  devices <- if (nrow(rhr) == 0) {
    NULL
  } else {
    device_changes(read_device_log(),
      platform = "apple_watch", after = bounds$after, before = bounds$before
    )
  }
  list(
    devices = I(sort(as.character(devices$valid_from))),
    readiness = columns(readiness),
    scores = columns(scores[rev(seq_len(nrow(scores))), c("Datum", "Beredskap")]),
    rhr = list(
      date = I(format(rhr$date)), value = I(rhr$value), source = I(rhr$source)
    ),
    rhr_curve = curve(rev(rhr$date), rev(rhr$value), span(0.1)),
    hrv = columns(report_metric(td, "hrv", n = Inf, from = w$from, to = w$to)),
    hrv_week = list(SDNN = week("SDNN"), RMSSD = week("RMSSD")),
    sleep = columns(sleep[rev(seq_len(nrow(sleep))), ]),
    sleep_bars = bars,
    sleep_curve = curve(sleep$date, sleep$sleep_totalSleep, span(0.15)),
    vo2 = list(
      date = I(c(format(vo2$date), format(gdate[keep]))),
      value = I(c(vo2$value, garmin$garmin_vO2MaxValue[keep]))
    ),
    vo2_curve = curve(rev(vo2$date), rev(vo2$value), span(0.15))
  )
})

# Prestation: the reports of the Shiny page, with decoupling computed from the
# recordings here rather than read from the dashboard's caches.
td@myruns <- load_myruns(summaries = summaries)
performance <- lapply(stats::setNames(nm = sports), function(sport) {
  b <- td
  b@sport <- sport
  b@decoupling_data <- suppressWarnings(suppressMessages(
    compute_decoupling(summaries, td@myruns, sport = sport)
  ))
  b@zone_data <- compute_zone_distribution(summaries, sport = sport)
  activity <- b@zone_data$per_activity
  weekly <- compute_acwr(summaries, sport = sport, mode = "km")
  whole <- list(
    ef = report_ef(b, n = Inf, sport = sport),
    hre = report_hre(b, n = Inf, sport = sport),
    decoupling = report_decoupling(b, n = Inf, sport = sport),
    recovery = report_recovery_hr(b, n = Inf, sport = sport)
  )
  lapply(cases, function(case) {
    w <- window_of(case)
    open <- is.null(w$from) && is.null(w$to)
    days <- if (is.null(w$from) || is.null(w$to)) 365 else as.numeric(w$to - w$from)
    inside <- function(x) {
      (is.null(w$from) | x >= (w$from %||% x)) & (is.null(w$to) | x < (w$to %||% x))
    }
    panel <- function(name, value, rolling) {
      all <- whole[[name]]
      rows <- all[inside(all$Datum), ]
      table <- if (open) utils::head(all, 28) else rows
      capped <- if (name == "decoupling") {
        dplyr::arrange(b@decoupling_data, dplyr::desc(sessionStart))$capped[inside(all$Datum)]
      } else {
        logical(nrow(rows))
      }
      used <- rows[!capped, ]
      list(
        table = columns(table),
        points = columns(data.frame(date = format(used$Datum), value = used[[value]])),
        rolling = if (days > 35) {
          columns(data.frame(date = format(rows$Datum), value = rows[[rolling]])[rev(seq_len(nrow(rows))), ])
        },
        # loess() needs the sessions oldest first, as the page sorts them.
        curve = if (days > 60 && sum(!is.na(used[[value]])) >= 8) {
          curve(rev(used$Datum), rev(used[[value]]), 0.75)
        }
      )
    }
    volume <- function(dates) {
      if (length(dates) == 0) {
        return(list(date = I(character()), value = I(numeric())))
      }
      rows <- weekly[weekly$date >= min(dates) & weekly$date <= max(dates), ]
      list(date = I(format(rows$date)), value = I(round(rows$weekly_km, 1)))
    }
    devices <- function(dates) {
      if (length(dates) == 0) {
        return(I(character()))
      }
      bounds <- .plot_date_bounds(w$from, w$to, dates)
      changes <- device_changes(read_device_log(),
        platform = "garmin", after = bounds$after, before = bounds$before
      )
      I(sort(as.character(changes$valid_from)))
    }
    months <- report_hr_zones(b, n = Inf, sport = sport)
    months <- months[(is.null(w$from) | months$Datum >= (w$from %||% months$Datum)) &
      (is.null(w$to) | months$Datum <= (w$to %||% months$Datum)), ]
    shares <- if (days >= 365) {
      m <- months[rev(seq_len(nrow(months))), ]
      data.frame(date = format(m$Datum), z1 = m$`Z1 %`, z2 = m$`Z2 %`, z3 = m$`Z3 %`)
    } else {
      a <- activity[inside(activity$sessionStart), ]
      week <- format(lubridate::floor_date(a$sessionStart, "week"))
      total <- tapply(a$total_sec, week, sum)
      share <- function(column) as.numeric(100 * tapply(a[[column]], week, sum) / total)
      data.frame(
        date = as.character(names(total)), z1 = share("z1_sec"),
        z2 = share("z2_sec"), z3 = share("z3_sec")
      )
    }
    ef <- panel("ef", "EF", "EF 28d")
    dc <- panel("decoupling", "Dekopp %", "Dekopp 28d")
    ef_dates <- whole$ef$Datum[inside(whole$ef$Datum)]
    dc_dates <- whole$decoupling$Datum[inside(whole$decoupling$Datum)]
    list(
      ef = c(ef, list(volume = volume(ef_dates), devices = devices(ef_dates))),
      hre = panel("hre", "HRE", "HRE 28d"),
      decoupling = c(dc, list(volume = volume(dc_dates), devices = devices(dc_dates))),
      zones = list(
        table = columns(if (open) utils::head(months, 12) else months),
        shares = columns(shares)
      ),
      recovery = panel("recovery", "Recovery HR", "RHR 28d")
    )
  })
})

# Sport-mix: the data of the three Shiny plots, per bucket and window.
drawn <- function(plot, column) {
  d <- plot$data
  if (is.data.frame(d) && column %in% names(d)) d else NULL
}
mix <- lapply(stats::setNames(nm = sport_bucket_names()), function(bucket) {
  scoped <- if (bucket == "all") summaries else filter_sport(summaries, bucket)
  choices <- .sport_mix_ctl_choices(scoped, bucket)
  lapply(cases, function(case) {
    w <- window_of(case)
    bars <- list()
    for (period in c("month", "week", "year")) {
      for (metric in c("trimp", "distance", "duration")) {
        d <- drawn(suppressMessages(plot_sport_mix(scoped,
          period = period, metric = metric, from = w$from, to = w$to,
          sport = "all"
        )), "value")
        bars[[paste(period, metric)]] <- if (is.null(d)) {
          list()
        } else {
          unname(Map(list, d$period, d$sport_sv, d$value))
        }
      }
    }
    # The whole history, as Träning: "Totalt" of a bucket is the bucket's PMC.
    ctl <- drawn(suppressMessages(plot_sport_ctl_overlay(td,
      sports = replace(choices$values, choices$values == "all", bucket),
      from = w$from, to = w$to
    )), "ctl")
    if (!is.null(ctl)) ctl$sport_sv[ctl$sport == bucket] <- "Totalt"
    days <- drawn(suppressMessages(plot_sport_calendar(scoped,
      from = w$from, to = w$to, sport = "all"
    )), "wday")
    trained <- days[!is.na(days$sport_sv), ]
    list(
      bars = bars,
      ctl = if (is.null(ctl)) {
        list()
      } else {
        unname(Map(list, format(ctl$date), ctl$sport_sv, ctl$ctl))
      },
      days = if (is.null(days)) 0L else nrow(days),
      calendar = if (is.null(days)) {
        list()
      } else {
        unname(Map(list, format(trained$date), trained$sport_sv))
      }
    )
  })
})

# Tävling: the calls of page_race.R. The page must show what they give.
race <- lapply(
  list(c(42, 21.1, 2), c(0, 10, 1), c(200, 42.2, 4), c(5, 5, 3)),
  function(input) {
    date <- Sys.Date() + input[[1]]
    plan <- compute_taper_plan(td,
      race_date = date, distance_km = input[[2]], taper_weeks = input[[3]]
    )
    ready <- compute_race_readiness(td, target_date = date, taper_weeks = input[[3]])
    table <- .race_plan_table(plan)
    list(
      date = format(date), distance = input[[2]], weeks = input[[3]],
      rows = unname(Map(list, table$Vecka, table$Fas, table[[3]], table[[4]])),
      prose = render_taper_plan_prose(plan),
      title = paste0(ready$status, " · ", if (is.na(ready$score)) {
        "—"
      } else {
        sprintf("%d/100", as.integer(round(ready$score)))
      }),
      readiness = ready$prose
    )
  }
)

jsonlite::write_json(
  list(
    race = race,
    mix = mix,
    performance = performance,
    health = health,
    profile = profile,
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
  auto_unbox = TRUE, na = "null", null = "null", digits = 8
)
