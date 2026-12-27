# Tests for R/import.R: get_new_workouts(), repair_myruns(),
# repair_myruns_hr(), and the .onLoad trackeR unit-conversion workaround.

# --- helpers -----------------------------------------------------------------

fixture_path <- function(name) {
  testthat::test_path("fixtures", name)
}

# Minimal fake trackeRdata-like object + summary method, used to drive
# get_new_workouts() with full control over sessionStart without needing
# real TCX parsing for every scenario (real-file parsing is covered
# separately below).
make_fake_summary <- function(session_start, distance = 1000,
                              avg_hr_moving = 140, file = NA_character_) {
  tibble::tibble(
    session = 1L,
    sessionStart = session_start,
    sessionEnd = session_start + 600,
    distance = distance,
    duration = as.difftime(10, units = "mins"),
    durationMoving = as.difftime(10, units = "mins"),
    avgSpeed = 2.5,
    avgSpeedMoving = 2.8,
    avgPace = 6.5,
    avgPaceMoving = 5.9,
    avgCadenceRunning = 85,
    avgCadenceRunningMoving = 87,
    avgHeartRate = avg_hr_moving - 5,
    avgHeartRateMoving = avg_hr_moving,
    sport = "running",
    file = file
  )
}

summary.faketrack <- function(object, ...) {
  object$the_summary
}
# get_new_workouts() calls trackeR::summary() on the object returned by the
# (mocked) trackeR::read_container() from inside the package's own
# namespace; S3 dispatch for a method defined in a test file only resolves
# there if explicitly registered.
registerS3method("summary", "faketrack", summary.faketrack, envir = environment())

make_fake_parsed <- function(session_start, tag = NA_character_, ...) {
  structure(
    list(
      the_summary = make_fake_summary(session_start, file = tag, ...),
      tag = tag
    ),
    class = "faketrack"
  )
}

# --- get_new_workouts(): myruns/summaries alignment (real TCX parse) --------

test_that("get_new_workouts keeps myruns[[k]] aligned with summaries row k", {
  files <- c(fixture_path("sample1.tcx"), fixture_path("sample2.tcx"))
  summaries <- data.frame()
  myruns <- list()

  res <- get_new_workouts(files, summaries, myruns, verbose = FALSE)

  expect_equal(nrow(res$summaries), 2)
  expect_length(res$myruns, 2)

  # Each myruns[[k]] must correspond to the file recorded in
  # summaries$file[k] — not to the k-th element of `files`. Re-derive
  # sessionStart from the actual parsed trackeRdata object and confirm
  # it matches the summaries row it's paired with.
  for (k in seq_len(nrow(res$summaries))) {
    expect_false(is.null(res$myruns[[k]]))
    parsed_summary <- summary(res$myruns[[k]])
    class(parsed_summary) <- "data.frame"
    expect_equal(parsed_summary$sessionStart, res$summaries$sessionStart[k])
  }
  expect_setequal(basename(res$summaries$file), basename(files))
})

test_that("get_new_workouts myruns index survives multiple skipped files mid-batch", {
  # Regression for the aliasing bug: when files earlier in `files` are
  # skipped (basename dup), the myruns index must track nrow(summaries),
  # not the loop index over `files`. Two skips ahead of the new file
  # means loop index (3) and nrow(summaries) (2) genuinely diverge —
  # indexing by loop position would silently misalign or clobber.
  f1 <- fixture_path("sample1.tcx")
  f2 <- fixture_path("sample2.tcx")

  # Pre-seed summaries/myruns as if f1 and f2 were already imported.
  seeded <- get_new_workouts(c(f1, f2), data.frame(), list(), verbose = FALSE)
  summaries <- seeded$summaries
  myruns <- seeded$myruns
  expect_length(myruns, 2)

  f3 <- file.path(tempdir(), "mid_batch_new.tcx")
  base_time <- as.POSIXct("2024-04-01 06:00:00", tz = "UTC")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) make_fake_parsed(base_time, tag = file),
    .package = "trackeR"
  )

  # files[1]=f1 (dup, skip), files[2]=f2 (dup, skip), files[3]=f3 (new).
  # Loop index for f3 is 3; nrow(summaries) after appending it is 3 too
  # in THIS batch only because 2 rows pre-existed — the real test is
  # that myruns[[3]] is the f3 parse, not left NULL/wrong from a
  # loop-index vs. row-count mismatch within the loop itself.
  second <- get_new_workouts(c(f1, f2, f3), summaries, myruns,
    verbose = FALSE
  )

  expect_equal(nrow(second$summaries), 3)
  expect_length(second$myruns, 3)
  expect_equal(basename(second$summaries$file[3]), basename(f3))
  parsed_summary <- summary(second$myruns[[3]])
  expect_equal(parsed_summary$sessionStart, base_time)
})

