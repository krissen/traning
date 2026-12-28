# Tests for R/health_export.R

test_that(".parse_metric handles standard qty format", {
  metric_obj <- list(
    name = "step_count",
    units = "count",
    data = list(
      list(date = "2026-01-05 00:00:00 +0100", qty = 10000, source = "AW"),
      list(date = "2026-01-06 00:00:00 +0100", qty = 8000, source = "AW")
    )
  )
  result <- traning:::.parse_metric(metric_obj)
  expect_equal(nrow(result), 2)
  expect_equal(result$metric, c("step_count", "step_count"))
  expect_equal(result$value, c(10000, 8000))
  expect_s3_class(result$date, "Date")
})

test_that(".parse_metric handles heart_rate Min/Avg/Max format", {
  metric_obj <- list(
    name = "heart_rate",
    units = "count/min",
    data = list(
      list(
        date = "2026-01-05 00:00:00 +0100", Min = 40, Avg = 60, Max = 150,
        source = "AW"
      )
    )
  )
  result <- traning:::.parse_metric(metric_obj)
  expect_equal(nrow(result), 3)
  expect_setequal(
    result$metric,
    c("heart_rate_min", "heart_rate_avg", "heart_rate_max")
  )
  expect_equal(result$value[result$metric == "heart_rate_min"], 40)
  expect_equal(result$value[result$metric == "heart_rate_avg"], 60)
  expect_equal(result$value[result$metric == "heart_rate_max"], 150)
})

test_that(".parse_metric handles sleep_analysis nested format", {
  metric_obj <- list(
    name = "sleep_analysis",
    units = "hr",
    data = list(
      list(
        date = "2026-01-05 00:00:00 +0100", totalSleep = 7.0,
        core = 4.3, deep = 0.5, rem = 2.2, awake = 0.1, inBed = 0,
        asleep = 0, sleepStart = "2026-01-04 23:30:00 +0100",
        sleepEnd = "2026-01-05 06:30:00 +0100",
        inBedStart = "2026-01-04 23:30:00 +0100",
        inBedEnd = "2026-01-05 06:30:00 +0100",
        source = "AW"
      )
    )
  )
  result <- traning:::.parse_metric(metric_obj)
  expect_true(nrow(result) > 0)
  expect_true("sleep_totalSleep" %in% result$metric)
  expect_true("sleep_deep" %in% result$metric)
  expect_true("sleep_sleepStart" %in% result$metric)
  expect_equal(result$value[result$metric == "sleep_totalSleep"], 7.0)
})

test_that(".clean_sources drops Connect when pure AW exists for same date", {
  df <- tibble::tibble(
    date   = as.Date(c("2026-01-05", "2026-01-05", "2026-01-05")),
    metric = c("resting_heart_rate", "resting_heart_rate", "step_count"),
    value  = c(77, 50, 10000),
    source = c("AW | Connect", "AW", "AW | Connect")
  )
  result <- suppressMessages(traning:::.clean_sources(df))
  expect_equal(nrow(result), 2)
  # Connect-contaminated RHR dropped because pure AW exists for same date
  expect_equal(result$value[result$metric == "resting_heart_rate"], 50)
  # step_count with Connect source kept (not in contaminated list)
  expect_equal(result$value[result$metric == "step_count"], 10000)
})

test_that(".clean_sources keeps Connect as fallback when no pure AW exists", {
  df <- tibble::tibble(
    date   = as.Date(c("2026-01-05", "2026-01-06")),
    metric = c("resting_heart_rate", "resting_heart_rate"),
    value  = c(77, 51),
    source = c("AW | Connect", "AW")
  )
  result <- suppressMessages(traning:::.clean_sources(df))
  # Jan 5: only Connect → kept as fallback. Jan 6: pure AW → kept.
  expect_equal(nrow(result), 2)
  expect_equal(result$value[result$date == as.Date("2026-01-05")], 77)
  expect_equal(result$value[result$date == as.Date("2026-01-06")], 51)
})

test_that(".parse_metric returns empty tibble for empty data", {
  metric_obj <- list(name = "empty_metric", units = "?", data = list())
  result <- traning:::.parse_metric(metric_obj)
  expect_equal(nrow(result), 0)
})

test_that("pivot_health_wide produces one row per date", {
  df <- tibble::tibble(
    date   = as.Date(rep("2026-01-05", 3)),
    metric = c("step_count", "vo2_max", "resting_heart_rate"),
    value  = c(10000, 57, 52),
    source = rep("AW", 3)
  )
  wide <- pivot_health_wide(df)
  expect_equal(nrow(wide), 1)
  expect_true("step_count" %in% names(wide))
  expect_true("vo2_max" %in% names(wide))
})

test_that(".sum_metrics matches inst/metric_taxonomy.json", {
  expected <- c(
    "step_count", "active_energy", "basal_energy_burned", "flights_climbed",
    "apple_exercise_time", "apple_stand_time", "apple_stand_hour",
    "walking_running_distance", "cycling_distance", "mindful_minutes",
    "time_in_daylight", "alcohol_consumption"
  )
  expect_equal(traning:::.sum_metrics, expected)

  taxonomy_path <- system.file("metric_taxonomy.json", package = "traning")
  expect_true(nzchar(taxonomy_path))
  expect_true(file.exists(taxonomy_path))
  taxonomy <- jsonlite::fromJSON(taxonomy_path, simplifyVector = TRUE)
  expect_equal(taxonomy$sum_metrics, expected)
  # The loaded namespace value must match the JSON on disk — this is the
  # guard that replaces the old "must stay in sync" code comment: both
  # this test and test_storage.py::test_sum_metrics_matches_taxonomy_json
  # (Python) assert against the same inst/metric_taxonomy.json.
  expect_equal(traning:::.sum_metrics, taxonomy$sum_metrics)
})

test_that(".aggregate_daily sums step_count and takes min resting HR", {
  df <- tibble::tibble(
    date = as.Date(c(
      "2026-04-01", "2026-04-01", "2026-04-01",
      "2026-04-01"
    )),
    metric = c(
      "step_count", "step_count", "resting_heart_rate",
      "resting_heart_rate"
    ),
    value = c(3000, 7000, 48, 52),
    source = c("kankad", "anandavani", "kankad", "AW")
  )
  result <- traning:::.aggregate_daily(df)
  expect_equal(result$value[result$metric == "step_count"], 10000)
  expect_equal(result$value[result$metric == "resting_heart_rate"], 48)
})

test_that("read_health_export filters Connect and aggregates raw data", {
  raw_json <- list(data = list(metrics = list(
    list(name = "resting_heart_rate", units = "count/min", data = list(
      list(date = "2026-04-01 00:00:00 +0200", qty = 110, source = "Connect"),
      list(date = "2026-04-01 06:30:00 +0200", qty = 50, source = "kankad")
    ))
  )))
  tmp <- tempfile(fileext = ".json")
  jsonlite::write_json(raw_json, tmp, auto_unbox = TRUE)
  result <- suppressMessages(read_health_export(tmp))
  expect_equal(nrow(result), 1)
  expect_equal(result$value, 50)
  expect_equal(result$source, "kankad")
})

# --- Manifest tests ---

test_that(".filter_changed_files detects new files", {
  tmp <- tempfile(fileext = ".json")
  writeLines("{}", tmp)
  manifest <- list() # empty = first run
  result <- traning:::.filter_changed_files(tmp, manifest)
  expect_equal(result, tmp)
})

