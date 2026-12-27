# build_dashboard(): files, content and the KPI rules (R/dashboard.R).

dashboard_dir <- function(summaries, health_daily, env = parent.frame()) {
  root <- tempfile("dashboard-")
  dir.create(file.path(root, "cache"), recursive = TRUE)
  save(summaries, file = file.path(root, "cache", "summaries.RData"))
  save(health_daily, file = file.path(root, "cache", "health_daily.RData"))
  old <- Sys.getenv("TRANING_DATA", unset = NA)
  Sys.setenv(TRANING_DATA = root)
  withr::defer(
    {
      if (is.na(old)) {
        Sys.unsetenv("TRANING_DATA")
      } else {
        Sys.setenv(TRANING_DATA = old)
      }
      unlink(root, recursive = TRUE)
    },
    envir = env
  )
  root
}

test_that("build_dashboard writes the three files with the expected content", {
  withr::local_envvar(HR_MAX = "185")
  dates <- seq(Sys.Date() - 40, Sys.Date() - 1, by = "day")
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")),
    sport = rep(c("running", "cycling"), 20),
    distance = 10000,
    avgSpeedMoving = 3,
    avgPaceMoving = 5.5,
    avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(139.35, 40), units = "mins"),
    garmin_matched = TRUE
  )
  health_daily <- data.frame(
    date = rep(dates, 2),
    metric = rep(c("resting_heart_rate", "heart_rate_variability"), each = 40),
    value = c(rep(c(50, 52), 20), rep(c(40, 45), 20)),
    source = "test"
  )
  root <- dashboard_dir(summaries, health_daily)

  suppressMessages(out <- build_dashboard(root))

  expect_setequal(
    list.files(out), c("meta.json", "overview.json", "theme.css")
  )
  overview <- jsonlite::fromJSON(file.path(out, "overview.json"))
  expect_equal(
    overview$kpi$id, c("readiness", "weekly_km", "ctl", "tsb", "acwr")
  )
  expect_length(overview$running$date, 20)
  expect_equal(unique(overview$running$km), 10)
  expect_equal(nrow(overview$runs), 10)
  expect_equal(overview$runs$Tid[1], "139:21")
  expect_equal(overview$runs$Datum[1], format(dates[39]))

  meta <- jsonlite::fromJSON(file.path(out, "meta.json"),
    simplifyVector = FALSE
  )
  expect_equal(meta$palette$status$green, traning_palette$status[["green"]])
  expect_match(readLines(file.path(out, "theme.css"))[1], ":root")
})

test_that("the KPI cards show a placeholder when there is no value", {
  kpi <- .dashboard_kpis(list(
    pmc = NULL, acwr_all = NULL, volume_running = NULL, readiness = NULL
  ))
  expect_equal(
    vapply(kpi, `[[`, character(1), "value"), rep("—", 5)
  )
  expect_equal(kpi[[3]]$title, "Fitness")
})