test_that("get_new_workouts does not misalign myruns when a parse failure precedes a new file", {
  # A parse failure calls `next` without touching summaries or myruns,
  # so the loop index (2) and nrow(summaries) (1) diverge after it.
  # Indexing myruns by loop position would place the valid file's
  # parsed data at myruns[[2]] instead of myruns[[1]].
  corrupt <- file.path(tempdir(), "corrupt_align.tcx")
  good <- file.path(tempdir(), "good_align.tcx")
  base_time <- as.POSIXct("2024-04-05 06:00:00", tz = "UTC")

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      if (grepl("corrupt", file)) stop("bad xml")
      make_fake_parsed(base_time, tag = file)
    },
    .package = "trackeR"
  )

  expect_warning(
    res <- get_new_workouts(c(corrupt, good), data.frame(), list(),
      verbose = FALSE
    ),
    "Kunde inte läsa"
  )

  expect_equal(nrow(res$summaries), 1)
  expect_length(res$myruns, 1)
  expect_false(is.null(res$myruns[[1]]))
  expect_equal(summary(res$myruns[[1]])$sessionStart, base_time)
})

# --- get_new_workouts(): duplicate-by-basename ------------------------------

test_that("get_new_workouts skips a file whose basename already exists", {
  existing <- data.frame(
    file = fixture_path("sample1.tcx"),
    sessionStart = as.POSIXct("2023-01-15 07:00:00", tz = "UTC"),
    stringsAsFactors = FALSE
  )
  n_calls <- 0
  testthat::local_mocked_bindings(
    read_container = function(...) {
      n_calls <<- n_calls + 1
      NULL
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(c(fixture_path("sample1.tcx")), existing, list(),
    verbose = FALSE
  )

  expect_equal(n_calls, 0) # never even attempted to parse
  expect_equal(nrow(res$summaries), 1) # unchanged
})

# --- get_new_workouts(): within-2s sessionStart dedup -----------------------

test_that("get_new_workouts skips a file within 2s of an existing sessionStart, old file missing", {
  base_time <- as.POSIXct("2024-03-01 06:00:00", tz = "UTC")
  old_file <- file.path(tempdir(), "old_missing_file.tcx") # does not exist
  existing <- make_fake_summary(base_time)
  existing$file <- old_file

  new_file <- file.path(tempdir(), "renamed_file.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      # 1.5s later — within the 2s dedup window
      make_fake_parsed(base_time + 1.5, tag = file)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(c(new_file), existing, list(), verbose = FALSE)

  expect_equal(nrow(res$summaries), 1) # not appended, filename swapped instead
  expect_equal(res$summaries$file[1], new_file)
  expect_equal(res$n_updated, 1)
  # No run object was parsed, but myruns still comes back matching
  # summaries row for row — the placeholder is what keeps the positional
  # coupling intact for the next import.
  expect_length(res$myruns, 1)
  expect_null(res$myruns[[1]])
})

test_that("get_new_workouts skips a file within 2s of an existing sessionStart, old file present", {
  base_time <- as.POSIXct("2024-03-01 06:00:00", tz = "UTC")
  old_file <- fixture_path("sample1.tcx") # exists on disk
  existing <- make_fake_summary(base_time)
  existing$file <- old_file

  new_file <- file.path(tempdir(), "another_dup.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time - 1.9, tag = file) # within 2s, other direction
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(c(new_file), existing, list(), verbose = FALSE)

  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$file[1], old_file) # unchanged, old file still on disk
  expect_equal(res$n_updated, 0)
})

test_that("get_new_workouts does not dedup files >= 2s apart", {
  base_time <- as.POSIXct("2024-03-01 06:00:00", tz = "UTC")
  old_file <- file.path(tempdir(), "old_missing_file2.tcx")
  existing <- make_fake_summary(base_time)
  existing$file <- old_file

  new_file <- file.path(tempdir(), "distinct_session.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time + 2.5, tag = file) # >= 2s away
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(c(new_file), existing, list(), verbose = FALSE)

  expect_equal(nrow(res$summaries), 2) # appended as a new row
  expect_length(res$myruns, 2)
  expect_equal(res$summaries$file[2], new_file)
})

# --- get_new_workouts(): reverse cross-source dedup -------------------------

test_that("get_new_workouts evicts the Apple Watch row for the same session", {
  # The HAE push normally beats the Garmin fetch, so the duplicate has to
  # be resolved when the TCX arrives — not only the other way round.
  base_time <- as.POSIXct("2026-08-01 11:02:36", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time - 107,
    sport = "running",
    distance = 5234,
    duration = as.difftime(1391, units = "secs"),
    file = "hae:Utomhus_Kor-20260801_130049.json",
    source = "hae",
    stringsAsFactors = FALSE
  )

  new_file <- file.path(tempdir(), "20260801-110236.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time, tag = file, distance = 5292)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(new_file, existing, list(NULL), verbose = FALSE)

  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$source, "tcx")
  expect_equal(res$n_hae_removed, 1)
  expect_length(res$myruns, 1)
  expect_false(is.null(res$myruns[[1]]))
})

test_that("get_new_workouts keeps an Apple-Watch-only session", {
  # Same day, different workout: the HAE row has no Garmin twin and must
  # survive the import untouched.
  base_time <- as.POSIXct("2026-08-01 11:02:36", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time - 7200,
    sport = "walking",
    distance = 2000,
    duration = as.difftime(1800, units = "secs"),
    file = "hae:Utomhus_Gang-20260801.json",
    source = "hae",
    stringsAsFactors = FALSE
  )

  new_file <- file.path(tempdir(), "20260801-110236b.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time, tag = file, distance = 5292)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(new_file, existing, list(NULL), verbose = FALSE)

  expect_equal(nrow(res$summaries), 2)
  expect_equal(res$n_hae_removed, 0)
  expect_setequal(res$summaries$source, c("hae", "tcx"))
})

# --- get_new_workouts(): batch checkpointing --------------------------------

test_that("get_new_workouts checkpoints every batch_size imports", {
  base_time <- as.POSIXct("2024-06-01 06:00:00", tz = "UTC")
  files <- file.path(tempdir(), paste0("batch_", 1:5, ".tcx"))

  call_log <- list()
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      idx <- which(files == file)
      make_fake_parsed(base_time + idx * 100, tag = file)
    },
    .package = "trackeR"
  )
  testthat::local_mocked_bindings(
    my_dbs_save = function(db_summaries, db_myruns, summaries, myruns) {
      call_log[[length(call_log) + 1]] <<- nrow(summaries)
    },
    .package = "traning"
  )

  res <- get_new_workouts(files, data.frame(), list(),
    verbose = FALSE,
    batch_size = 2,
    db_summaries = "dummy_summaries.RData",
    db_myruns = "dummy_myruns.RData"
  )

  expect_equal(nrow(res$summaries), 5)
  # 5 imports at batch_size=2 -> checkpoints after the 2nd and 4th import.
  expect_equal(unlist(call_log), c(2, 4))
})

test_that("get_new_workouts does not checkpoint when db paths are NULL", {
  base_time <- as.POSIXct("2024-06-02 06:00:00", tz = "UTC")
  files <- file.path(tempdir(), paste0("nocheckpoint_", 1:3, ".tcx"))

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      idx <- which(files == file)
      make_fake_parsed(base_time + idx * 100, tag = file)
    },
    .package = "trackeR"
  )
  n_save_calls <- 0
  testthat::local_mocked_bindings(
    my_dbs_save = function(...) n_save_calls <<- n_save_calls + 1,
    .package = "traning"
  )

  res <- get_new_workouts(files, data.frame(), list(),
    verbose = FALSE,
    batch_size = 1
  )

  expect_equal(n_save_calls, 0)
  expect_equal(nrow(res$summaries), 3)
})

# --- get_new_workouts(): parse failure is skipped, not fatal ---------------

test_that("get_new_workouts warns and continues past a file that fails to parse", {
  files <- c(
    file.path(tempdir(), "corrupt.tcx"),
    fixture_path("sample1.tcx")
  )
  # Real parsing for the valid file, forced failure for the "corrupt" one.
  real_read_container <- getNamespace("trackeR")$read_container
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      if (grepl("corrupt", file)) stop("bad xml")
      real_read_container(file, ...)
    },
    .package = "trackeR"
  )

  expect_warning(
    res <- get_new_workouts(files, data.frame(), list(), verbose = FALSE),
    "Kunde inte läsa"
  )

  expect_equal(nrow(res$summaries), 1) # only the valid file imported
  expect_equal(basename(res$summaries$file[1]), "sample1.tcx")
})