test_that(".filter_changed_files skips unchanged files", {
  tmp <- tempfile(fileext = ".json")
  writeLines("{}", tmp)
  manifest <- list()
  manifest[[basename(tmp)]] <- list(
    md5 = unname(tools::md5sum(tmp))
  )
  result <- traning:::.filter_changed_files(tmp, manifest)
  expect_length(result, 0)
})

test_that(".filter_changed_files detects modified files", {
  tmp <- tempfile(fileext = ".json")
  writeLines("{}", tmp)
  manifest <- list()
  manifest[[basename(tmp)]] <- list(
    md5 = "0000000000000000000000000000dead"
  )
  result <- traning:::.filter_changed_files(tmp, manifest)
  expect_equal(result, tmp)
})

test_that(".build_manifest_entries captures md5", {
  tmp <- tempfile(fileext = ".json")
  writeLines('{"key": "value"}', tmp)
  entries <- traning:::.build_manifest_entries(tmp)
  expect_true(basename(tmp) %in% names(entries))
  entry <- entries[[basename(tmp)]]
  expect_true(!is.null(entry$md5))
  expect_equal(entry$md5, unname(tools::md5sum(tmp)))
})

test_that(".load_manifest returns empty list for missing file", {
  result <- traning:::.load_manifest("/nonexistent/path/manifest.json")
  expect_equal(result, list())
})

test_that(".save_manifest and .load_manifest roundtrip", {
  tmp <- tempfile(fileext = ".json")
  manifest <- list(
    "file1.json" = list(mtime = 1000, size = 500),
    "file2.json" = list(mtime = 2000, size = 1500)
  )
  traning:::.save_manifest(manifest, tmp)
  loaded <- traning:::.load_manifest(tmp)
  expect_equal(loaded[["file1.json"]]$mtime, 1000)
  expect_equal(loaded[["file1.json"]]$size, 500)
  expect_equal(loaded[["file2.json"]]$mtime, 2000)
  expect_equal(loaded[["file2.json"]]$size, 1500)
})

# --- health_insight_delta tests ---

# Helper: build a health tibble with 7 days of stable data
.make_stable_history <- function(metric, value, n_days = 7,
                                 start = as.Date("2026-04-01")) {
  tibble::tibble(
    date   = start + seq_len(n_days) - 1,
    metric = metric,
    value  = value,
    source = "AW"
  )
}

test_that("health_insight_delta reports HRV change above threshold", {
  before <- .make_stable_history("heart_rate_variability", 60)
  after <- dplyr::bind_rows(
    before,
    tibble::tibble(
      date = as.Date("2026-04-08"),
      metric = "heart_rate_variability", value = 72, source = "AW"
    )
  )
  result <- health_insight_delta(before, after)
  expect_match(result, "HRV")
  expect_match(result, "72")
  expect_match(result, "\\+12")
})

test_that("health_insight_delta ignores HRV change below threshold", {
  before <- .make_stable_history("heart_rate_variability", 60)
  after <- dplyr::bind_rows(
    before,
    tibble::tibble(
      date = as.Date("2026-04-08"),
      metric = "heart_rate_variability", value = 62, source = "AW"
    )
  )
  result <- health_insight_delta(before, after)
  expect_equal(result, "")
})

test_that("health_insight_delta always reports tier 1 metrics", {
  before <- .make_stable_history("vo2_max", 57.0)
  after <- dplyr::bind_rows(
    before,
    tibble::tibble(
      date = as.Date("2026-04-08"),
      metric = "vo2_max", value = 57.5, source = "AW"
    )
  )
  result <- health_insight_delta(before, after)
  expect_match(result, "VO2max")
  expect_match(result, "57.5")
})

test_that("health_insight_delta ignores tier 3 metrics", {
  before <- .make_stable_history("step_count", 10000)
  after <- dplyr::bind_rows(
    before,
    tibble::tibble(
      date = as.Date("2026-04-08"),
      metric = "step_count", value = 15000, source = "AW"
    )
  )
  result <- health_insight_delta(before, after)
  expect_equal(result, "")
})

test_that("health_insight_delta handles empty before (first import)", {
  before <- tibble::tibble(
    date = as.Date(character()), metric = character(),
    value = numeric(), source = character()
  )
  after <- tibble::tibble(
    date   = as.Date("2026-04-08"),
    metric = c("resting_heart_rate", "heart_rate_variability"),
    value  = c(52, 65),
    source = c("AW", "AW")
  )
  result <- health_insight_delta(before, after)
  expect_match(result, "vila")
  expect_match(result, "HRV")
})

test_that("health_insight_delta flags short sleep", {
  before <- .make_stable_history("sleep_totalSleep", 7.0)
  after <- dplyr::bind_rows(
    before,
    tibble::tibble(
      date = as.Date("2026-04-08"),
      metric = "sleep_totalSleep", value = 4.8, source = "AW"
    )
  )
  result <- health_insight_delta(before, after)
  expect_match(result, "kort natt")
})

test_that("health_insight_delta treats unknown metrics as tier 1", {
  before <- tibble::tibble(
    date = as.Date(character()), metric = character(),
    value = numeric(), source = character()
  )
  after <- tibble::tibble(
    date = as.Date("2026-04-08"),
    metric = "some_future_metric", value = 42, source = "AW"
  )
  result <- health_insight_delta(before, after)
  expect_match(result, "some_future_metric")
  expect_match(result, "42")
})

test_that("health_insight_delta returns empty when nothing changed", {
  data <- .make_stable_history("resting_heart_rate", 52)
  result <- health_insight_delta(data, data)
  expect_equal(result, "")
})

test_that("import_health_export with force bypasses manifest", {
  # Isolate TRANING_DATA so .hae_manifest_path() points at a tempdir.
  # Without this the test would write to the production manifest under
  # the developer's real $TRANING_DATA — which is exactly how this
  # test's "test_force.json" entry leaked into prod manifests before.
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)

  raw_json <- list(data = list(metrics = list(
    list(name = "step_count", units = "count", data = list(
      list(date = "2026-04-01 00:00:00 +0200", qty = 5000, source = "AW")
    ))
  )))
  tmp_file <- file.path(tmp_data, "test_force.json")
  jsonlite::write_json(raw_json, tmp_file, auto_unbox = TRUE)
  cache <- tempfile(fileext = ".RData")

  # First import
  result1 <- suppressMessages(
    import_health_export(path = tmp_file, cache_path = cache, verbose = FALSE)
  )
  expect_equal(nrow(result1), 1)

  # Second import with force — should still parse
  result2 <- suppressMessages(
    import_health_export(
      path = tmp_file, cache_path = cache,
      force = TRUE, verbose = FALSE
    )
  )
  expect_equal(nrow(result2), 1)
})

# --- Regression tests for manifest overwrite bug (fixed) -------------------
#
# Before the fix, a single-file run of import_health_export(path = X) would
# load a *fresh* empty manifest at the top, then write {X: md5} to disk —
# wiping every other entry. Receiver flushes call this code path on every
# HAE push, so the production manifest was effectively reset multiple times
# a day, and supposedly-incremental imports kept doing full re-parses of
# 60k+ files. These tests pin the merge-not-overwrite behaviour.

