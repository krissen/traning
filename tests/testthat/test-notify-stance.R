# Invariant matrix for the shared state line (docs/dev/notify-stance.md):
# status x quality x TSB band x CTL trend x day type.

go_cue <- "bra läge|tävling|[Ff]orm på topp|skarpare"
hold_cue <- paste0(
  "Gul|Röd|[Vv]ila eller|överväg vila|lugnt imorgon|avvakta|",
  "kan inte bedömas"
)
leak <- "\\bpartial\\b|\\bminimal\\b|\\bfull\\b|\\bNA\\b|CTL|TSB"

test_that(".day_stance: go only on a rested Grön rest day", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA), tsb = c(20, 0, -10, -30, NA),
    rest_day = c(TRUE, FALSE), stringsAsFactors = FALSE
  )
  g$stance <- mapply(.day_stance, g$status, g$tsb, g$rest_day)
  expect_true(all(g$stance %in% c("gasa", "håll", "lugnt", "okänt")))
  go <- g[g$stance == "gasa", ]
  expect_equal(nrow(go), 1)
  expect_equal(c(go$status, go$tsb, go$rest_day), c("Grön", "20", "TRUE"))
  expect_true(all(g$stance[g$status %in% "Röd" | g$tsb %in% -30] == "lugnt"))
})

test_that("no state line mixes hold-back and go-hard cues or leaks jargon", {
  g <- expand.grid(
    status = c("Grön", "Gul", "Röd", NA),
    quality = c("full", "partial", "minimal", NA),
    tsb = c(20, 0, -10, -30, NA), ctl_rising = c(TRUE, FALSE),
    rest_day = c(TRUE, FALSE), stringsAsFactors = FALSE
  )
  for (i in seq_len(nrow(g))) {
    x <- g[i, ]
    local_mocked_bindings(.day_load = function(...) {
      list(tsb = x$tsb, ctl_rising = x$ctl_rising)
    })
    txt <- .day_state_line(NULL, NULL, as.Date("2026-05-08"),
      readiness = list(status = x$status, score = 43, kvalitet = x$quality),
      rest_day = x$rest_day
    ) %||% ""
    cell <- paste(c(unlist(x), txt), collapse = " | ")
    go <- grepl(go_cue, txt)
    expect_false(go && grepl(hold_cue, txt), info = cell)
    expect_false(grepl(leak, txt), info = cell)
    if (x$status %in% c("Gul", "Röd")) expect_false(go, info = cell)
    if (!x$rest_day) expect_false(go, info = cell)
  }
})

test_that("the Z2 line never urges hard work", {
  expect_no_match(.line_z2_trap(0.4), go_cue)
})