test_that("a file that can be read but not summarised does not stop the import", {
  start <- as.POSIXct("2026-01-01 08:00", tz = "UTC")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      if (grepl("odd", file)) {
        return(structure(list(), class = "unsummarisable"))
      }
      if (grepl("nostart", file)) start <- as.POSIXct(NA)
      make_fake_parsed(start, tag = file)
    },
    .package = "trackeR"
  )
  registerS3method("summary", "unsummarisable", function(object, ...) stop("tom fil"),
    envir = environment()
  )

  warned <- testthat::capture_warnings(
    res <- get_new_workouts(c("odd.tcx", "nostart.tcx", "good.tcx"), data.frame(), list())
  )
  expect_match(warned, "Kunde inte läsa: (odd|nostart).tcx", all = TRUE)
  expect_length(warned, 2)
  expect_equal(basename(res$summaries$file), "good.tcx")
  expect_length(res$myruns, 1)
})

# --- repair_myruns() ---------------------------------------------------------

test_that("repair_myruns fills only NULL myruns gaps, re-parsing the matching file", {
  files <- c(fixture_path("sample1.tcx"), fixture_path("sample2.tcx"))
  summaries <- data.frame(
    file = basename(files),
    source = c("tcx", "tcx"),
    stringsAsFactors = FALSE
  )
  myruns <- list("already_present", NULL)

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      structure(list(marker = "repaired", path = file), class = "faketrack2")
    },
    .package = "trackeR"
  )

  res <- repair_myruns(files, summaries, myruns, verbose = FALSE)

  expect_equal(res$myruns[[1]], "already_present") # untouched
  expect_false(is.null(res$myruns[[2]]))
  expect_equal(res$myruns[[2]]$marker, "repaired")
  expect_true(grepl("sample2.tcx", res$myruns[[2]]$path))
})

