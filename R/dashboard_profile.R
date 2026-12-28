# Utveckling and Löpprofil: one profile/<sport>.json per sport. The panels
# ignore the global date range, so everything except "Datumperiod" is finished
# here. Same selections and statistics as fetch.plot.*(), without ggplot.

# Rows of a report as arrays, with their column names.
.table_json <- function(df) {
  df <- as.data.frame(df)
  list(
    head = I(names(df)),
    rows = lapply(seq_len(nrow(df)), function(i) unname(as.list(df[i, , drop = FALSE])))
  )
}

.dashboard_profile <- function(sport, summaries) {
  class(summaries) <- setdiff(class(summaries), "trackeRdataSummary")
  today <- Sys.Date()
  of_sport <- .filter_sport(summaries, sport)
  of_sport <- of_sport[!is.na(of_sport$sessionStart), ]
  of_sport <- of_sport[order(of_sport$sessionStart), ]

  month_start <- as.Date(format(today, "%Y-%m-01"))
  month <- report_runs_year_month(summaries,
    from = month_start, to = seq(month_start, by = "month", length.out = 2)[2] - 1,
    sport = sport, recent = TRUE
  )
  yearstop <- as.data.frame(report_yearstop(summaries, sport = sport))

  # .run_profile_runs() as the pace panels use it, and without the pace band.
  paced <- .run_profile_runs(summaries, sport = sport)
  volume <- .run_profile_runs(summaries, sport = sport, pace_filter = FALSE)

  list(
    tables = list(
      monthstatus = .table_json(report_monthstatus(summaries, sport = sport)),
      monthlast = .table_json(report_monthlast(summaries, sport = sport)),
      yearstatus = .table_json(report_yearstatus(summaries, sport = sport)),
      yearstop = .table_json(yearstop),
      # Date, pace and order as in the run list of Översikt.
      month_this = .table_json(data.frame(
        Datum = sprintf("%d-%02d-%02d", month$`År`, month$`Mån`, month$Dag),
        Km = month$Km, Tempo = month$Tempo, HR = month$HR
      ))
    ),
    cumulative = .dashboard_cumulative(of_sport, today),
    sessions = list(
      date = I(format(of_sport$sessionStart, "%Y-%m-%d")),
      km = I(as.numeric(of_sport$distance) / 1000),
      pace = I(as.numeric(of_sport$avgPaceMoving)),
      hr = I(as.numeric(of_sport$avgHeartRateMoving))
    ),
    pace_year = .dashboard_pace_year(paced, volume, yearstop),
    ridges = .dashboard_ridges(paced, yearstop),
    tertiles = .dashboard_tertiles(paced),
    longest = .dashboard_longest(volume),
    season = .dashboard_season(paced),
    heatmap = .dashboard_heatmap(of_sport),
    eras = .dashboard_eras(paced)
  )
}

# Cumulative km per calendar year, in seven-day steps from 1 January. Every
# session counts, so the current year ends at "Km, tot" of report_yearstatus().
.dashboard_cumulative <- function(sessions, today) {
  year <- as.integer(format(sessions$sessionStart, "%Y"))
  week_of <- function(x) pmin((as.integer(format(x, "%j")) - 1L) %/% 7L + 1L, 52L)
  week <- week_of(sessions$sessionStart)
  km <- as.numeric(sessions$distance) / 1000
  current <- as.integer(format(today, "%Y"))
  lapply(sort(unique(year)), function(y) {
    weekly <- vapply(
      seq_len(if (y == current) week_of(today) else 52L),
      function(w) sum(km[year == y & week == w], na.rm = TRUE), numeric(1)
    )
    list(year = y, current = y == current, km = I(cumsum(weekly)))
  })
}

