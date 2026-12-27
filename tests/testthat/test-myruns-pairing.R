# Tests for R/myruns_pairing.R: every recording sits on the session it was
# recorded for, or on none.

.day <- function(d) as.POSIXct("2026-01-01 08:00:00", tz = "UTC") + d * 86400

.run_at <- function(start, file = NULL) {
  structure(
    list(structure(matrix(0, 3, 1), index = start + 0:2, class = "zoo")),
    file = file, class = c("trackeRdata", "list")
  )
}

.rows <- function(start, source = "tcx", file = NA_character_) {
  data.frame(
    sessionStart = start, source = source, file = file,
    stringsAsFactors = FALSE
  )
}

.starts_of <- function(myruns) vapply(myruns, .run_start, numeric(1))

# my_dbs_save() as it was between 2026-04-07 (7333232) and 2026-08-06
# (6b6a734): summaries were sorted, myruns was not.
.save_like_april_2026 <- function(paths, summaries, myruns) {
  summaries <- summaries[order(summaries$sessionStart), , drop = FALSE]
  save(summaries, file = paths[1])
  save(myruns, file = paths[2])
}

.cache_paths <- function(dir) file.path(dir, c("summaries.RData", "myruns.RData"))

# The real cache in miniature: sessions in file order, then a batch of older
# sessions imported last, then Apple Watch rows with no recording.
.drifted_cache <- function(dir) {
  start <- .day(c(10, 20, 30, 1, 2, 15, 25))
  source <- c(rep("tcx", 5), "hae", "hae")
  paths <- .cache_paths(dir)
  .save_like_april_2026(
    paths, .rows(start, source),
    c(lapply(as.list(start[1:5]), .run_at), list(NULL, NULL))
  )
  paths
}

test_that("sorting summaries alone is what shifted the recordings", {
  paths <- .drifted_cache(withr::local_tempdir())
  env <- new.env()
  for (p in paths) load(p, envir = env)

  # Recordings of the first files are shifted by the size of the late batch
  # of old sessions (2 here, about 266 in the real cache), and by one more
  # for each Apple Watch row sorted in before them.
  true_row <- match(.starts_of(env$myruns)[1:3], as.numeric(env$summaries$sessionStart))
  expect_equal(true_row - 1:3, c(2, 3, 4))
  expect_equal(.measure_myruns_pairing(dirname(paths[1]))$n_paired, 0)
})

test_that("loading and saving a shifted cache puts every recording right", {
  paths <- .drifted_cache(withr::local_tempdir())

  expect_message(db <- my_dbs_load(paths[1], paths[2]), "5 av 5 inspelningar")
  garmin <- db$summaries$source == "tcx"
  expect_equal(
    .starts_of(db$myruns)[garmin], as.numeric(db$summaries$sessionStart[garmin])
  )
  expect_true(all(vapply(db$myruns[!garmin], is.null, logical(1))))

  my_dbs_save(paths[1], paths[2], db$summaries, db$myruns)
  expect_silent(my_dbs_load(paths[1], paths[2]))
  expect_equal(.measure_myruns_pairing(dirname(paths[1]))$n_mispaired, 0)
})

test_that("my_dbs_save repairs a shifted pair it is handed", {
  paths <- .cache_paths(withr::local_tempdir())
  start <- .day(1:3)
  expect_message(
    my_dbs_save(
      paths[1], paths[2], .rows(start),
      lapply(as.list(start[c(2, 3, 1)]), .run_at)
    ),
    "ur synk"
  )
  expect_equal(.starts_of(my_dbs_load(paths[1], paths[2])$myruns), as.numeric(start))
})

test_that("a correct pairing is left untouched, gaps included", {
  start <- .day(1:3)
  myruns <- list(.run_at(start[1]), NULL, .run_at(start[3]))
  expect_silent(res <- .align_myruns(.rows(start), myruns))
  expect_identical(res$myruns, myruns)
})

test_that("a recording past the last row is rescued rather than cut off", {
  start <- .day(1:2)
  myruns <- list(NULL, .run_at(start[2]), .run_at(start[1]))
  res <- suppressMessages(.align_myruns(.rows(start), myruns))
  expect_equal(.starts_of(res$myruns), as.numeric(start))
})

test_that("recordings without a session of their own are dropped", {
  start <- .day(1:2)
  summaries <- .rows(start, c("tcx", "hae"), c("a.tcx", "hae:b.json"))
  # A second copy of row 1, the right copy of row 1, and one whose Garmin row
  # lost to the Apple Watch row on the same second.
  myruns <- list(
    .run_at(start[1], "copy.tcx"), .run_at(start[2], "b.tcx"),
    .run_at(start[1], "/data/a.tcx")
  )
  # The copy already sits right, so it stays; order decides nothing else.
  kept <- .pair_myruns(summaries, myruns)
  expect_equal(.run_basename(kept$myruns[[1]]), "copy.tcx")
  expect_null(kept$myruns[[2]])
  expect_setequal(kept$dropped, c("b.tcx", "a.tcx"))

  # When neither sits right, the file named in the row wins.
  moved <- .pair_myruns(summaries, c(list(NULL), myruns))
  expect_equal(.run_basename(moved$myruns[[1]]), "a.tcx")
  expect_setequal(moved$dropped, c("b.tcx", "copy.tcx"))
})

test_that("a file with two sessions gives each row its own recording", {
  files <- testthat::test_path("fixtures", c("sample1.tcx", "sample2.tcx"))
  both <- c(trackeR::read_container(files[1]), trackeR::read_container(files[2]))
  summaries <- summary(both)
  class(summaries) <- "data.frame"
  summaries$source <- "tcx"

  # As get_new_workouts() leaves it: two rows, the recording on the last.
  res <- suppressMessages(.align_myruns(summaries, list(NULL, both)))
  expect_equal(.starts_of(res$myruns), as.numeric(summaries$sessionStart))
  expect_silent(.align_myruns(summaries, res$myruns))
})

test_that("load_myruns pairs the list with the table it is given", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "cache"))
  .drifted_cache(file.path(dir, "cache"))

  # A session table loaded before the last import has fewer rows.
  older <- .rows(.day(c(1, 10, 30)))
  myruns <- suppressMessages(load_myruns(dir, summaries = older))
  expect_equal(.starts_of(myruns), as.numeric(older$sessionStart))

  on_disk <- suppressMessages(load_myruns(dir))
  expect_length(on_disk, 7)
})