test_that("single-file import preserves entries it didn't touch", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)
  cache <- tempfile(fileext = ".RData")

  # Seed manifest as if a previous full import wrote entries for many files.
  seed <- list(
    "step_count/2024-01-01.json"         = list(md5 = "aaaa"),
    "step_count/2024-01-02.json"         = list(md5 = "bbbb"),
    "resting_heart_rate/2024-01-01.json" = list(md5 = "cccc")
  )
  traning:::.save_manifest(seed)

  raw_json <- list(data = list(metrics = list(
    list(name = "step_count", units = "count", data = list(
      list(date = "2026-04-01 00:00:00 +0200", qty = 5000, source = "AW")
    ))
  )))
  tmp_file <- file.path(tmp_data, "touched.json")
  jsonlite::write_json(raw_json, tmp_file, auto_unbox = TRUE)

  suppressMessages(import_health_export(
    path = tmp_file, cache_path = cache,
    verbose = FALSE
  ))

  after <- traning:::.load_manifest()
  expect_true("step_count/2024-01-01.json" %in% names(after))
  expect_true("step_count/2024-01-02.json" %in% names(after))
  expect_true("resting_heart_rate/2024-01-01.json" %in% names(after))
  expect_true("touched.json" %in% names(after))
  expect_equal(after[["step_count/2024-01-01.json"]]$md5, "aaaa")
})

test_that("forced single-file import also preserves untouched entries", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)
  cache <- tempfile(fileext = ".RData")

  traning:::.save_manifest(list(
    "step_count/2024-01-01.json" = list(md5 = "keep-me")
  ))

  raw_json <- list(data = list(metrics = list(
    list(name = "step_count", units = "count", data = list(
      list(date = "2026-04-01 00:00:00 +0200", qty = 5000, source = "AW")
    ))
  )))
  tmp_file <- file.path(tmp_data, "force_me.json")
  jsonlite::write_json(raw_json, tmp_file, auto_unbox = TRUE)

  suppressMessages(import_health_export(
    path = tmp_file, cache_path = cache,
    force = TRUE, verbose = FALSE
  ))

  after <- traning:::.load_manifest()
  expect_equal(after[["step_count/2024-01-01.json"]]$md5, "keep-me")
  expect_true("force_me.json" %in% names(after))
})

test_that(".filter_changed_files tolerates corrupt manifest entries", {
  tmp <- tempfile(fileext = ".json")
  writeLines("{}", tmp)
  key <- basename(tmp)

  # NULL entry.
  m1 <- setNames(list(NULL), key)
  expect_equal(traning:::.filter_changed_files(tmp, m1), tmp)

  # Wrong type for the entry (e.g. someone wrote a bare string).
  m2 <- setNames(list("not-a-list"), key)
  expect_equal(traning:::.filter_changed_files(tmp, m2), tmp)

  # Entry is a list but $md5 missing.
  m3 <- setNames(list(list(other = "x")), key)
  expect_equal(traning:::.filter_changed_files(tmp, m3), tmp)

  # Entry is a list and $md5 is the wrong type / length.
  m4 <- setNames(list(list(md5 = 42)), key)
  expect_equal(traning:::.filter_changed_files(tmp, m4), tmp)
  m5 <- setNames(list(list(md5 = c("a", "b"))), key)
  expect_equal(traning:::.filter_changed_files(tmp, m5), tmp)

  # $md5 is NA_character_ — earlier the != comparison returned NA which
  # poisoned the result vector. Treat as "new" instead.
  m6 <- setNames(list(list(md5 = NA_character_)), key)
  result <- traning:::.filter_changed_files(tmp, m6)
  expect_equal(result, tmp)
  expect_false(anyNA(result))
})

test_that(".load_manifest tolerates wrong-shape JSON (scalar / unnamed)", {
  tmp <- tempfile(fileext = ".json")
  # Valid JSON but not the named-list shape we expect.
  writeLines("42", tmp)
  expect_warning(
    loaded <- traning:::.load_manifest(tmp),
    "wrong shape"
  )
  expect_equal(loaded, list())

  # Unnamed array.
  writeLines('["a", "b"]', tmp)
  expect_warning(
    loaded <- traning:::.load_manifest(tmp),
    "wrong shape"
  )
  expect_equal(loaded, list())

  # JSON with at least one empty key — also rejected.
  writeLines('{"a": {"md5": "x"}, "": {"md5": "y"}}', tmp)
  expect_warning(
    loaded <- traning:::.load_manifest(tmp),
    "wrong shape"
  )
  expect_equal(loaded, list())

  # Unparseable JSON.
  writeLines("{ not json", tmp)
  expect_warning(
    loaded <- traning:::.load_manifest(tmp),
    "unreadable"
  )
  expect_equal(loaded, list())
})

test_that(".save_manifest writes atomically and survives stale temp files", {
  tmp_dir <- withr::local_tempdir()
  manifest_path <- file.path(tmp_dir, "manifest.json")

  # Seed a valid existing manifest.
  traning:::.save_manifest(list(a = list(md5 = "111")), manifest_path)
  expect_equal(traning:::.load_manifest(manifest_path)[["a"]]$md5, "111")

  # Leave a stale .tmp file as if a previous writer crashed mid-write.
  # The next .save_manifest must still produce a valid file and not pick
  # up the stale temp content as its output.
  writeLines(
    "{ this is not json",
    file.path(tmp_dir, "manifest.json.tmp.9999")
  )
  traning:::.save_manifest(list(a = list(md5 = "222")), manifest_path)
  expect_equal(traning:::.load_manifest(manifest_path)[["a"]]$md5, "222")
})

test_that("read_canonical_file skips an unparseable file with a warning", {
  tmp <- withr::local_tempdir()
  bad <- file.path(tmp, "2026-09-05.json")
  writeLines("{ this was never flushed", bad)

  expect_warning(
    out <- read_canonical_file(bad),
    "Kunde inte l\u00e4sa canonical-fil"
  )
  expect_equal(nrow(out), 0)
  # The warning names the file and carries the parser's own message, so
  # the offending write can be found without re-running the import. The
  # parser's wording is not asserted: "lexical error" is yajl's phrasing
  # and would break the test on a jsonlite that words it differently.
  # What matters is that something from the parser is passed through.
  w <- tryCatch(read_canonical_file(bad), warning = function(w) w)
  msg <- conditionMessage(w)
  expect_match(msg, basename(bad), fixed = TRUE)
  expect_match(msg, "\\(.+\\)")
})

test_that("the basal energy label names the unit that is actually stored", {
  # HAE writes this metric in kilojoules and nothing converts it at
  # import, so the cache holds kJ. A "kcal" label would understate the
  # number by a factor of four for anyone who rendered it.
  expect_equal(unname(traning:::.metric_units[["basal_energy_burned"]]), "kJ")
  # active_energy is stored the same way and carries no label at all,
  # which is the other consistent answer.
  expect_false("active_energy" %in% names(traning:::.metric_units))

  # The canonical documents still carry the unit, which is how the
  # alcohol module gets kilocalories without guessing.
  expect_equal(round(traning:::.energy_to_kcal(4184, "kJ")), 1000)
  expect_equal(traning:::.energy_to_kcal(1000, "kcal"), 1000)
})

