# Precomputed JSON for the dashboard in app/dashboard/.
# Design: docs/dev/dashboard-rebuild-design.md.

#' Build the data files of the dashboard
#'
#' Writes \code{overview.json}, \code{health.json}, one
#' \code{sport/<sport>.json}, \code{profile/<sport>.json} and
#' \code{perf/<sport>.json} per sport choice, \code{mix/<bucket>.json} per
#' sport bucket,
#' \code{theme.css} and, last, \code{meta.json} to \code{out_dir}. Each file is
#' replaced atomically. If the source caches
#' change while the build runs, it starts over, at most \code{attempts} times.
#'
#' @param data_dir Data directory (default \code{TRANING_DATA}). Everything
#'   is read from it.
#' @param out_dir Output directory.
#' @param attempts Maximum number of builds.
#' @return \code{out_dir}, invisibly.
#' @export
build_dashboard <- function(data_dir = Sys.getenv("TRANING_DATA"),
                            out_dir = file.path(data_dir, "cache", "dashboard"),
                            attempts = 3L) {
  # Many readers below find their files through TRANING_DATA, so point it at
  # data_dir while building. out_dir is resolved first.
  force(out_dir)
  old <- Sys.getenv("TRANING_DATA", unset = NA)
  Sys.setenv(TRANING_DATA = data_dir)
  on.exit(if (is.na(old)) {
    Sys.unsetenv("TRANING_DATA")
  } else {
    Sys.setenv(TRANING_DATA = old)
  })
  sources <- file.path(
    data_dir, "cache",
    c("summaries.RData", "health_daily.RData")
  )
  for (dir in c("sport", "profile", "perf", "mix")) {
    dir.create(file.path(out_dir, dir), recursive = TRUE, showWarnings = FALSE)
  }
  choices <- .sport_choices()
  for (i in seq_len(attempts)) {
    before <- file.mtime(sources)
    td <- load_session_data(data_dir)
    metrics <- load_overview_metrics(td@summaries, td@health_daily,
      cache_path = file.path(data_dir, "cache", "overview.RData"),
      # A retry must not trust metrics the unstable attempt just cached.
      force = i > 1L
    )
    overview <- .dashboard_overview(td@summaries, metrics)
    health <- .dashboard_health(td, metrics$readiness)
    sport_values <- unlist(lapply(choices, unname), use.names = FALSE)
    # Träning and Sport-mix show the same CTL, so each is computed once.
    pmc_cache <- new.env()
    sports <- lapply(
      stats::setNames(nm = sport_values), .dashboard_sport,
      summaries = td@summaries, health_daily = td@health_daily,
      pmc_cache = pmc_cache
    )
    profiles <- lapply(
      stats::setNames(nm = sport_values), .dashboard_profile,
      summaries = td@summaries
    )
    # Read at most once, and only if some cache lacks a session.
    delayedAssign("myruns", load_myruns(data_dir, summaries = td@summaries))
    performance <- lapply(stats::setNames(nm = sport_values), function(sport) {
      .dashboard_performance(
        sport, td, .dashboard_decoupling(td@summaries, myruns, sport, data_dir)
      )
    })
    mix <- lapply(
      stats::setNames(nm = sport_bucket_names()), .dashboard_mix,
      summaries = td@summaries, health_daily = td@health_daily,
      pmc_cache = pmc_cache
    )
    if (identical(before, file.mtime(sources))) break
    message("Datakällorna ändrades under bygget, börjar om.")
  }

  meta <- list(
    built_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3%z"),
    sources = as.list(stats::setNames(
      format(before, "%Y-%m-%dT%H:%M:%S%z"), basename(sources)
    )),
    palette = .named_to_list(traning_palette),
    buckets = I(sport_bucket_names()),
    sports = lapply(names(choices), function(group) {
      list(group = group, choices = data.frame(
        value = unname(choices[[group]]), label = names(choices[[group]])
      ))
    })
  )

  .write_text(traning_css_root(), file.path(out_dir, "theme.css"))
  .write_json(overview, file.path(out_dir, "overview.json"))
  .write_json(health, file.path(out_dir, "health.json"))
  for (sport in names(sports)) {
    .write_json(sports[[sport]], file.path(out_dir, "sport", paste0(sport, ".json")))
  }
  for (sport in names(profiles)) {
    .write_json(profiles[[sport]], file.path(out_dir, "profile", paste0(sport, ".json")))
  }
  for (sport in names(performance)) {
    .write_json(performance[[sport]], file.path(out_dir, "perf", paste0(sport, ".json")))
  }
  for (bucket in names(mix)) {
    .write_json(mix[[bucket]], file.path(out_dir, "mix", paste0(bucket, ".json")))
  }
  .write_json(meta, file.path(out_dir, "meta.json"))
  invisible(out_dir)
}

