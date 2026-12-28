# Sport-mix for the dashboard, one file per sport bucket: daily values from
# .sport_mix_data() and the CTL of compute_pmc(), the functions behind the
# Shiny cards. The browser applies the date range and sums the periods.

# The sports the CTL card offers for a bucket, and the ones ticked at first.
# Shared with app/tRanat/pages/page_sport_mix.R.
.sport_mix_ctl_choices <- function(scoped, population) {
  members <- if (identical(population, "all")) {
    counts <- sort(table(scoped$sport[!is.na(scoped$sport) & nzchar(scoped$sport)]),
      decreasing = TRUE
    )
    # The 12 most common sports, to keep the panel readable.
    sort(utils::head(names(counts), 12))
  } else {
    sport_bucket_members(population)
  }
  if (length(members) == 0) {
    members <- c("running", "cycling", "walking", "swimming")
  }
  preferred <- c("cycling", "walking", "running", "paddelsporter", "strength")
  selected <- intersect(preferred, members)
  if (length(selected) == 0) selected <- utils::head(members, 4)
  list(
    values = c(members, "all"),
    labels = c(unname(vapply(members, sport_label, character(1))), "Totalt"),
    selected = c(selected, "all")
  )
}

# CTL comes from the PMC of Träning, everyday walking included; `pmc_cache` is
# shared with it.
.dashboard_mix <- function(bucket, summaries, health_daily = NULL,
                           pmc_cache = new.env()) {
  scoped <- if (identical(bucket, "all")) {
    summaries
  } else {
    filter_sport(summaries, bucket)
  }

  daily <- lapply(
    stats::setNames(nm = c("trimp", "distance", "duration")),
    function(metric) {
      .sport_mix_data(scoped,
        period_fmt = "%Y-%m-%d",
        metric = metric, min_value = 0, health_daily = health_daily
      )
    }
  )
  sports <- sort(unique(unlist(lapply(daily, `[[`, "sport"))), method = "radix")

  choices <- .sport_mix_ctl_choices(scoped, bucket)
  ctl <- lapply(seq_along(choices$values), function(i) {
    sport <- choices$values[[i]]
    # "Totalt" is the bucket itself, as Träning shows it.
    pmc <- .dashboard_pmc(
      if (sport == "all") bucket else sport, summaries, health_daily, pmc_cache
    )
    c(
      list(
        value = sport, label = choices$labels[[i]],
        selected = sport %in% choices$selected
      ),
      list(
        start = if (nrow(pmc)) format(pmc$date[[1]]),
        ctl = I(round(as.numeric(pmc$ctl), 1))
      )
    )
  })

  first <- suppressWarnings(min(scoped$sessionStart, na.rm = TRUE))
  list(
    # Sports are sorted by their raw name, which breaks ties in the calendar.
    sports = I(unname(vapply(sports, .sport_label_sv, character(1)))),
    first = if (is.finite(first)) format(first, "%Y-%m-%d"),
    daily = lapply(daily, function(d) {
      list(
        date = I(d$period),
        sport = I(match(d$sport, sports) - 1L),
        value = I(round(d$value, 6))
      )
    }),
    ctl = ctl
  )
}