test_that("the empty branches keep the documented columns", {
  cols <- c("date", "metric", "value", "source")

  tmp <- withr::local_tempdir()
  bad <- file.path(tmp, "2026-09-05.json")
  writeLines("{ this was never flushed", bad)
  out <- suppressWarnings(read_canonical_file(bad))
  expect_equal(nrow(out), 0)
  expect_equal(names(out), cols)

  # A well-formed document with no samples takes a different branch and
  # must answer the same shape.
  empty_doc <- file.path(tmp, "2026-09-06.json")
  writeLines(
    '{"metric": "vo2_max", "date": "2026-09-06", "units": "ml/kg/min", "samples": []}',
    empty_doc
  )
  out2 <- read_canonical_file(empty_doc)
  expect_equal(nrow(out2), 0)
  expect_equal(names(out2), cols)

  # And so must the parser underneath it, for both the no-samples and
  # the unknown-sleep-format branches.
  expect_equal(names(traning:::.parse_metric(list(
    name = "vo2_max",
    data = list()
  ))), cols)
  expect_warning(sleep <- traning:::.parse_sleep(list(list(qty = 1))))
  expect_equal(names(sleep), cols)

  # Column types survive too, so a bind against real rows cannot coerce.
  expect_s3_class(out$date, "Date")
  expect_type(out$value, "double")
})

test_that("one corrupt canonical file does not abort a whole import", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  canonical <- file.path(tmp_data, "kristian", "health_export", "canonical")
  dir.create(file.path(canonical, "vo2_max"), recursive = TRUE)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)

  writeLines(
    "{ truncated mid-write",
    file.path(canonical, "vo2_max", "2026-09-04.json")
  )
  jsonlite::write_json(
    list(
      metric = "vo2_max", date = "2026-09-05", units = "ml/kg/min",
      samples = list(list(
        qty = 57, source = "AW",
        date = "2026-09-05 06:00:00 +0200"
      ))
    ),
    file.path(canonical, "vo2_max", "2026-09-05.json"),
    auto_unbox = TRUE
  )

  cache <- file.path(tmp_data, "cache", "health_daily.RData")
  suppressWarnings(
    suppressMessages(import_health_export(cache_path = cache, verbose = FALSE))
  )

  health <- load_health_data(cache)
  # The readable day still lands; only the broken file is lost.
  expect_equal(health$value[health$date == as.Date("2026-09-05") &
    health$metric == "vo2_max"], 57)
})

test_that("a canonical day total replaces the cached one whatever its source", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir <- file.path(tmp_data, "kristian", "health_export", "canonical", "step_count")
  dir.create(dir, recursive = TRUE)
  cache <- file.path(tmp_data, "cache", "health_daily.RData")
  day <- as.Date("2026-04-12")
  save_health_data(tibble::tibble(
    date = day + 0:1, metric = "step_count", value = c(0, 8000),
    source = "Apple Watch f\u00f6r Kristian"
  ), cache)
  jsonlite::write_json(
    list(
      metric = "step_count", date = "2026-04-12", units = "count",
      daily_total = 24707,
      samples = list(list(qty = 24707, date = "2026-04-12 12:00:00 +0200", source = "ok\u00e4nd"))
    ),
    file.path(dir, "2026-04-12.json"),
    auto_unbox = TRUE
  )
  # A legacy file for the same day does not outrank the canonical one either.
  legacy <- file.path(tmp_data, "kristian", "health_export", "metrics")
  dir.create(legacy)
  jsonlite::write_json(
    list(data = list(metrics = list(list(
      name = "step_count", units = "count",
      data = list(list(
        qty = 12, date = "2026-04-12 12:00:00 +0200",
        source = "Apple Watch f\u00f6r Kristian"
      ))
    )))),
    file.path(legacy, "old.json"),
    auto_unbox = TRUE
  )

  suppressMessages(import_health_export(cache_path = cache, verbose = FALSE))
  health <- load_health_data(cache)
  expect_equal(health$value[order(health$date)], c(24707, 8000))
})

test_that("one corrupt legacy file does not abort a whole import", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir <- file.path(tmp_data, "kristian", "health_export", "metrics")
  dir.create(dir, recursive = TRUE)
  cache <- file.path(tmp_data, "cache", "health_daily.RData")
  writeLines("{\"data\": {\"metrics\": [", file.path(dir, "a_broken.json"))
  jsonlite::write_json(
    list(data = list(metrics = list(list(
      name = "vo2_max", units = "ml",
      data = list(list(qty = 57, date = "2026-09-05 12:00:00 +0200", source = "kankad"))
    )))),
    file.path(dir, "b_good.json"),
    auto_unbox = TRUE
  )
  expect_warning(
    suppressMessages(import_health_export(cache_path = cache, verbose = FALSE)),
    "a_broken.json"
  )
  expect_equal(load_health_data(cache)$value, 57)
})

test_that("import refreshes manifest when .import_metrics filters out all changes", {
  # Copilot's review caught this: if every candidate file is a metric we
  # skip, files_to_parse goes to length 0, the early-return on "no new
  # data" fires, and the manifest is never updated — so the same files
  # show up as "changed" on every subsequent run.
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  canonical_dir <- file.path(tmp_data, "kristian", "health_export", "canonical")
  dir.create(file.path(canonical_dir, "ignored_metric"), recursive = TRUE)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)
  cache <- file.path(tmp_data, "cache", "health_daily.RData")

  # Pick a metric name that is *not* in .import_metrics so the filter
  # strips it after the manifest check.
  testthat::skip_if(
    "ignored_metric" %in% traning:::.import_metrics,
    "ignored_metric is unexpectedly in .import_metrics"
  )

  f <- file.path(canonical_dir, "ignored_metric", "2024-01-01.json")
  jsonlite::write_json(
    list(
      metric = "ignored_metric", date = "2024-01-01",
      units = "count", samples = list(list(qty = 1))
    ),
    f,
    auto_unbox = TRUE
  )
  expected_md5 <- unname(tools::md5sum(f))

  # No seed manifest → all files are "changed" against the manifest.
  suppressMessages(import_health_export(cache_path = cache, verbose = FALSE))

  manifest <- traning:::.load_manifest()
  key <- "ignored_metric/2024-01-01.json"
  expect_true(key %in% names(manifest),
    info = "filter-emptied run must still record the file in manifest"
  )
  expect_equal(manifest[[key]]$md5, expected_md5)
})

test_that("import recovers when on-disk manifest is corrupt", {
  tmp_data <- withr::local_tempdir()
  withr::local_envvar(TRANING_DATA = tmp_data)
  dir.create(file.path(tmp_data, "cache"), recursive = TRUE)
  cache <- file.path(tmp_data, "cache", "health_daily.RData")

  # Write garbage where the manifest should be.
  writeLines(
    "{ not valid json",
    file.path(tmp_data, "cache", "health_import_manifest.json")
  )

  raw_json <- list(data = list(metrics = list(
    list(name = "step_count", units = "count", data = list(
      list(date = "2026-04-01 00:00:00 +0200", qty = 5000, source = "AW")
    ))
  )))
  tmp_file <- file.path(tmp_data, "f.json")
  jsonlite::write_json(raw_json, tmp_file, auto_unbox = TRUE)

  expect_no_error(
    suppressMessages(suppressWarnings(
      import_health_export(path = tmp_file, cache_path = cache, verbose = FALSE)
    ))
  )

  # After the run the manifest should be valid JSON again with the new entry.
  recovered <- traning:::.load_manifest()
  expect_true("f.json" %in% names(recovered))
})

