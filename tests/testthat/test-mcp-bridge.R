# Tests for inst/mcp_bridge.R — the R-side MCP bridge

# Helper: run mcp_bridge.R and parse JSON output
#
# The bridge defaults to library(traning) (the INSTALLED package) for
# production speed (see inst/mcp_bridge.R:.load_traning()). Tests must
# instead exercise the CURRENT branch's source — an installed package on
# the test machine could be stale relative to the checkout under test —
# so every subprocess spawned here forces TRANING_BRIDGE_LOADER=load_all.
run_bridge <- function(func, args = "{}", plot = FALSE) {
  bridge <- file.path(testthat::test_path("..", ".."), "inst", "mcp_bridge.R")
  cmd_args <- c(bridge, paste0("--func=", func), paste0("--args=", shQuote(args)))
  if (plot) cmd_args <- c(cmd_args, "--plot")
  result <- system2("Rscript",
    args = cmd_args, stdout = TRUE, stderr = NULL,
    env = "TRANING_BRIDGE_LOADER=load_all"
  )
  jsonlite::fromJSON(paste(result, collapse = "\n"), simplifyVector = FALSE)
}

# --- Function whitelist ---

test_that("unknown function returns error", {
  out <- suppressWarnings(run_bridge("nonexistent_function"))
  expect_equal(out$type, "error")
  expect_match(out$message, "Unknown")
})

test_that("NULL function returns error", {
  bridge <- file.path(testthat::test_path("..", ".."), "inst", "mcp_bridge.R")
  result <- suppressWarnings(
    system2("Rscript",
      args = c(bridge, paste0("--args=", shQuote("{}"))),
      stdout = TRUE, stderr = NULL,
      env = "TRANING_BRIDGE_LOADER=load_all"
    )
  )
  out <- jsonlite::fromJSON(paste(result, collapse = "\n"), simplifyVector = FALSE)
  expect_equal(out$type, "error")
})

test_that("everything computed from the recordings has them loaded", {
  # The zone and decoupling loaders read myruns; without the "m" dependency
  # the bridge hands them NULL.
  env <- new.env()
  sys.source(
    file.path(testthat::test_path("..", ".."), "inst", "mcp_bridge_shared.R"), env
  )
  deps <- unlist(env$func_registry)
  from_runs <- deps[grepl("[zd]", deps)]
  expect_gt(length(from_runs), 0)
  expect_equal(from_runs[!grepl("m", from_runs)], from_runs[0])
})

# --- Data mode ---

test_that("report_monthstatus returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_monthstatus", '{"n":2}')
  expect_equal(out$type, "data")
  expect_true(out$rows >= 0)
  expect_true(is.list(out$data))
})

test_that("report_yearstop returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_yearstop", '{"n":3}')
  expect_equal(out$type, "data")
  expect_true(out$rows > 0)
})

test_that("report_readiness returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_readiness", '{"n":3}')
  expect_equal(out$type, "data")
  expect_true(out$rows > 0)
  # Check expected columns
  first_row <- out$data[[1]]
  expect_true("Datum" %in% names(first_row))
  expect_true("Beredskap" %in% names(first_row))
  expect_true("Status" %in% names(first_row))
})

test_that("report_ef returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_ef", '{"n":5}')
  expect_equal(out$type, "data")
  expect_true(out$rows > 0)
})

test_that("report_datesum with from/to returns filtered data, not an error", {
  # Regression: report_datesum takes do_datesum_from/do_datesum_to, so the
  # generic from/to that the date handler stashes must be dropped before
  # dispatch — otherwise the call errors with "unused arguments (from=..)".
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_datesum", '{"from":"2024-01-01","to":"2024-06-30"}')
  expect_equal(out$type, "data")
})

# --- Dispatch-table unification (PR 7): one representative function per
# dep bucket, exercising the single generic `traning_data` bundle build
# in build_call_args() rather than per-function data-injection blocks.

test_that("report_metric (h bucket) returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_metric", '{"metric":"resting_hr","n":5}')
  expect_equal(out$type, "data")
})

test_that("report_hr_zones (smgz bucket) returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_hr_zones", '{"n":3}')
  expect_equal(out$type, "data")
  expect_true(out$rows >= 0)
})

