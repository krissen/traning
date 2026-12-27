# Without `health_daily`, the load functions read resting heart rate from the
# cache under TRANING_DATA. A test that is not about missing resting heart rate
# calls this, so that its result does not depend on how fresh that cache is.
local_resting_hr <- function(value = 50, .env = parent.frame()) {
  dates <- seq(as.Date("2020-01-01"), Sys.Date(), by = "day")
  testthat::local_mocked_bindings(
    load_health_data = function(...) {
      tibble::tibble(
        date = dates, metric = "resting_heart_rate",
        value = value, source = "test"
      )
    },
    .package = "traning", .env = .env
  )
}