.write_text <- function(text, file) {
  .write_atomic(file, function(tmp) {
    writeLines(enc2utf8(text), tmp, useBytes = TRUE)
  })
}

.write_json <- function(x, file) {
  .write_text(jsonlite::toJSON(x,
    auto_unbox = TRUE, na = "null", null = "null", digits = 6
  ), file)
}

# jsonlite drops the names of named vectors, so turn them into lists.
.named_to_list <- function(x) {
  if (is.list(x)) {
    lapply(x, .named_to_list)
  } else if (!is.null(names(x))) {
    as.list(x)
  } else {
    x
  }
}

# Översikt. Same values and rules as app/tRanat/modules/mod_overview.R; the
# browser applies the date range to `readiness` and `running`.
.dashboard_overview <- function(summaries, metrics) {
  facts <- compute_fun_facts(summaries)
  class(summaries) <- setdiff(class(summaries), "trackeRdataSummary")
  runs <- summaries[which(stringr::str_detect(summaries$sport, "running")), ]

  rd <- metrics$readiness
  rd <- rd[!is.na(rd$date) & !is.na(rd$readiness_score), ]
  rd <- rd[order(rd$date), ]

  dated <- runs[!is.na(runs$sessionStart), ]
  dated <- dated[order(dated$sessionStart), ]

  latest <- utils::head(dplyr::arrange(runs, dplyr::desc(sessionStart)), 10)
  mmss <- function(x) {
    vapply(x, function(v) as.character(dec_to_mmss(v)), character(1))
  }

  list(
    kpi = .dashboard_kpis(metrics),
    readiness = list(
      date = I(format(rd$date)),
      score = I(as.numeric(rd$readiness_score))
    ),
    running = list(
      date = I(format(as.Date(dated$sessionStart))),
      km = I(as.numeric(dated$distance) / 1000)
    ),
    runs = data.frame(
      Datum = format(latest$sessionStart, "%Y-%m-%d"),
      Km = fmt_dec_sv(as.numeric(latest$distance) / 1000),
      # Rounded first, as report_runs_year_month() does, so both show one pace.
      Tempo = mmss(round(latest$avgPaceMoving, 2)),
      HR = round(as.numeric(latest$avgHeartRateMoving)),
      Tid = vapply(
        as.numeric(latest$durationMoving, units = "mins"), .fmt_duration,
        character(1)
      )
    ),
    facts = I(unname(vapply(facts, function(f) {
      as.character(f$string)
    }, character(1))))
  )
}

# The five value boxes. They show the latest value, whatever the date range.
.dashboard_kpis <- function(metrics) {
  latest <- function(data, column) {
    if (is.null(data)) {
      return(NULL)
    }
    data <- data[!is.na(data[[column]]), ]
    if (nrow(data) == 0L) {
      return(NULL)
    }
    data[which.max(data$date), ]
  }
  card <- function(id, title, row, format_row) {
    shown <- if (is.null(row)) {
      list(value = "—", status = "neutral")
    } else {
      format_row(row)
    }
    c(list(id = id, title = title), shown)
  }

  # The latest day even when it cannot be judged: the day before's score
  # would contradict the form card on Hälsa.
  readiness <- latest(metrics$readiness, "date")
  volume <- latest(metrics$volume_running, "date")
  pmc_ctl <- latest(metrics$pmc, "ctl")
  pmc_tsb <- latest(metrics$pmc, "tsb")
  acwr <- latest(metrics$acwr_all, "acwr")

  list(
    card("readiness", "Beredskap", readiness, function(r) {
      if (is.na(r$readiness_score)) {
        return(list(value = "—", status = "neutral"))
      }
      colours <- c("Grön" = "green", "Gul" = "yellow", "Röd" = "red")
      colour <- unname(colours[r$readiness_status])
      list(
        value = as.character(round(r$readiness_score)),
        status = if (is.na(colour)) "neutral" else colour
      )
    }),
    card("weekly_km", "Vecka km", volume, function(r) {
      list(
        value = paste0(fmt_dec_sv(r$weekly_km, trim_zero = TRUE), " km"),
        status = "neutral"
      )
    }),
    card(
      "ctl", if (is.null(pmc_ctl)) "Fitness" else "Fitness (CTL)", pmc_ctl,
      function(r) list(value = as.character(round(r$ctl)), status = "neutral")
    ),
    card(
      "tsb", if (is.null(pmc_tsb)) "Form" else "Form (TSB)", pmc_tsb,
      function(r) {
        band <- .tsb_band(r$tsb)
        list(
          value = paste0(round(r$tsb), " — ", band$short),
          status = band$status
        )
      }
    ),
    card("acwr", "ACWR", acwr, function(r) {
      ratio <- round(r$acwr, 2)
      list(
        value = fmt_dec_sv(ratio, digits = 2),
        status = if (ratio >= 0.8 && ratio <= 1.3) {
          "green"
        } else if (ratio < 0.8) {
          "yellow"
        } else {
          "red"
        }
      )
    })
  )
}