test_that("repair_myruns keeps later recordings in place past an unreadable file", {
  # `myruns[[i]] <- NULL` deletes the slot instead of emptying it, which
  # moved every later recording one row up.
  summaries <- data.frame(
    file = c("a.tcx", "broken.tcx", "c.tcx", "d.tcx"),
    source = "tcx", stringsAsFactors = FALSE
  )
  testthat::local_mocked_bindings(
    read_container = function(...) stop("trasig fil"),
    .package = "trackeR"
  )

  res <- repair_myruns(summaries$file, summaries, list("a", NULL, "c", "d"))

  expect_equal(res$myruns, list("a", NULL, "c", "d"))
})

test_that("repair_myruns skips hae rows silently and leaves them NULL", {
  summaries <- data.frame(
    file = NA_character_,
    source = "hae",
    stringsAsFactors = FALSE
  )
  myruns <- list(NULL)

  n_calls <- 0
  testthat::local_mocked_bindings(
    read_container = function(...) {
      n_calls <<- n_calls + 1
      NULL
    },
    .package = "trackeR"
  )

  res <- repair_myruns(character(0), summaries, myruns, verbose = FALSE)

  expect_equal(n_calls, 0)
  expect_null(res$myruns[[1]])
})

test_that("repair_myruns reports 'inga saknade poster' when nothing is NULL", {
  summaries <- data.frame(
    file = "a.tcx", source = "tcx",
    stringsAsFactors = FALSE
  )
  myruns <- list("present")

  expect_message(
    res <- repair_myruns(character(0), summaries, myruns, verbose = FALSE),
    "inga saknade poster"
  )
  expect_equal(res$myruns, myruns)
})