.dashboard_pace_year <- function(runs, volume_runs, yearstop) {
  if (nrow(runs) == 0L) {
    return(NULL)
  }
  years <- sort(unique(runs$year))
  by_year <- split(runs$pace, factor(runs$year, levels = years))
  stat <- function(f) unname(vapply(by_year, f, numeric(1)))
  median <- stat(stats::median)
  p25 <- stat(function(x) stats::quantile(x, .25, names = FALSE))
  p75 <- stat(function(x) stats::quantile(x, .75, names = FALSE))
  low <- min(p25) - 0.2
  high <- max(p75) + 0.2

  mark <- function(title, year, pace, text) {
    list(
      year = year, y = min(max(pace, low), high),
      label = sprintf("%s\n%s (%d)", title, text, as.integer(year))
    )
  }
  pace_text <- function(pace) paste(dec_to_mmss(pace), "min/km")
  at <- function(year) median[match(year, years)]
  fastest <- runs[which.min(runs$pace), ]
  slowest <- runs[which.max(runs$pace), ]
  # Of all sessions, as "Längsta pass per år" counts them.
  longest <- volume_runs[which.max(volume_runs$km), ]
  # Year volume as in the table below the chart.
  volume <- yearstop[yearstop$`År` %in% years, ]
  top <- volume[which.max(volume$`Km, tot`), ]

  list(
    year = I(years), median = I(median), p25 = I(p25), p75 = I(p75),
    range = I(c(low, high)),
    milestones = list(
      mark("Snabbaste pass", fastest$year, fastest$pace, pace_text(fastest$pace)),
      mark("Långsammaste pass", slowest$year, slowest$pace, pace_text(slowest$pace)),
      mark(
        "Längsta pass", longest$year,
        if (longest$year %in% years) at(longest$year) else high,
        paste(fmt_dec_sv(longest$km), "km")
      ),
      mark(
        "Snabbast medianår", years[which.min(median)], min(median),
        pace_text(min(median))
      ),
      mark(
        "Långsammast medianår", years[which.max(median)], max(median),
        pace_text(max(median))
      ),
      mark(
        "Mest km-år", top$`År`, at(top$`År`),
        # Thousands grouped as the page does it.
        paste(sub("([0-9])([0-9]{3},)", "\\1\u00a0\\2", fmt_dec_sv(top$`Km, tot`)), "km")
      )
    )
  )
}

# Kernel densities per year as ggridges draws them: a joint bandwidth, three
# bandwidths beyond the data, and no curve for fewer than three sessions.
.dashboard_ridges <- function(runs, yearstop) {
  by_year <- split(runs$pace, runs$year)
  drawn <- by_year[lengths(by_year) > 2L]
  if (length(drawn) == 0L) {
    return(NULL)
  }
  bw <- mean(vapply(by_year[lengths(by_year) > 1L], stats::bw.nrd0, numeric(1)))
  range <- range(runs$pace) + c(-3, 3) * bw
  by_year <- drawn
  densities <- lapply(by_year, function(x) {
    stats::density(x, bw = bw, from = range[1], to = range[2], n = 128)
  })
  years <- as.integer(names(by_year))
  total <- yearstop$`Km, tot`[match(years, yearstop$`År`)]
  scaled <- sqrt(total)
  scaled <- (scaled - min(scaled)) / max(diff(range(scaled)), 1e-9)
  colours <- viridisLite::viridis(101, direction = -1)
  list(
    pace = I(densities[[1]]$x),
    max = max(vapply(densities, function(d) max(d$y), numeric(1))),
    years = lapply(seq_along(years), function(i) {
      list(
        year = years[i], km = total[i], colour = colours[1 + round(100 * scaled[i])],
        density = I(densities[[i]]$y)
      )
    })
  )
}

.dashboard_tertiles <- function(runs) {
  if (nrow(runs) == 0L) {
    return(NULL)
  }
  limits <- stats::quantile(runs$pace, c(1 / 3, 2 / 3), names = FALSE)
  level <- ifelse(runs$pace <= limits[1], "Snabb",
    ifelse(runs$pace <= limits[2], "Medel", "Lugn")
  )
  km <- tapply(runs$km, list(runs$year, factor(level, c("Snabb", "Medel", "Lugn"))), sum)
  km[is.na(km)] <- 0
  list(
    year = I(as.integer(rownames(km))),
    Snabb = I(unname(km[, "Snabb"])), Medel = I(unname(km[, "Medel"])),
    Lugn = I(unname(km[, "Lugn"])), limits = I(limits)
  )
}

# The five longest sessions of each year, longest first.
.dashboard_longest <- function(runs) {
  lapply(sort(unique(runs$year)), function(y) {
    km <- sort(runs$km[runs$year == y], decreasing = TRUE)
    list(year = y, km = I(utils::head(km, 5)))
  })
}