test_that(".compute_manifest_to_save: full run replaces, single-file merges", {
  # Three temp files; pretend we're considering all of them as candidates.
  a <- tempfile(fileext = ".json")
  writeLines("{}", a)
  b <- tempfile(fileext = ".json")
  writeLines("{}", b)
  c <- tempfile(fileext = ".json")
  writeLines("{}", c)
  existing <- list("old_only.json" = list(md5 = "zzzz"))
  # A pre-existing entry for `a`. The full run should overwrite it with
  # the fresh md5; the single-file run should also overwrite it.
  existing[[basename(a)]] <- list(md5 = "stale")

  # Full run (path = NULL): manifest is replaced entirely. The stale entry
  # for `a` is replaced with its fresh md5; old_only.json disappears.
  res_full <- traning:::.compute_manifest_to_save(
    files = c(a, b, c), path = NULL, existing = existing
  )
  expect_false("old_only.json" %in% names(res_full))
  expect_true(all(c(basename(a), basename(b), basename(c)) %in% names(res_full)))
  expect_equal(res_full[[basename(a)]]$md5, unname(tools::md5sum(a)))

  # Single-file run: existing entries are preserved, only touched ones
  # overwritten. old_only.json must survive; the entry for `a` is
  # refreshed with the new md5.
  res_single <- traning:::.compute_manifest_to_save(
    files = a, path = a, existing = existing
  )
  expect_equal(res_single[["old_only.json"]]$md5, "zzzz")
  expect_equal(res_single[[basename(a)]]$md5, unname(tools::md5sum(a)))

  # Single-file run with a non-list `existing` (corrupt manifest) must
  # not crash — the merge proceeds against an empty base.
  res_corrupt <- traning:::.compute_manifest_to_save(
    files = a, path = a, existing = "this was the JSON content"
  )
  expect_true(basename(a) %in% names(res_corrupt))
})

# --- read_canonical_file daily_total fast-path ------------------------------

test_that("read_canonical_file uses daily_total fast path when present", {
  # Writer (Python storage.py) populates `daily_total` for sum metrics so
  # the reader can skip parsing 1000+ intra-day samples. Reader must
  # honor the precomputed value rather than re-summing the samples.
  tmp <- tempfile(fileext = ".json")
  on.exit(unlink(tmp), add = TRUE)
  jsonlite::write_json(list(
    metric = "step_count",
    date = "2026-04-15",
    units = "count",
    daily_total = 12345,
    # Deliberately mismatched samples — the fast-path should NOT touch
    # these; if it does and re-aggregates, the test would see 999.
    samples = list(
      list(date = "2026-04-15 08:00:00 +0200", qty = 999, source = "AW")
    )
  ), tmp, auto_unbox = TRUE)
  result <- read_canonical_file(tmp)
  expect_equal(nrow(result), 1)
  expect_equal(result$value, 12345)
  expect_equal(result$metric, "step_count")
  expect_equal(result$source, "AW")
})

test_that("read_canonical_file aggregates sum-metric samples when daily_total missing", {
  # Older canonical files (pre-2026-05-11) have no daily_total. The
  # downstream import pipeline collapses (date, metric) with
  # distinct(.keep_all=TRUE), so the reader must hand it a single
  # pre-summed row — otherwise a 1100-sample day collapses to one
  # tiny intra-day reading instead of the true total.
  tmp <- tempfile(fileext = ".json")
  on.exit(unlink(tmp), add = TRUE)
  jsonlite::write_json(list(
    metric = "step_count",
    date = "2026-04-15",
    units = "count",
    samples = list(
      list(date = "2026-04-15 08:00:00 +0200", qty = 7000, source = "AW"),
      list(date = "2026-04-15 17:00:00 +0200", qty = 3000, source = "AW")
    )
  ), tmp, auto_unbox = TRUE)
  result <- read_canonical_file(tmp)
  expect_equal(nrow(result), 1)
  expect_equal(result$metric[[1]], "step_count")
  expect_equal(result$value[[1]], 10000)
})

test_that("read_canonical_file ignores daily_total for non-sum metrics", {
  # The fast-path is gated on metric name. A daily_total field
  # accidentally present for an average-style metric must not be used —
  # summing HRV samples, for instance, would produce nonsense.
  tmp <- tempfile(fileext = ".json")
  on.exit(unlink(tmp), add = TRUE)
  jsonlite::write_json(list(
    metric = "heart_rate_variability",
    date = "2026-04-15",
    units = "ms",
    daily_total = 99999,
    samples = list(
      list(date = "2026-04-15 08:00:00 +0200", qty = 55, source = "AW")
    )
  ), tmp, auto_unbox = TRUE)
  result <- read_canonical_file(tmp)
  expect_false(any(result$value == 99999))
})

# --- Sum metrics delivered under two source names ----------------------------

.overlap_file <- function(samples, metric = "step_count") {
  path <- withr::local_tempfile(fileext = ".json", .local_envir = parent.frame())
  doc <- list(
    metric = metric, date = "2026-04-15", units = "count",
    samples = lapply(samples, function(s) {
      list(date = paste("2026-04-15", s[[1]], "+0200"), source = s[[2]], qty = s[[3]])
    })
  )
  doc$daily_total <- sum(vapply(samples, function(s) s[[3]], numeric(1)))
  jsonlite::write_json(doc, path, auto_unbox = TRUE)
  path
}

test_that("a day delivered in full by two sources is counted once", {
  # One source per minute, the other per second, as in August 2026.
  path <- .overlap_file(list(
    list("08:00:00", "Watch", 100), list("08:01:00", "Watch", 50),
    list("08:00:10", "Watch|Connect", 60), list("08:00:40", "Watch|Connect", 38),
    list("08:01:05", "Watch|Connect", 50)
  ))
  day <- read_canonical_file(path)
  expect_equal(nrow(day), 1)
  expect_equal(day$value, 150)
})

test_that("only the shared minutes are reduced when two sources overlap in part", {
  path <- .overlap_file(list(
    list("08:00:00", "Watch", 100), list("08:01:00", "Watch", 50),
    list("08:01:00", "Phone", 70), list("08:02:00", "Phone", 30)
  ))
  expect_equal(read_canonical_file(path)$value, 100 + 70 + 30)
})

test_that("sources that cover different minutes are all counted", {
  path <- .overlap_file(list(
    list("08:00:00", "Watch", 100), list("08:01:00", "Phone", 50),
    list("08:02:00", "Watch", 25)
  ))
  expect_equal(read_canonical_file(path)$value, 175)
})

test_that("the overlap rule leaves one source and averaged metrics alone", {
  same <- list(list("08:00:00", "Watch", 10), list("08:00:00", "Watch", 10))
  expect_equal(read_canonical_file(.overlap_file(same))$value, 20)

  hrv <- .overlap_file(
    list(list("08:00:00", "Watch", 40), list("08:00:00", "Oura", 60)),
    metric = "heart_rate_variability"
  )
  expect_setequal(read_canonical_file(hrv)$value, c(40, 60))
})