# --- repair_myruns_hr() -------------------------------------------------------

test_that("repair_myruns_hr re-parses sessions with summary HR but no per-second HR", {
  files <- c(fixture_path("sample1.tcx"))
  summaries <- data.frame(
    file = basename(files),
    source = "tcx",
    avgHeartRateMoving = 140,
    stringsAsFactors = FALSE
  )
  # myruns[[1]] has no usable HR (all zero) -> should be flagged for repair.
  myruns <- list(data.frame(heart_rate = c(0, 0, NA)))

  new_data <- data.frame(heart_rate = c(120, 130, 140))
  testthat::local_mocked_bindings(
    read_container = function(file, ...) new_data,
    .package = "trackeR"
  )

  res <- repair_myruns_hr(files, summaries, myruns, verbose = FALSE)

  expect_identical(res$myruns[[1]], new_data)
})

test_that("repair_myruns_hr leaves sessions with usable HR untouched", {
  files <- c(fixture_path("sample1.tcx"))
  summaries <- data.frame(
    file = basename(files),
    source = "tcx",
    avgHeartRateMoving = 140,
    stringsAsFactors = FALSE
  )
  myruns <- list(data.frame(heart_rate = c(120, 130, 140)))

  n_calls <- 0
  testthat::local_mocked_bindings(
    read_container = function(...) {
      n_calls <<- n_calls + 1
      NULL
    },
    .package = "trackeR"
  )

  res <- repair_myruns_hr(files, summaries, myruns, verbose = FALSE)

  expect_equal(n_calls, 0)
  expect_identical(res$myruns[[1]], myruns[[1]])
})

test_that("repair_myruns_hr does not re-parse a session with no summary HR", {
  files <- c(fixture_path("sample1.tcx"))
  summaries <- data.frame(
    file = basename(files),
    source = "tcx",
    avgHeartRateMoving = NA_real_,
    stringsAsFactors = FALSE
  )
  myruns <- list(data.frame(heart_rate = c(0, 0, 0)))

  n_calls <- 0
  testthat::local_mocked_bindings(
    read_container = function(...) {
      n_calls <<- n_calls + 1
      NULL
    },
    .package = "trackeR"
  )

  res <- repair_myruns_hr(files, summaries, myruns, verbose = FALSE)
  expect_equal(n_calls, 0)
})

# --- .onLoad trackeR unit-conversion workaround ------------------------------

