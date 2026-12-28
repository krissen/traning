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

test_that("build_dashboard writes the data files with the expected content", {
  withr::local_envvar(HR_MAX = "185")
  dates <- seq(Sys.Date() - 40, Sys.Date() - 1, by = "day")
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")),
    sport = rep(c("running", "cycling"), 20),
    distance = 10000,
    avgSpeedMoving = 3,
    # 5:23.7 unrounded, 5:24 as the report rounds it.
    avgPaceMoving = 5.3958,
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

  # Without recordings, decoupling warns that it skipped every session.
  suppressWarnings(suppressMessages(out <- build_dashboard(root)))

  expect_setequal(
    list.files(out), c(
      "health.json", "meta.json", "mix", "overview.json", "perf", "profile",
      "sport", "theme.css"
    )
  )
  choices <- unlist(lapply(.sport_choices(), unname), use.names = FALSE)
  expect_setequal(
    list.files(file.path(out, "sport")), paste0(choices, ".json")
  )
  read_sport <- function(sport) {
    jsonlite::fromJSON(file.path(out, "sport", paste0(sport, ".json")),
      simplifyVector = FALSE
    )
  }
  running <- read_sport("running")
  report <- report_pmc(
    traning_data(summaries = summaries, health_daily = health_daily),
    from = dates[1], sport = "running"
  )
  # The report runs to today, which may be a day past the build.
  last_built <- max(unlist(running$pmc$date))
  expect_equal(
    rev(unlist(running$pmc$tsb)),
    report$TSB[as.character(report$Datum) <= last_built]
  )
  expect_length(running$pmc$band, length(running$pmc$date))
  expect_equal(running$acwr$mode, "km")
  expect_equal(read_sport("endurance")$acwr$mode, "trimp")
  expect_length(running$runs$date, 20)
  profile <- function(sport) {
    jsonlite::fromJSON(file.path(out, "profile", paste0(sport, ".json")),
      simplifyVector = FALSE
    )
  }
  expect_setequal(
    list.files(file.path(out, "profile")), paste0(choices, ".json")
  )
  run <- profile("running")
  total <- function(table, column) table$rows[[1]][[match(column, table$head)]]
  # The current year of the cumulative chart ends at the table's total.
  cumulative <- run$cumulative[[length(run$cumulative)]]$km
  expect_equal(
    round(cumulative[[length(cumulative)]], 1),
    total(run$tables$yearstatus, "Km, tot")
  )
  expect_setequal(
    list.files(file.path(out, "perf")), paste0(choices, ".json")
  )
  perf <- jsonlite::fromJSON(file.path(out, "perf", "running.json"),
    simplifyVector = FALSE
  )
  expect_equal(
    unlist(perf$ef$ef),
    report_ef(traning_data(summaries = summaries), n = Inf)$EF
  )
  # No recordings, no Garmin zones: the panels are empty, not an error.
  expect_length(perf$decoupling$date, 0)
  expect_null(perf$zones)
  expect_null(perf$recovery)
  # Every run of the fixture is 10 km, so there is no spread to bin.
  expect_null(run$eras)
  expect_equal(sum(unlist(run$heatmap$km)), 200)
  expect_length(profile("swimming")$sessions$date, 0)
  expect_null(profile("swimming")$pace_year)
  # A sport without sessions keeps empty arrays, so the page can say so.
  swim <- read_sport("swimming")
  expect_identical(swim$pmc$date, list())
  expect_identical(swim$monotony$strain, list())
  expect_identical(swim$runs$pace, list())
  # The three training cards show the latest day of the all-sports series.
  all <- read_sport("all")
  kpi <- jsonlite::fromJSON(file.path(out, "overview.json"))$kpi
  today <- function(x) x[[length(x)]]
  expect_equal(
    kpi$value[kpi$id == "acwr"],
    fmt_dec_sv(today(all$acwr$acwr), digits = 2)
  )
  expect_equal(
    kpi$value[kpi$id == "ctl"],
    as.character(round(today(all$pmc$ctl)))
  )
  overview <- jsonlite::fromJSON(file.path(out, "overview.json"))
  expect_equal(
    overview$kpi$id, c("readiness", "weekly_km", "ctl", "tsb", "acwr")
  )
  expect_length(overview$running$date, 20)
  expect_equal(unique(overview$running$km), 10)
  expect_equal(nrow(overview$runs), 10)
  expect_equal(overview$runs$Tid[1], "2:19:21")
  expect_equal(overview$runs$Km[1], "10,0")
  expect_equal(overview$runs$Datum[1], format(dates[39]))
  recent <- report_runs_year_month(
    traning_data(summaries = summaries),
    n = 10, recent = TRUE
  )
  expect_equal(overview$runs$Tempo, recent$Tempo)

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

test_that("the form card names the band the notification describes", {
  form <- function(tsb) {
    metrics <- list(pmc = data.frame(date = Sys.Date(), ctl = 50, tsb = tsb))
    .dashboard_kpis(metrics)[[4]]
  }
  tsb <- c(10.1, 10, -5, -5.1, -20, -20.1)
  expect_equal(
    vapply(tsb, function(x) form(x)$status, character(1)),
    c("neutral", "green", "green", "yellow", "yellow", "red")
  )
  expect_match(form(6)$value, "I balans")
  expect_match(.line_tsb_context("håll", 6), "I balans")
})

test_that(".fmt_duration switches to hours from one hour", {
  expect_equal(.fmt_duration(59.99), "59:59")
  expect_equal(.fmt_duration(60), "1:00:00")
  expect_equal(.fmt_duration(NA_real_), "—")
})

test_that("a rebuild after a source change recomputes the overview metrics", {
  root <- tempfile("dashboard-")
  dir.create(file.path(root, "cache"), recursive = TRUE)
  withr::defer(unlink(root, recursive = TRUE))
  src <- file.path(root, "cache", "summaries.RData")
  file.create(src)
  forced <- logical()
  testthat::local_mocked_bindings(
    load_session_data = function(...) {
      traning_data(summaries = data.frame(sessionStart = Sys.time()))
    },
    load_overview_metrics = function(..., force = FALSE) {
      forced <<- c(forced, force)
      # The first attempt sees an import land while it runs.
      if (length(forced) == 1L) Sys.setFileTime(src, Sys.time() + 60)
      list()
    },
    .dashboard_overview = function(...) list(...),
    .dashboard_health = function(...) list(),
    .dashboard_sport = function(...) list(),
    .dashboard_profile = function(...) list(),
    .dashboard_decoupling = function(...) NULL,
    .dashboard_performance = function(...) list(),
    .dashboard_mix = function(...) list()
  )
  suppressMessages(build_dashboard(root))
  expect_identical(forced, c(FALSE, TRUE))
})

test_that("Hälsa states the verdict in the words of the notification", {
  withr::local_envvar(HR_MAX = "185")
  dates <- seq(Sys.Date() - 89, Sys.Date(), by = "day")
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")),
    sport = "running", distance = 10000, avgSpeedMoving = 3,
    avgPaceMoving = 5.5, avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(50, 90), units = "mins"),
    garmin_matched = TRUE
  )
  metric <- function(name, value) {
    data.frame(date = dates, metric = name, value = value, source = "test")
  }
  health_daily <- rbind(
    metric("resting_heart_rate", c(rep(c(50, 52), 44), 58, 59)),
    metric("heart_rate_variability", c(rep(c(40, 45), 44), 20, 18)),
    metric("sleep_totalSleep", c(rep(c(7.5, 7), 44), 4, 4.5))
  )
  data <- traning_data(summaries = summaries, health_daily = health_daily)
  form <- suppressMessages(.dashboard_form(health_daily, summaries))
  prosa <- suppressMessages(health_insight_readiness(data, max_chars = Inf))$prosa

  expect_match(form$title, "^Dagsform (Grön|Gul|Röd) [0-9]+")
  expect_true(any(grepl("^Drar ner: ", form$lines)))
  # The notification puts the colour ball between the word and the status.
  expect_true(grepl(sub("^Dagsform ", "", form$title), prosa, fixed = TRUE))
  for (line in form$lines) expect_true(grepl(line, prosa, fixed = TRUE))

  # One metric only: no device log, no sleep stages, no VO2max.
  out <- suppressMessages(.dashboard_health(data, compute_readiness(
    health_daily, summaries
  )))
  expect_length(out$vo2$date, 0)
  expect_equal(length(out$readiness$date), length(out$readiness$score))
})