test_that("one record describes a night that several apps reported", {
  rec <- function(source, start, end, hours) {
    list(
      date = "2026-05-13 00:00:00 +0200", source = source, totalSleep = hours,
      sleepStart = paste(start, "+0200"), sleepEnd = paste(end, "+0200")
    )
  }
  night <- function(...) {
    d <- .one_sleep_night(.parse_sleep(list(...)))
    round(stats::setNames(d$value, sub("sleep_", "", d$metric)), 2)
  }
  watch <- rec(
    "Apple\u00a0Watch f\u00f6r Kristian",
    "2026-05-12 23:18:00", "2026-05-13 04:48:00", 5.5
  )
  nap <- rec("AutoSleep", "2026-05-13 09:10:00", "2026-05-13 10:49:00", 0.9)
  whole <- c(totalSleep = 5.5, sleepStart = 23.3, sleepEnd = 4.8)
  expect_identical(night(nap, watch), whole)

  # The watch was put on for the last minutes of the night only.
  late <- rec(watch$source, "2026-05-13 07:28:00", "2026-05-13 07:46:00", 0.3)
  phone <- rec("Sleep Cycle", "2026-05-12 22:15:00", "2026-05-13 07:57:00", 6.4)
  expect_identical(night(late, phone)[["totalSleep"]], 6.4)

  # Both saw the whole night.
  auto <- rec("AutoSleep", "2026-05-12 23:00:00", "2026-05-13 07:30:00", 8.0)
  expect_identical(night(phone, auto)[["totalSleep"]], 8.0)
  expect_identical(night(watch, phone)[["totalSleep"]], 6.4)

  # Delivered before the night was over (2026-12-12): an hour's margin.
  early <- rec("AutoSleep", "2026-05-12 22:58:00", "2026-05-13 05:00:00", 5.8)
  expect_identical(night(early, phone)[["totalSleep"]], 6.4)
  expect_identical(night(early, watch)[["totalSleep"]], 5.8)

  # Without AutoSleep the watch goes before Sleep Cycle.
  full <- rec(watch$source, "2026-05-12 23:18:00", "2026-05-13 07:40:00", 7.5)
  expect_identical(night(phone, full)[["totalSleep"]], 7.5)
})

# Raw segments of one source: list(stage, start, end) with clock times on the
# night to 2026-12-28.
sleep_segments <- function(source, ...) {
  lapply(list(...), function(x) {
    at <- function(t) {
      paste0(if (t > "18") "2026-12-27 " else "2026-12-28 ", t, ":00 +0100")
    }
    hours <- as.numeric(difftime(
      as.POSIXct(at(x[3])), as.POSIXct(at(x[2])),
      units = "hours"
    ))
    list(
      value = x[1], startDate = at(x[2]), endDate = at(x[3]), qty = hours,
      source = source
    )
  })
}
one_night <- function(...) {
  d <- .one_sleep_night(.parse_sleep(c(...)))
  stats::setNames(d$value, sub("sleep_", "", d$metric))
}
auto_1228 <- sleep_segments(
  "AutoSleep",
  c("I sängen", "23:55", "09:46"), c("Sova", "01:15", "04:32"),
  c("Sova", "05:30", "06:17")
)
watch_1228 <- sleep_segments(
  "Apple\u00a0Watch för Kristian",
  c("Kärna", "01:23", "03:23"), c("Djup", "03:23", "03:53"),
  c("REM", "03:53", "04:23"), c("Vaken", "04:23", "07:12")
)

test_that("the night to 2026-12-28 is AutoSleep's, with the watch's stages", {
  out <- one_night(watch_1228, auto_1228)
  # Both blocks count, not the longest one.
  expect_equal(out[["totalSleep"]], 197 / 60 + 47 / 60)
  expect_equal(out[["sleepEnd"]], 6 + 17 / 60)
  expect_equal(out[["inBedStart"]], 23 + 55 / 60)
  expect_equal(out[c("core", "deep", "rem")], c(core = 2, deep = 0.5, rem = 0.5))
  expect_false(anyDuplicated(names(out)) > 0)
})

test_that("a watch that stopped at the first awakening does not give the night", {
  phone <- sleep_segments("Sleep Cycle", c("Kärna", "01:15", "06:00"))
  expect_equal(one_night(watch_1228, phone)[["totalSleep"]], 4.75)
  # Alone it does, and lying awake is not sleep.
  alone <- one_night(watch_1228)
  expect_equal(alone[["totalSleep"]], 3)
  expect_equal(alone[["sleepEnd"]], 4 + 23 / 60)
})

test_that("a night without stages gets no stage rows", {
  expect_false(any(c("core", "deep", "rem") %in% names(one_night(auto_1228))))
})

test_that("time in bed is not sleep when another source measured sleep", {
  phone <- sleep_segments("Sleep Cycle", c("I sängen", "22:00", "09:30"))
  expect_equal(one_night(phone, watch_1228)[["totalSleep"]], 3)
  expect_equal(one_night(phone)[["totalSleep"]], 11.5)
})

test_that("overlapping and repeated segments count once", {
  phone <- sleep_segments(
    "Sleep Cycle",
    c("Sova", "23:00", "05:00"), c("Sova", "23:00", "05:00"),
    c("Sova", "23:30", "06:00")
  )
  expect_equal(one_night(phone)[["totalSleep"]], 7)
})

test_that("sleep outside the source's own time in bed is left out, and so are naps", {
  bed <- sleep_segments("Sleep Cycle", c("I sängen", "19:25", "03:10"))
  sleep <- sleep_segments("Sleep Cycle", c("Sova", "19:30", "03:00"))
  ghosts <- sleep_segments(
    "Sleep Cycle", c("Sova", "18:01", "19:40"), c("Sova", "15:00", "17:40")
  )
  out <- one_night(ghosts, bed, sleep)
  expect_equal(out[["totalSleep"]], 7.5 + 5 / 60)
  expect_equal(out[["sleepStart"]], 19 + 25 / 60)
  expect_equal(out[["sleepEnd"]], 3)
  # The night twice, with a time in bed for each.
  twice <- sleep_segments(
    "Health Sync",
    c("I sängen", "22:38", "06:30"), c("Sova", "22:38", "06:11"),
    c("I sängen", "06:36", "11:47"), c("Sova", "06:36", "11:40")
  )
  expect_equal(one_night(twice)[["totalSleep"]], 7.55)
  # A nap is all there is, and a time in bed that is about something else.
  expect_equal(one_night(ghosts[2])[["totalSleep"]], 2 + 40 / 60)
  other <- sleep_segments("Sleep Cycle", c("I sängen", "05:00", "05:10"))
  expect_equal(one_night(sleep, other)[["totalSleep"]], 7.5)
})

test_that("raw and aggregated sleep in one file are both read", {
  aggregated <- list(list(
    date = "2026-12-28 00:00:00 +0100", source = "AutoSleep", totalSleep = 3.3,
    sleepStart = "2026-12-28 01:15:00 +0100", sleepEnd = "2026-12-28 04:30:00 +0100"
  ))
  expect_equal(one_night(aggregated, auto_1228)[["totalSleep"]], 244 / 60)
  expect_equal(one_night(aggregated, watch_1228)[["totalSleep"]], 3.3)
})

test_that("the import keeps the finished night, whichever file it is in", {
  early <- .parse_sleep(auto_1228[2])
  late <- .parse_sleep(c(auto_1228, watch_1228))
  total <- function(d) d$value[d$metric == "sleep_totalSleep"]
  # The cache holds a night already put together from two sources.
  cache <- .merge_sleep(list(early), .empty_health_long())
  for (files in list(list(early, late), list(late, early), list(late))) {
    out <- .merge_sleep(files, cache)
    expect_equal(total(out), 244 / 60)
    expect_false(anyDuplicated(out$metric) > 0)
    expect_equal(.merge_sleep(list(early), out), out)
  }
})

test_that("raw sleep without in-bed segments parses without warnings", {
  segment <- function(value) {
    list(
      startDate = "2026-05-01 23:00:00 +0200",
      endDate = "2026-05-02 06:00:00 +0200",
      value = value, qty = 7, source = "Watch"
    )
  }
  for (stage in c("K\u00e4rna", "I s\u00e4ngen")) {
    expect_no_warning(out <- .parse_sleep_raw(list(segment(stage))))
    expect_gt(nrow(out), 0)
  }
})

