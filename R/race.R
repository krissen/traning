# The two cards of the Tävling tab, shared by tRanat and the dashboard.

# The weekly plan as the table shows it.
.race_plan_table <- function(plan) {
  # ISO weekday by number, so that the labels do not follow LC_TIME.
  weekdays <- c("mån", "tis", "ons", "tor", "fre", "lör", "sön")
  data.frame(
    Vecka = sprintf(
      "%s %s", weekdays[as.integer(format(plan$week_start, "%u"))],
      format(plan$week_start)
    ),
    Fas = unname(c(build = "Bygg", taper = "Taper", race = "Tävling")[plan$phase]),
    `Mål (km)` = plan$target_km,
    `% av baseline` = round(plan$relative_to_baseline * 100),
    check.names = FALSE
  )
}

#' Taper plan and race readiness in one answer, for the dashboard
#'
#' @inheritParams compute_taper_plan
#' @return A list with \code{plan} (the weekly table), \code{prose} (the plan as
#'   text) and \code{readiness} (\code{status}, \code{score} unless unknown, and
#'   \code{prose}).
#' @export
report_race <- function(data, race_date, distance_km = NA_real_,
                        taper_weeks = 2L) {
  td <- .as_traning_data(data)
  plan <- compute_taper_plan(td,
    race_date = race_date, distance_km = distance_km, taper_weeks = taper_weeks
  )
  readiness <- compute_race_readiness(td,
    target_date = race_date, taper_weeks = taper_weeks
  )
  list(
    plan = .race_plan_table(plan),
    prose = render_taper_plan_prose(plan),
    readiness = c(
      list(status = readiness$status, prose = readiness$prose),
      if (!is.na(readiness$score)) list(score = round(readiness$score))
    )
  )
}