test_that("the ACWR notification line follows .ACWR_BANDS", {
  today <- Sys.Date()
  bands <- .ACWR_BANDS
  bands[[1]]$high <- 0.5
  bands[[3]] <- list(low = 1.1, high = 1.2, label = "ord tre")
  bands[[4]] <- list(low = 1.2, high = 10, label = "ord fyra")
  line <- function(ratio) {
    testthat::local_mocked_bindings(
      .ACWR_BANDS = bands,
      compute_acwr = function(...) data.frame(date = today, acwr = ratio)
    )
    .insight_acwr_line(data.frame(x = 1), today)
  }
  expect_match(line(1.15), "snittet, ord tre\\.$")
  expect_match(line(1.25), "snittet, ord fyra\\.$")
  expect_null(line(1.1))
  expect_null(line(0.6))
  # Below the lower limit the line states the figure without a word.
  expect_match(line(0.4), "snittet\\.$")
})

test_that("build_dashboard reads everything from data_dir", {
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(Sys.Date() - 10:1, "12:00:00")),
    sport = "running", distance = 10000, avgSpeedMoving = 3,
    avgPaceMoving = 5.5, avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(55, 10), units = "mins"),
    garmin_matched = TRUE
  )
  health_daily <- data.frame(
    date = Sys.Date() - 10:1, metric = "resting_heart_rate", value = 50,
    source = "test"
  )
  built <- dashboard_dir(summaries, health_daily)
  other <- dashboard_dir(summaries, health_daily)
  dir.create(file.path(built, "kristian"))
  writeLines(c(
    "valid_from,platform,model,os_version,certainty,origin,note",
    paste0(Sys.Date() - 5, ",apple_watch,Watch B,,exact,manual,")
  ), file.path(built, "kristian", "devices.csv"))
  Sys.setFileTime(file.path(other, "cache", "summaries.RData"), Sys.time() - 3600)

  suppressWarnings(suppressMessages(out <- build_dashboard(built)))

  expect_equal(Sys.getenv("TRANING_DATA"), other)
  health <- paste(readLines(file.path(out, "health.json")), collapse = "")
  expect_match(health, "Watch B")
  cache <- new.env()
  load(file.path(built, "cache", "overview.RData"), envir = cache)
  expect_equal(
    cache$overview_cache$summaries_mtime,
    file.info(file.path(built, "cache", "summaries.RData"))$mtime
  )
})

