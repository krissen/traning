# Hälsa: one file, the whole history. The browser applies the date range.

# The verdict of the morning notification and of Vayu's get_form, in the same
# words: the header and the component lines of health_insight_readiness(),
# without its lines about training and alcohol.
.dashboard_form <- function(health_daily, summaries, readiness = NULL) {
  ctx <- .readiness_for_insight(health_daily, summaries, readiness = readiness)
  if (is.null(ctx)) {
    return(NULL)
  }
  row <- ctx$row
  comps <- .readiness_component_summary(ctx)
  status <- row$readiness_status
  quality <- .readiness_quality_note(row$data_quality, comps)
  title <- if (!is.null(quality$unjudged)) {
    quality$unjudged
  } else if (!is.na(status) && is.finite(row$readiness_score)) {
    paste0(
      "Dagsform ", status, " ", round(row$readiness_score), quality$suffix, "."
    )
  } else {
    "Dagsform — otillräckligt underlag."
  }
  lines <- function(names, flagged) {
    parts <- character()
    for (name in names) {
      c <- comps[[name]]
      if (!is.null(c) && isTRUE(c$flag) == flagged && !is.na(c$value)) {
        kind <- if (flagged) {
          "neg"
        } else if (!is.na(c$score) && c$score >= 80) {
          "pos"
        } else {
          "ok"
        }
        parts <- c(parts, .render_component(name, c, kind))
      }
    }
    if (length(parts) == 0L) {
      return(NULL)
    }
    paste0(if (flagged) "Drar ner: " else "OK: ", paste(parts, collapse = ", "), ".")
  }
  list(
    date = format(row$date),
    status = status,
    title = title,
    lines = I(c(
      lines(names(comps), TRUE),
      lines(c("hrv", "sleep", "rhr", "load", "wrist_temp"), FALSE)
    ))
  )
}

# `readiness` is compute_readiness() for the whole history.
.dashboard_health <- function(td, readiness) {
  health <- td@health_daily
  of <- function(metric) {
    rows <- health[health$metric == metric, ]
    rows[order(rows$date), ]
  }
  series <- function(df) lapply(as.list(df), I)

  # The columns and rounding of report_readiness().
  r <- readiness[order(readiness$date), ]
  days <- data.frame(
    date = format(r$date), score = round(r$readiness_score),
    status = r$readiness_status, hrv = round(r$hrv_ms), hrv_7d = round(r$hrv_7d),
    hrv_z = round(r$hrv_z, 1), rhr = round(r$resting_hr),
    rhr_dev = round(r$rhr_deviation, 1), sleep = round(r$sleep_total, 1),
    trimp = round(r$daily_trimp), tsb = round(r$tsb, 1), quality = r$data_quality,
    atl = round(r$atl, 1), ctl = round(r$ctl, 1), sleep_flag = r$sleep_flag
  )
  if ("wrist_temp" %in% names(r)) days$temp_dev <- round(r$wrist_temp_deviation, 2)

  hrv <- .hrv_assessment(health)
  # get_readiness() has no column for a metric that was never measured.
  wide <- as.data.frame(get_readiness(health))
  stages <- c("totalSleep", "deep", "rem", "core", "awake")
  for (stage in setdiff(paste0("sleep_", stages), names(wide))) {
    wide[[stage]] <- rep(NA_real_, nrow(wide))
  }
  asleep <- rowSums(!is.na(wide[paste0("sleep_", stages)])) > 0
  sleep <- data.frame(
    date = format(wide$date),
    lapply(stats::setNames(nm = stages), function(s) wide[[paste0("sleep_", s)]])
  )[asleep, ]

  runs <- td@summaries
  class(runs) <- setdiff(class(runs), "trackeRdataSummary")
  garmin <- if ("garmin_vO2MaxValue" %in% names(runs)) {
    runs <- runs[!is.na(runs$garmin_vO2MaxValue) & !is.na(runs$sessionStart), ]
    runs <- runs[order(runs$sessionStart), ]
    data.frame(
      date = format(as.Date(runs$sessionStart)), value = runs$garmin_vO2MaxValue
    )
  } else {
    data.frame(date = character(), value = numeric())
  }

  rhr <- of("resting_heart_rate")
  vo2 <- of("vo2_max")
  list(
    form = .dashboard_form(health, td@summaries, readiness),
    readiness = series(days),
    hrv = c(
      series(data.frame(
        date = format(hrv$date), measure = hrv$hrv_measure, ms = hrv$hrv_ms,
        week = hrv$hrv_7d, low = hrv$hrv_low, high = hrv$hrv_high, z = hrv$hrv_z
      )),
      zone = .hrv_zone_sd
    ),
    rhr = series(data.frame(
      date = format(rhr$date), value = rhr$value, source = rhr$source
    )),
    sleep = series(sleep),
    vo2 = series(data.frame(date = format(vo2$date), value = vo2$value)),
    garmin_vo2 = series(garmin),
    devices = .dashboard_devices("apple_watch")
  )
}

# Device changes of a platform; `swap` marks a new model rather than firmware.
.dashboard_devices <- function(platform) {
  changes <- device_changes(read_device_log(), platform = platform)
  changes <- changes[order(changes$valid_from), ]
  list(
    date = I(format(changes$valid_from)),
    label = I(as.character(.device_change_label(changes))),
    swap = I(as.logical(changes$is_model_change))
  )
}