# The limits and words of ACWR, for the chart and the line in the
# notifications (.insight_acwr_line).
.ACWR_BANDS <- list(
  list(low = 0, high = 0.8, label = "mindre än vanligt"),
  list(low = 0.8, high = 1.3, label = "som vanligt"),
  list(low = 1.3, high = 1.5, label = "mer än vanligt"),
  list(low = 1.5, high = 10, label = "klart mer än vanligt")
)

# Träning, one file per sport: the whole history, rounded like report_pmc(),
# report_acwr() and report_monotony(). The browser applies the date range.
.dashboard_pmc <- function(sport, summaries, health_daily, cache,
                           daily_trimp = NULL) {
  if (is.null(cache[[sport]])) {
    cache[[sport]] <- compute_pmc(summaries,
      sport = sport, health_daily = health_daily, daily_trimp = daily_trimp
    )
  }
  cache[[sport]]
}

.dashboard_sport <- function(sport, summaries, health_daily,
                             pmc_cache = new.env()) {
  # One TRIMP scan for both PMC and ACWR.
  trimp <- compute_trimp(summaries, sport = sport, health_daily = health_daily)
  pmc <- .dashboard_pmc(sport, summaries, health_daily, pmc_cache, trimp)
  acwr <- compute_acwr(summaries,
    sport = sport, health_daily = health_daily, daily_trimp = trimp
  )
  mono <- compute_monotony_strain(summaries, sport = sport)

  # The sessions and filters of fetch.plot.pace_week_delta().
  plain <- summaries
  class(plain) <- setdiff(class(plain), "trackeRdataSummary")
  runs <- .run_profile_runs(plain, sport = sport, pace_filter = FALSE)
  runs <- runs[order(runs$date), ]

  dates <- function(x) I(format(x))
  num <- function(x, digits = 6) I(round(as.numeric(x), digits))

  list(
    pmc = list(
      scope = .pmc_scope_subtitle(sport, health_daily),
      date = dates(pmc$date),
      trimp = num(pmc$daily_trimp, 1),
      ctl = num(pmc$ctl, 1),
      atl = num(pmc$atl, 1),
      tsb = num(pmc$tsb, 1),
      # Band of the unrounded value, as in the KPI card and the notices.
      band = I(vapply(pmc$tsb, function(v) .tsb_band(v)$id, character(1))),
      bands = lapply(c(20, 0, -10, -30), .tsb_band)
    ),
    acwr = list(
      mode = attr(acwr, "mode"),
      bands = .ACWR_BANDS,
      date = dates(acwr$date),
      day = num(acwr$daily_load, 1),
      week = num(acwr$weekly_load, 1),
      acwr = num(acwr$acwr, 2),
      uncoupled = num(acwr$acwr_uncoupled, 3)
    ),
    monotony = list(
      date = dates(mono$date),
      km_day = num(mono$daily_km, 1),
      km_week = num(mono$weekly_km, 1),
      monotony = num(mono$monotony, 2),
      strain = num(mono$strain, 1)
    ),
    runs = list(date = dates(runs$date), pace = num(runs$pace))
  )
}