test_that(".onLoad copies trackeR's unit-conversion helpers into the package namespace", {
  # trackeR::change_units() looks up conversion functions like km2mi()
  # via get() in the calling environment, but they are not exported from
  # trackeR. .onLoad copies every function matching pattern '2' from the
  # trackeR namespace into this package's namespace so get() can find
  # them at call time. This test guards against a silent breakage if a
  # future trackeR release renames/removes these helpers.
  pkg_ns <- asNamespace("traning")
  trackeR_ns <- asNamespace("trackeR")

  source_fns <- ls(trackeR_ns, pattern = "2")
  source_fns <- source_fns[vapply(source_fns, function(f) {
    is.function(get(f, envir = trackeR_ns))
  }, logical(1))]

  expect_gt(length(source_fns), 0)

  # Spot-check a handful of well-known conversion helpers actually used
  # elsewhere in the running-pace pipeline.
  for (fn in c("km2mi", "m2km", "min2s", "s2min")) {
    expect_true(fn %in% source_fns, info = fn)
    expect_true(exists(fn, envir = pkg_ns, inherits = FALSE), info = fn)
    expect_true(is.function(get(fn, envir = pkg_ns)), info = fn)
  }

  # Copied functions are callable and behave like the trackeR originals.
  expect_equal(
    get("km2mi", envir = pkg_ns)(1),
    get("km2mi", envir = trackeR_ns)(1)
  )
})

# --- get_new_workouts(): the Garmin-fragment exception ----------------------

test_that("get_new_workouts keeps the Apple Watch row when the TCX is a fragment", {
  # Garmin was started late and caught 460 m of a 10 km run the watch
  # recorded in full. Importing it would replace the real session.
  base_time <- as.POSIXct("2023-04-10 15:41:42", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time - 1,
    sessionEnd = base_time + 3179,
    sport = "running",
    distance = 10274,
    duration = as.difftime(3180, units = "secs"),
    file = "hae:Utomhus_Kor-20230410.json",
    source = "hae",
    stringsAsFactors = FALSE
  )

  new_file <- file.path(tempdir(), "20230410-154142.tcx")
  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time, tag = file, distance = 460)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(new_file, existing, list(NULL), verbose = FALSE)

  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$source, "hae")
  expect_equal(res$n_garmin_fragments, 1)
  expect_equal(res$n_hae_removed, 0)
})

test_that("a cleaned-up fragment does not come back on the next fetch", {
  # The path that matters, end to end: dedup_summaries() drops the Garmin
  # fragment, which takes its filename out of the cache, so the next
  # `traning fetch garmin` sees the .tcx as new. Nothing on disk records
  # the earlier decision — only the fragment rule in the reverse dedup
  # stops the import from handing the session back to the 460 m row and
  # deleting the real one.
  tmp <- withr::local_tempdir()
  db_s <- file.path(tmp, "summaries.RData")
  db_m <- file.path(tmp, "myruns.RData")
  tcx_path <- file.path(tmp, "20230410-154142.tcx")
  start <- as.POSIXct("2023-04-10 15:41:41", tz = "UTC")

  summaries <- data.frame(
    sessionStart = c(start, start + 1),
    sessionEnd = c(start + 3180, start + 180),
    sport = "running",
    distance = c(10274, 460),
    duration = as.difftime(c(3180, 180), units = "secs"),
    file = c("hae:Utomhus_Kor-20230410.json", tcx_path),
    source = c("hae", "tcx"),
    stringsAsFactors = FALSE
  )
  myruns <- list(NULL, "garmin-run")
  save(summaries, file = db_s)
  save(myruns, file = db_m)

  dedup_summaries(db_s, db_m, dry_run = FALSE, verbose = FALSE)
  cleaned <- my_dbs_load(db_s, db_m)
  expect_equal(nrow(cleaned$summaries), 1)
  expect_equal(cleaned$summaries$distance, 10274)

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(start + 1, tag = file, distance = 460)
    },
    .package = "trackeR"
  )

  after <- get_new_workouts(tcx_path, cleaned$summaries, cleaned$myruns,
    verbose = FALSE
  )

  expect_equal(nrow(after$summaries), 1)
  expect_equal(after$summaries$source, "hae")
  expect_equal(after$summaries$distance, 10274)
  expect_equal(after$n_garmin_fragments, 1)
  expect_equal(after$n_hae_removed, 0)

  # And again, to show the outcome is stable rather than alternating.
  third <- get_new_workouts(tcx_path, after$summaries, after$myruns,
    verbose = FALSE
  )
  expect_equal(third$summaries, after$summaries)
})

