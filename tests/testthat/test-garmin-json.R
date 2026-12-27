test_that("the default cache stays in the data directory when the person directory is a link", {
  real <- withr::local_tempdir()
  sandbox <- withr::local_tempdir()
  dir.create(file.path(real, "kristian", "filer", "gconnect"), recursive = TRUE)
  dir.create(file.path(real, "cache"))
  dir.create(file.path(sandbox, "cache"))
  file.symlink(file.path(real, "kristian"), file.path(sandbox, "kristian"))

  load_garmin_json(file.path(sandbox, "kristian", "filer", "gconnect"))

  expect_true(file.exists(file.path(sandbox, "cache", "garmin_json.RData")))
  expect_false(file.exists(file.path(real, "cache", "garmin_json.RData")))
})