test_that("Sport-mix holds the daily values and one CTL per offered sport", {
  withr::local_envvar(HR_MAX = "185")
  summaries <- data.frame(
    sessionStart = as.POSIXct(c("2026-03-01 08:00", "2026-03-01 18:00", "2026-03-03 08:00")),
    sport = c("running", "cycling", "running"),
    distance = c(10000, 20000, 5000),
    avgPaceMoving = 5.5,
    avgHeartRateMoving = 150,
    duration = as.difftime(c(50, 60, 30), units = "mins"),
    durationMoving = as.difftime(c(50, 60, 30), units = "mins")
  )
  cache <- new.env()
  out <- suppressMessages(.dashboard_mix("all", summaries, pmc_cache = cache))
  expect_identical(unclass(out$sports), c("Cykling", "Löpning"))
  expect_identical(out$first, "2026-03-01")
  expect_identical(unclass(out$daily$distance$value), c(20, 10, 5))
  expect_identical(unclass(out$daily$distance$sport), c(0L, 1L, 1L))
  expect_identical(
    vapply(out$ctl, `[[`, "", "value"), c("cycling", "running", "all")
  )
  expect_identical(ls(cache), c("all", "cycling", "running"))
  expect_identical(
    unclass(out$ctl[[3]]$ctl),
    unclass(.dashboard_sport("all", summaries, NULL)$pmc$ctl)
  )
})

test_that("Tävling answers with what compute_taper_plan() and readiness give", {
  dates <- seq(Sys.Date() - 89, Sys.Date() - 1, by = "day")
  summaries <- data.frame(
    sessionStart = as.POSIXct(paste(dates, "12:00:00")),
    sport = "running", distance = 10000, avgHeartRateMoving = 150,
    durationMoving = as.difftime(rep(50, 89), units = "mins")
  )
  race <- Sys.Date() + 30
  out <- suppressWarnings(suppressMessages(report_race(summaries, race, 21.1, 2)))
  plan <- compute_taper_plan(summaries, race, 21.1, 2)
  expect_identical(out$prose, render_taper_plan_prose(plan))
  expect_identical(out$plan$`Mål (km)`, plan$target_km)
  expect_identical(tail(out$plan$Fas, 1), "Tävling")
  expect_true(out$readiness$status %in% c("Klar", "Tveksam", "Inte klar"))
})
