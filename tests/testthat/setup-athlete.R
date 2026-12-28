# The suite runs as one fixed athlete, whatever the developer's .Renviron holds.
# AGE 33 gives HRmax 185 (208 - 0.7 * age), the last-resort value of
# get_hr_max(), without its warning. A HRmax read from fixture data still wins.
withr::local_envvar(
  AGE = "33", BIRTH_YEAR = NA, HR_MAX = NA, HR_REST = NA,
  .local_envir = testthat::teardown_env()
)