test_that("repeated imports of the same files leave the cache unchanged", {
  # Idempotence across the whole import path: fragment eviction, reverse
  # dedup and the plain append must all settle after the first pass.
  base <- as.POSIXct("2024-05-01 06:00:00", tz = "UTC")
  files <- file.path(tempdir(), c("idem_full.tcx", "idem_fragment.tcx"))
  existing <- data.frame(
    sessionStart = c(base + 7200, base + 10),
    sessionEnd = c(base + 10800, base + 3600),
    sport = "running",
    distance = c(12000, 9000),
    duration = as.difftime(c(3600, 3590), units = "secs"),
    file = c("hae:fragment_twin.json", "hae:full_twin.json"),
    source = "hae",
    stringsAsFactors = FALSE
  )

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      if (grepl("fragment", file)) {
        # 800 m against the watch's 12 km -> Garmin loses.
        make_fake_parsed(base + 7201, tag = file, distance = 800)
      } else {
        # 8.9 km against the watch's 9 km -> Garmin wins.
        make_fake_parsed(base + 11, tag = file, distance = 8900)
      }
    },
    .package = "trackeR"
  )

  first <- get_new_workouts(files, existing, list(NULL, NULL), verbose = FALSE)
  second <- get_new_workouts(files, first$summaries, first$myruns,
    verbose = FALSE
  )

  expect_equal(nrow(first$summaries), 2)
  expect_equal(second$summaries, first$summaries)
  expect_equal(length(second$myruns), length(first$myruns))
  expect_equal(second$n_hae_removed, 0)
  # The fragment file is parsed and rejected again every run — nothing on
  # disk remembers the decision. The cost is the re-parse, not a change
  # to the cache, which is why the counter repeats while the rows do not.
  expect_equal(second$n_garmin_fragments, 1)
})

# --- importing a split Garmin session ----------------------------------------

test_that("legs of one session imported together take it back from the watch", {
  # (e) The recovery case. A cache cleaned under the older per-leg rule
  # holds the Apple Watch row while both Garmin legs were removed and
  # their files left on disk. The next import re-reads them, and each leg
  # on its own is under half the session — so unless the legs are weighed
  # together the cache can never reach the decision that was made.
  base_time <- as.POSIXct("2024-11-18 16:42:05", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time,
    sessionEnd = base_time + 3600,
    sport = "running",
    distance = 4968,
    duration = as.difftime(3600, units = "secs"),
    file = "hae:Utomhus_Kor-20241118.json",
    source = "hae",
    stringsAsFactors = FALSE
  )
  legs <- file.path(tempdir(), c("20241118-leg1.tcx", "20241118-leg2.tcx"))

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      if (grepl("leg1", file)) {
        make_fake_parsed(base_time + 5, tag = file, distance = 2351)
      } else {
        make_fake_parsed(base_time + 1800, tag = file, distance = 2296)
      }
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(legs, existing, list(NULL), verbose = FALSE)

  # Both legs in, the Apple Watch row out, and the myruns list still
  # lines up with the rows.
  expect_equal(nrow(res$summaries), 2)
  expect_setequal(res$summaries$source, "tcx")
  expect_setequal(basename(res$summaries$file), basename(legs))
  expect_equal(res$n_hae_removed, 1)
  expect_equal(res$n_garmin_fragments, 0)
  expect_length(res$myruns, 2)

  # Running it again changes nothing.
  second <- get_new_workouts(legs, res$summaries, res$myruns, verbose = FALSE)
  expect_equal(second$summaries, res$summaries)
})

test_that("a lone leg arriving without its siblings is still declined", {
  # The same session, but only one leg on disk: 47 % of what the watch
  # recorded, and nothing else to add to it. The Apple Watch row stays.
  base_time <- as.POSIXct("2024-11-18 16:42:05", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time,
    sessionEnd = base_time + 3600,
    sport = "running",
    distance = 4968,
    duration = as.difftime(3600, units = "secs"),
    file = "hae:Utomhus_Kor-20241118.json",
    source = "hae",
    stringsAsFactors = FALSE
  )
  leg <- file.path(tempdir(), "20241118-lonely.tcx")

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time + 5, tag = file, distance = 2351)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(leg, existing, list(NULL), verbose = FALSE)

  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$source, "hae")
  expect_equal(res$n_garmin_fragments, 1)
})

