# Precomputed JSON for the dashboard in app/dashboard/.
# Design: docs/dev/dashboard-rebuild-design.md.

#' Build the data files of the dashboard
#'
#' Writes \code{overview.json}, \code{theme.css} and, last, \code{meta.json}
#' to \code{out_dir}. Each file is replaced atomically. If the source caches
#' change while the build runs, it starts over, at most \code{attempts} times.
#'
#' @param data_dir Data directory (default \code{TRANING_DATA}).
#' @param out_dir Output directory.
#' @param attempts Maximum number of builds.
#' @return \code{out_dir}, invisibly.
#' @export
build_dashboard <- function(data_dir = Sys.getenv("TRANING_DATA"),
                            out_dir = file.path(data_dir, "cache", "dashboard"),
                            attempts = 3L) {
  sources <- file.path(
    data_dir, "cache",
    c("summaries.RData", "health_daily.RData")
  )
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  for (i in seq_len(attempts)) {
    before <- file.mtime(sources)
    td <- load_session_data(data_dir)
    overview <- .dashboard_overview(
      td@summaries,
      load_overview_metrics(td@summaries, td@health_daily,
        cache_path = file.path(data_dir, "cache", "overview.RData"),
        # A retry must not trust metrics the unstable attempt just cached.
        force = i > 1L
      )
    )
    if (identical(before, file.mtime(sources))) break
    message("Datakällorna ändrades under bygget, börjar om.")
  }

  choices <- .sport_choices()
  meta <- list(
    built_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3%z"),
    sources = as.list(stats::setNames(
      format(before, "%Y-%m-%dT%H:%M:%S%z"), basename(sources)
    )),
    palette = .named_to_list(traning_palette),
    sports = lapply(names(choices), function(group) {
      list(group = group, choices = data.frame(
        value = unname(choices[[group]]), label = names(choices[[group]])
      ))
    })
  )

  .write_text(traning_css_root(), file.path(out_dir, "theme.css"))
  .write_json(overview, file.path(out_dir, "overview.json"))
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
      Tempo = mmss(latest$avgPaceMoving),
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

  readiness <- latest(metrics$readiness, "readiness_score")
  volume <- latest(metrics$volume_running, "date")
  pmc_ctl <- latest(metrics$pmc, "ctl")
  pmc_tsb <- latest(metrics$pmc, "tsb")
  acwr <- latest(metrics$acwr_all, "acwr")

  list(
    card("readiness", "Beredskap", readiness, function(r) {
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
