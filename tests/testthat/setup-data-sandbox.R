# The suite must never write in the user's data directory. The runner in
# scripts/run_testthat.R sandboxes a whole run; this does the same for
# devtools::test() and test_file(), which do not go through it.
local({
  runner <- testthat::test_path("..", "..", "scripts", "run_testthat.R")
  if (file.exists(runner)) {
    source(runner, local = TRUE)
    leave <- .traning_enter_sandbox()
    if (!is.null(leave)) withr::defer(leave(), testthat::teardown_env())
  } else {
    # An installed package has no runner to make the copy with.
    withr::local_envvar(TRANING_DATA = NA, .local_envir = testthat::teardown_env())
  }
})