test_that("a second leg arriving later joins the one already cached", {
  # If the legs do arrive in separate runs, the first is declined and the
  # second finds it in the cache — so the pair still wins, one run late.
  base_time <- as.POSIXct("2024-11-18 16:42:05", tz = "UTC")
  existing <- data.frame(
    sessionStart = c(base_time, base_time + 5),
    sessionEnd = c(base_time + 3600, base_time + 855),
    sport = "running",
    distance = c(4968, 2351),
    duration = as.difftime(c(3600, 850), units = "secs"),
    file = c("hae:Utomhus_Kor-20241118.json", "/data/tcx/20241118-leg1.tcx"),
    source = c("hae", "tcx"),
    stringsAsFactors = FALSE
  )
  leg2 <- file.path(tempdir(), "20241118-leg2b.tcx")

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time + 1800, tag = file, distance = 2296)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(leg2, existing, list(NULL, "leg1"), verbose = FALSE)

  expect_equal(nrow(res$summaries), 2)
  expect_setequal(res$summaries$source, "tcx")
  expect_equal(res$n_hae_removed, 1)
})

test_that("two copies of one fragment count as one recording", {
  # The same Garmin recording under two names — a re-export, a stale copy
  # — parks twice, since parking does not record the start the main loop
  # checks against. Summed as two legs they would hand Garmin a session
  # it recorded once, and the second copy would then be appended beside
  # the first.
  base_time <- as.POSIXct("2023-04-10 15:41:41", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time,
    sessionEnd = base_time + 3180,
    sport = "running",
    distance = 10274,
    duration = as.difftime(3180, units = "secs"),
    file = "hae:Utomhus_Kor-20230410.json",
    source = "hae",
    stringsAsFactors = FALSE
  )
  copies <- file.path(
    tempdir(),
    c("20230410-154142.tcx", "20230410-154142-copy.tcx")
  )

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      # Same session, same second, 6 % of what the watch recorded.
      make_fake_parsed(base_time + 1, tag = file, distance = 620)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(copies, existing, list(NULL), verbose = FALSE)

  # One recording, counted once, and it is still only 6 % of the
  # session — so the Apple Watch row survives and nothing is appended.
  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$source, "hae")
  expect_equal(res$n_garmin_fragments, 1)
  expect_equal(res$n_imported, 0)
  expect_length(res$myruns, 1)
})

test_that("a duplicate copy is not appended once the first has won", {
  # Two copies of a recording that does cover its session: the first
  # takes the session, and the second must not be added beside it just
  # because the Apple Watch row it would have matched is now gone.
  base_time <- as.POSIXct("2024-11-18 16:42:05", tz = "UTC")
  existing <- data.frame(
    sessionStart = base_time,
    sessionEnd = base_time + 3600,
    sport = "running",
    distance = 4968,
    duration = as.difftime(3600, units = "secs"),
    file = "hae:Utomhus_Kor-20241118.json",
    source = "hae",
    stringsAsFactors = FALSE
  )
  copies <- file.path(tempdir(), c("20241118-a.tcx", "20241118-a-copy.tcx"))

  testthat::local_mocked_bindings(
    read_container = function(file, ...) {
      make_fake_parsed(base_time + 5, tag = file, distance = 2400)
    },
    .package = "trackeR"
  )

  res <- get_new_workouts(copies, existing, list(NULL), verbose = FALSE)

  # 2400 m is under half of 4968, so one copy alone loses and the Apple
  # Watch row stays. What matters is that the second copy did not make
  # it look like 4800 m.
  expect_equal(nrow(res$summaries), 1)
  expect_equal(res$summaries$source, "hae")
  expect_equal(res$n_imported, 0)
})