test_that("report_decoupling (smgd bucket) returns data JSON", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_decoupling", '{"n":5}')
  expect_equal(out$type, "data")
  expect_true(out$rows >= 0)
})

# --- Date range filtering ---

test_that("from/to date filtering works", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_monthtop", '{"from":"2024-01-01","to":"2025-01-01","n":3}')
  expect_equal(out$type, "data")
  expect_true(out$rows <= 3)
})

# --- Plot mode ---

test_that("plot mode returns plot JSON with path", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("fetch.plot.ef", '{"from":"2025-01-01"}', plot = TRUE)
  expect_equal(out$type, "plot")
  expect_true(nchar(out$path) > 0)
  expect_match(out$path, "\\.png$")
})

test_that("plot mode with health data works", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("fetch.plot.sleep", "{}", plot = TRUE)
  expect_equal(out$type, "plot")
  expect_true(nchar(out$path) > 0)
  expect_match(out$path, "\\.png$")
})

test_that("plot_path argument writes to caller-owned path", {
  # The Python MCP bridge passes --plot_path so the PNG survives the R
  # subprocess exit. Without this, tempfile() lives under R's per-process
  # tempdir and is wiped on quit, racing the Python reader.
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  target_dir <- tempfile("vayu_plot_path_test_")
  # Register cleanup before the expect_* calls so a failed expectation
  # doesn't leave the probe PNG on disk.
  on.exit(unlink(target_dir, recursive = TRUE), add = TRUE)
  target <- file.path(target_dir, "probe.png")
  bridge <- file.path(testthat::test_path("..", ".."), "inst", "mcp_bridge.R")
  result <- system2("Rscript",
    args = c(
      bridge,
      "--func=fetch.plot.ef",
      paste0("--args=", shQuote('{"from":"2025-01-01"}')),
      "--plot",
      paste0("--plot_path=", target)
    ),
    stdout = TRUE, stderr = NULL,
    env = "TRANING_BRIDGE_LOADER=load_all"
  )
  out <- jsonlite::fromJSON(paste(result, collapse = "\n"),
    simplifyVector = FALSE
  )
  expect_equal(out$type, "plot")
  expect_equal(out$path, target)
  expect_true(file.exists(target))
  expect_gt(file.info(target)$size, 1000) # sanity: real PNG, not stub
})

# --- Args passing ---

test_that("empty args object is valid", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  out <- run_bridge("report_monthstatus")
  expect_equal(out$type, "data")
})

test_that("invalid JSON args handled gracefully", {
  bridge <- file.path(testthat::test_path("..", ".."), "inst", "mcp_bridge.R")
  rc <- system2("Rscript",
    args = c(
      bridge, "--func=report_monthstatus",
      "--args=not-json"
    ),
    stdout = FALSE, stderr = NULL,
    env = "TRANING_BRIDGE_LOADER=load_all"
  )
  # Should exit non-zero
  expect_true(rc != 0)
})

# --- sport= forwarding regression tests ---

test_that("sport= reaches sport-aware report functions", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  # Use report_monthtop with a sport that does not exist in the cache —
  # the bridge must forward the value so the result has zero rows.
  # If the sport_funcs whitelist or arg-mapping ever drops sport, the
  # call would silently return running monthly tops instead.
  out <- run_bridge(
    "report_monthtop",
    '{"n":3,"sport":"__no_such_sport__"}'
  )
  expect_equal(out$type, "data")
  expect_equal(out$rows, 0)
})

test_that("sport='all' yields different output than sport='running'", {
  skip_if(Sys.getenv("TRANING_DATA") == "", "TRANING_DATA not set")
  run_only <- run_bridge("report_yearstop", '{"n":2,"sport":"running"}')
  all_sports <- run_bridge("report_yearstop", '{"n":2,"sport":"all"}')
  expect_equal(run_only$type, "data")
  expect_equal(all_sports$type, "data")
  # We don't compare numeric totals (the bridge unboxes them as JSON
  # strings depending on column type). It's enough that the two
  # responses differ — that proves sport= reaches the R function.
  expect_false(identical(run_only$data, all_sports$data))
})
