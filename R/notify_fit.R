# R/notify_fit.R
#
# The length budget of a push notification. A text is put together from whole
# sentences, each with a priority and one or more wordings, longest first.
# When they do not all fit, the least important ones are left out; nothing is
# ever cut. Order per notification type: docs/dev/notify-stance.md.

# The phone showed exactly the first 255 characters of a longer body
# (observed 2026-12-28; no vendor documentation states this figure). The
# Python side keeps the same number in server/notify.py.
.NOTIFY_MAX_CHARS <- 255L

# Length in UTF-16 units, so that an emoji counts as two.
.notify_length <- function(x) {
  p <- utf8ToInt(enc2utf8(x))
  length(p) + sum(p > 0xFFFF)
}

# One sentence of a notification: its priority (1 is kept longest) and its
# wordings. NULL, NA and "" are no wording; a part without any is NULL.
.part <- function(priority, ...) {
  text <- as.character(c(...))
  text <- text[!is.na(text) & nzchar(text)]
  if (length(text) > 0) list(priority = priority, text = text)
}

# Take the parts by priority, each in its longest wording that still fits, and
# join them in the order they were given.
.fit_notification <- function(parts, limit = .NOTIFY_MAX_CHARS) {
  parts <- Filter(Negate(is.null), parts)
  chosen <- rep(NA_character_, length(parts))
  used <- -1
  for (i in order(vapply(parts, `[[`, numeric(1), "priority"))) {
    for (text in parts[[i]]$text) {
      size <- used + 1 + .notify_length(text)
      if (size <= limit) {
        chosen[i] <- text
        used <- size
        break
      }
    }
  }
  paste(chosen[!is.na(chosen)], collapse = " ")
}