# Sleep Cycle abroad: sleep stamped hours from its own time in bed, so that it
# is dated a day apart. Days of March 2018.
test_that("sleep outside the time in bed counts only when no other sleep overlaps it", {
  seg <- function(value, from, to) {
    at <- function(t) paste0("2018-03-", t, ":00 +0100")
    list(
      value = value, startDate = at(from), endDate = at(to), source = "Sleep Cycle",
      qty = as.numeric(difftime(
        as.POSIXct(at(to)), as.POSIXct(at(from)),
        units = "hours"
      ))
    )
  }
  hours <- function(...) {
    d <- .parse_sleep(list(...))
    d <- d[d$metric == "sleep_totalSleep", ]
    round(stats::setNames(d$value, format(d$date, "%d")), 1)
  }
  bed <- seg("I sängen", "07 16:00", "08 02:30")
  night <- seg("Sova", "07 22:00", "07 23:00")
  other <- seg("Sova", "08 14:30", "08 22:30")
  next_bed <- seg("I sängen", "08 17:30", "09 02:00")

  # The only record of its hours: it is the night, not one more on top.
  expect_equal(hours(bed, night, other, next_bed)[["08"]], 8)
  # A ghost: a copy of the next night, moved, and so overlapping it.
  next_night <- seg("Sova", "08 19:00", "09 01:00")
  expect_equal(hours(bed, night, other, next_bed, next_night)[["08"]], 1)
  # Overlapping only partly is a ghost too.
  expect_equal(hours(bed, night, other, seg("Sova", "08 22:00", "09 01:00"))[["08"]], 1)
  # A duplicate of it counts once.
  expect_equal(hours(bed, night, other, other)[["08"]], 8)
  # Shorter than the night in bed: left out as before.
  long <- seg("Sova", "07 17:00", "08 02:00")
  expect_equal(hours(bed, long, other)[["08"]], 9)
})

test_that("an exception file picks the source of a single night", {
  data <- withr::local_tempdir()
  dir.create(file.path(data, "kristian"))
  withr::local_envvar(TRANING_DATA = data)
  rows <- function(source, hours, date = "2022-10-31") {
    tibble::tibble(
      date = as.Date(date), metric = "sleep_totalSleep", value = hours, source = source
    )
  }
  df <- dplyr::bind_rows(
    rows("kankad ", 2.9), rows("Sleep Cycle", 9.8),
    rows("kankad ", 2.9, "2022-11-01"), rows("Sleep Cycle", 9.8, "2022-11-01")
  )
  chosen <- function() .one_sleep_night(df)$source

  expect_identical(chosen(), c("Sleep Cycle", "Sleep Cycle"))
  file <- file.path(data, "kristian", "sleep_exceptions.csv")
  writeLines(c("night,source,reason", "2022-10-31,kankad,daytime record"), file)
  expect_setequal(chosen(), c("kankad ", "Sleep Cycle"))
  expect_identical(.one_sleep_night(df)$value[.one_sleep_night(df)$date == "2022-10-31"], 2.9)
  # A source the night does not have changes nothing.
  writeLines(c("night,source,reason", "2022-10-31,Oura,x"), file)
  expect_identical(chosen(), c("Sleep Cycle", "Sleep Cycle"))
  # A broken file is said aloud and ignored.
  writeLines("natt;kalla", file)
  expect_warning(out <- chosen(), "sleep_exceptions")
  expect_identical(out, c("Sleep Cycle", "Sleep Cycle"))
})

# The choice for a night is made among all candidates: the same files give the
# same night whether they are imported at once, one by one or in another order.
.night_sample <- function(source, hours, end, date = "2026-12-12") {
  list(
    date = paste(date, "00:00:00 +0100"), source = source, totalSleep = hours,
    sleepStart = paste(date, "00:00:00 +0100"), sleepEnd = paste(date, end, "+0100")
  )
}
.night_segment <- function(source, from, to, date = "2026-12-12") {
  at <- paste0(date, " ", c(from, to), ":00 +0100")
  list(
    value = "Sova", source = source, startDate = at[1], endDate = at[2],
    qty = as.numeric(difftime(as.POSIXct(at[2]), as.POSIXct(at[1]), units = "hours"))
  )
}
# Import `files` (name -> samples) batch by batch into an empty data dir, and
# return the night's sleep. `force`: read everything at the end.
.imported_sleep <- function(files, batches, force = FALSE) {
  data <- withr::local_tempdir()
  metrics <- file.path(data, "kristian", "health_export", "metrics")
  dir.create(metrics, recursive = TRUE)
  dir.create(file.path(data, "cache"))
  withr::local_envvar(TRANING_DATA = data)
  for (batch in batches) {
    for (name in batch) {
      jsonlite::write_json(
        list(data = list(metrics = list(list(
          name = "sleep_analysis", units = "hr", data = files[[name]]
        )))),
        file.path(metrics, paste0(name, ".json")),
        auto_unbox = TRUE, digits = NA
      )
    }
    out <- suppressMessages(import_health_export(verbose = FALSE))
  }
  if (force) {
    out <- suppressMessages(import_health_export(force = TRUE, verbose = FALSE))
  }
  out <- out[grepl("^sleep_", out$metric), c("date", "metric", "value", "source")]
  as.data.frame(out[order(out$date, out$metric), ])
}
.sleep_total <- function(x) x$value[x$metric == "sleep_totalSleep"]

test_that("the longest of several aggregates in one file is the night", {
  grown <- list(a = list(
    .night_sample("AutoSleep", 5, "05:00:00"), .night_sample("AutoSleep", 8, "08:00:00")
  ))
  expect_identical(.sleep_total(.imported_sleep(grown, list("a"))), 8)
  grown$a <- rev(grown$a)
  expect_identical(.sleep_total(.imported_sleep(grown, list("a"))), 8)
})

# Sleep Cycle's aggregate can end with its time in bed, its segments with sleep.
test_that("of two equally long records the one that ends first counts", {
  both <- list(a = list(
    .night_sample("Sleep Cycle", 6, "08:15:00"),
    .night_segment("Sleep Cycle", "01:00", "07:00")
  ))
  end <- function(x) x$value[x$metric == "sleep_sleepEnd"]
  expect_identical(end(.imported_sleep(both, list("a"))), 7)
  both$a <- rev(both$a)
  expect_identical(end(.imported_sleep(both, list("a"))), 7)
})

test_that("the night does not depend on how or in which order files arrive", {
  three <- list(
    a = list(.night_sample("AutoSleep", 5, "05:00:00")),
    b = list(.night_sample("kankad", 7, "07:00:00")),
    c = list(.night_sample("Sleep Cycle", 8, "08:00:00")),
    d = list(.night_sample("AutoSleep", 6, "06:00:00"))
  )
  mixed <- list(
    a = list(.night_sample("AutoSleep", 3, "03:00:00"), .night_sample("kankad", 6.5, "07:00:00")),
    b = list(
      .night_segment("AutoSleep", "00:00", "04:00"), .night_segment("AutoSleep", "05:00", "07:00")
    ),
    c = list(.night_sample("AutoSleep", 5, "05:30:00"), .night_sample("AutoSleep", 4, "04:30:00")),
    d = list(.night_sample("Sleep Cycle", 8, "08:00:00"))
  )
  # A file delivered again with more in it replaces its earlier self.
  orders <- list(
    at_once = list(c("a", "b", "c", "d")),
    one_by_one = list("a", "b", "c", "d"),
    reversed = list("d", "c", "b", "a"),
    in_pairs = list(c("b", "d"), c("a", "c")),
    again = list("a", "b", "c", "d", "a")
  )
  for (files in list(three, mixed)) {
    forced <- .imported_sleep(files, list(names(files)), force = TRUE)
    for (order in names(orders)) {
      expect_identical(
        .imported_sleep(files, orders[[order]]), forced,
        label = paste("imported", order)
      )
    }
  }
  # The watch: AutoSleep ended more than an hour before Sleep Cycle.
  expect_identical(.sleep_total(.imported_sleep(three, list(c("a", "b", "c"), "d"))), 7)
})