.dashboard_season <- function(runs) {
  runs <- runs[runs$woy <= 52, ]
  if (nrow(runs) == 0L) {
    return(NULL)
  }
  weeks <- sort(unique(runs$woy))
  pace <- unname(vapply(split(runs$pace, runs$woy), mean, numeric(1)))
  # loess() as geom_smooth() calls it; too few weeks give points only.
  curve <- tryCatch(
    suppressWarnings({
      fit <- stats::loess(pace ~ weeks)
      x <- seq(min(weeks), max(weeks), length.out = 80)
      p <- stats::predict(fit, data.frame(weeks = x), se = TRUE)
      half <- stats::qt(0.975, p$df) * p$se.fit
      if (any(!is.finite(half))) {
        NULL
      } else {
        list(x = I(x), y = I(unname(p$fit)), half = I(unname(half)))
      }
    }),
    error = function(e) NULL
  )
  pad <- max(diff(range(pace)) * 0.08, 0.25)
  bands <- function(name, from, to, season) {
    list(name = name, from = from, to = to, colour = traning_palette$seasons[[season]])
  }
  list(
    week = I(weeks), pace = I(pace), curve = curve,
    range = I(c(min(pace) - pad, max(pace) + pad)),
    seasons = list(
      bands("Vinter", 1, 12, "winter"), bands("Vår", 13, 21, "spring"),
      bands("Sommar", 22, 35, "summer"), bands("Höst", 36, 47, "autumn"),
      bands("Vinter", 48, 52, "winter")
    )
  )
}

# Km per ISO week and ISO year, all sessions, so that a cell is the same
# number as the week's bar on Översikt.
.dashboard_heatmap <- function(sessions) {
  iso <- format(sessions$sessionStart, "%G-%V")
  keep <- as.integer(substr(iso, 1, 4)) >= 2005L
  if (!any(keep)) {
    return(NULL)
  }
  km <- tapply(as.numeric(sessions$distance[keep]) / 1000, iso[keep], sum, na.rm = TRUE)
  colours <- viridisLite::viridis(101)
  scaled <- sqrt(as.numeric(km))
  scaled <- (scaled - min(scaled)) / max(diff(range(scaled)), 1e-9)
  list(
    years = I(sort(unique(as.integer(substr(names(km), 1, 4))))),
    year = I(as.integer(substr(names(km), 1, 4))),
    week = I(as.integer(substr(names(km), 6, 7))),
    km = I(as.numeric(km)),
    colour = I(colours[1 + round(100 * scaled)])
  )
}

# The 30 x 30 bins of fetch.plot.distance_pace_era(): log km, linear pace.
.dashboard_eras <- function(runs) {
  if (nrow(runs) == 0L) {
    return(NULL)
  }
  km_range <- range(runs$km)
  pace_range <- range(runs$pace)
  if (diff(km_range) == 0 || diff(pace_range) == 0) {
    return(NULL)
  }
  km_breaks <- 10^seq(log10(km_range[1]), log10(km_range[2]), length.out = 31)
  pace_breaks <- seq(pace_range[1], pace_range[2], length.out = 31)
  # 10^log10(x) can fall short of x and leave the longest session out.
  km_breaks[c(1, 31)] <- km_range
  names <- c("2022–2026", "2017–2021", "2011–2016", "2005–2010")
  era <- names[4L - findInterval(runs$year, c(2011, 2017, 2022))]
  bins <- data.frame(
    era = era,
    km = cut(runs$km, km_breaks, include.lowest = TRUE, labels = FALSE),
    pace = cut(runs$pace, pace_breaks, include.lowest = TRUE, labels = FALSE)
  )
  bins <- stats::aggregate(list(n = rep(1L, nrow(bins))), bins, sum)
  colours <- viridisLite::plasma(101)
  scaled <- log(bins$n) / max(log(max(bins$n)), 1e-9)
  list(
    km = I(km_breaks), pace = I(pace_breaks),
    median = list(km = stats::median(runs$km), pace = stats::median(runs$pace)),
    eras = lapply(intersect(names, bins$era), function(name) {
      i <- bins$era == name
      list(
        name = name, km = I(bins$km[i]), pace = I(bins$pace[i]), n = I(bins$n[i]),
        colour = I(colours[1 + round(100 * scaled[i])])
      )
    })
  )
}