test_that("a night that shrank in its file is chosen as a forced import would", {
  data <- withr::local_tempdir()
  metrics <- file.path(data, "kristian", "health_export", "metrics")
  dir.create(metrics, recursive = TRUE)
  dir.create(file.path(data, "cache"))
  withr::local_envvar(TRANING_DATA = data)
  put <- function(hours) {
    jsonlite::write_json(
      list(data = list(metrics = list(list(
        name = "sleep_analysis", units = "hr",
        data = list(.night_sample("AutoSleep", hours, "08:00:00"))
      )))),
      file.path(metrics, "a.json"),
      auto_unbox = TRUE
    )
    .sleep_total(suppressMessages(import_health_export(verbose = FALSE)))
  }
  put(8)
  expect_identical(put(6), 6)
})

# Nor on how the samples are spread over files: the receiver stores raw sleep
# one night to a file, so what a rule looks for can be in a neighbour's.
.march <- function(value, from, to, source = "Sleep Cycle") {
  at <- paste0("2018-03-", c(from, to), ":00 +0100")
  list(
    value = value, source = source, startDate = at[1], endDate = at[2],
    qty = as.numeric(difftime(as.POSIXct(at[2]), as.POSIXct(at[1]), units = "hours"))
  )
}
# The receiver's night (storage.py, _sleep_night).
.receiver_night <- function(s) {
  if (!is.null(s$totalSleep)) {
    return(substr(s$date, 1, 10))
  }
  evening <- substr(s$startDate, 12, 13) >= "18"
  day <- substr(if (evening) s$startDate else s$endDate, 1, 10)
  as.character(as.Date(day) + evening)
}

test_that("the same samples give the same nights however they are filed", {
  bed <- .march("I s\u00e4ngen", "07 16:00", "08 02:30")
  night <- .march("Sova", "07 22:00", "07 23:00")
  lone <- .march("Sova", "08 14:30", "08 22:30")
  next_bed <- .march("I s\u00e4ngen", "08 17:30", "09 02:00")
  aggregate <- list(
    date = "2018-03-09 00:00:00 +0100", source = "AutoSleep", totalSleep = 3,
    sleepStart = "2018-03-09 00:00:00 +0100", sleepEnd = "2018-03-09 03:00:00 +0100"
  )
  forms <- list(
    lone_block = list(bed, night, lone, next_bed),
    ghost = list(bed, night, lone, next_bed, .march("Sova", "08 19:00", "09 01:00")),
    moved_over_night = list(bed, night, lone, next_bed, .march("Sova", "08 17:45", "08 23:00")),
    duplicate = list(bed, night, night, lone, lone, next_bed),
    partial_overlap = list(
      bed, night, .march("Sova", "07 22:30", "08 01:00"), lone,
      .march("Sova", "08 21:00", "09 01:30"), next_bed
    ),
    raw_and_aggregated = list(
      bed, night, lone, next_bed, .march("Sova", "08 19:00", "09 01:00"), aggregate,
      .march("K\u00e4rna", "09 00:00", "09 05:00", "kankad")
    )
  )
  set.seed(1)
  for (form in names(forms)) {
    x <- forms[[form]]
    by_night <- split(x, vapply(x, .receiver_night, ""))
    names(by_night) <- paste0("n", names(by_night))
    scattered <- split(x, c("c", "a", "b")[sample(rep_len(1:3, length(x)))])
    singles <- stats::setNames(lapply(x, list), sprintf("s%02d", seq_along(x)))
    whole <- .imported_sleep(list(all = x), list("all"), force = TRUE)
    for (split_name in c("by_night", "scattered", "singles")) {
      files <- get(split_name)
      orders <- list(
        at_once = list(names(files)), one_by_one = as.list(names(files)),
        reversed = as.list(rev(names(files)))
      )
      for (order in names(orders)) {
        expect_identical(
          .imported_sleep(files, orders[[order]]), whole,
          label = paste(form, split_name, order)
        )
      }
    }
  }
})

test_that("a segment taken out of a file is taken out of its neighbours' nights", {
  data <- withr::local_tempdir()
  metrics <- file.path(data, "kristian", "health_export", "metrics")
  dir.create(metrics, recursive = TRUE)
  withr::local_envvar(TRANING_DATA = data)
  put <- function(name, ...) {
    jsonlite::write_json(
      list(data = list(metrics = list(list(name = "sleep_analysis", data = list(...))))),
      file.path(metrics, paste0(name, ".json")),
      auto_unbox = TRUE, digits = NA
    )
  }
  night_08 <- function() {
    d <- suppressMessages(import_health_export(verbose = FALSE))
    d$value[d$metric == "sleep_totalSleep" & d$date == as.Date("2018-03-08")]
  }
  put(
    "a", .march("I s\u00e4ngen", "07 16:00", "08 02:30"), .march("Sova", "07 22:00", "07 23:00"),
    .march("Sova", "08 14:30", "08 22:30"), .march("I s\u00e4ngen", "08 17:30", "09 02:00")
  )
  # A ghost in the next night's file overlaps the block, then goes.
  put("b", .march("Sova", "08 19:00", "09 01:00"))
  expect_identical(night_08(), 1)
  put("b", .march("Sova", "09 00:00", "09 01:00"))
  expect_identical(night_08(), 8)
})

# Time in bed with no sleep measured has the time in bed as its total.
.bed_segment <- function(source, from = "22:00", to = "07:00") {
  at <- paste0(c("2026-12-11 ", "2026-12-12 "), c(from, to), ":00 +0100")
  list(
    value = "I s\u00e4ngen", source = source, startDate = at[1], endDate = at[2],
    qty = as.numeric(difftime(as.POSIXct(at[2]), as.POSIXct(at[1]), units = "hours"))
  )
}

test_that("measured sleep counts before a longer time in bed", {
  # As Sleep Cycle aggregates an unstaged night: no asleep, a total of its own.
  measured <- c(.night_sample("Sleep Cycle", 6.8, "06:30:00"), list(inBed = 8.4))
  same <- list(a = list(.bed_segment("Sleep Cycle")), b = list(measured))
  other <- list(a = list(.bed_segment("AutoSleep")), b = list(measured))
  for (files in list(same, other)) {
    one <- list(x = c(files$a, files$b))
    for (out in list(
      .imported_sleep(one, list("x")),
      .imported_sleep(files, list(c("a", "b"))),
      .imported_sleep(files, list("a", "b")),
      .imported_sleep(files, list("b", "a"))
    )) {
      expect_identical(.sleep_total(out), 6.8)
      expect_identical(unique(out$source), "Sleep Cycle")
    }
  }
  # With nothing measured, the time in bed is all there is.
  expect_identical(.sleep_total(.imported_sleep(same["a"], list("a"))), 9)
})
