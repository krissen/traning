#!/usr/bin/env Rscript
# Length and wording defects per notification type in notifications.jsonl
# (or the file written by replay.R). Read-only.
#
#   Rscript scripts/analysis/notify_stance/measure.R [log.jsonl] [from-date]
#
# Default path: $TRANING_DATA/logs/notifications.jsonl.
#
# Length table: characters per non-empty message, counted as the phone does
# (UTF-16 units, so an emoji is two), and how many are over the limit.
# Language table: messages per trigger that match
#   streck     an em dash, or a spaced en dash
#   procent    a percent sign glued to its number
#   punkt      a decimal point
#   enum       an internal quality grade or R missing value
#   jargong    load abbreviations, "vs", "baseline", "7d", home-made terms
#   logg       log lines and English status words leaked into the text
#   dubbelt    two spaces in a row
#   sarskrivning  "idag", "imorgon" and the like written as one word
# Stance table:
#   konflikt   a hold-back cue AND a go-hard cue in the same message
#   motsag     a recovery claim beside Gul/Röd, or "låg belastning" beside
#              "mycket träning i går" (before 2026-12-28 "hög akut volym")

args <- commandArgs(trailingOnly = TRUE)
path <- if (length(args) > 0) {
  args[1]
} else {
  file.path(Sys.getenv("TRANING_DATA"), "logs", "notifications.jsonl")
}
limit <- 255L
log <- jsonlite::stream_in(file(path), verbose = FALSE)
log <- log[!is.na(log$message) & nzchar(log$message), ]
if (length(args) > 1) log <- log[log$ts >= args[2], ]

size <- vapply(log$message, function(x) {
  p <- utf8ToInt(enc2utf8(x))
  length(p) + sum(p > 0xFFFF)
}, numeric(1), USE.NAMES = FALSE)

cat("Fil:", path, "\n")
cat("Period:", min(log$ts), "till", max(log$ts), "\n")
cat("Gräns:", limit, "\n\n")
len <- do.call(rbind, lapply(
  c(split(size, log$trigger), list(TOTALT = size)),
  function(x) {
    data.frame(
      n = length(x), median = stats::median(x),
      p90 = unname(round(stats::quantile(x, 0.9))), max = max(x),
      over = sum(x > limit), andel = sprintf("%.0f %%", 100 * mean(x > limit))
    )
  }
))
print(len)

has <- function(p) grepl(p, log$message, perl = TRUE)
lang <- data.frame(
  streck = has("\u2014|\\s\u2013\\s"),
  procent = has("\\d%"),
  punkt = has("\\d\\.\\d"),
  enum = has("\\bpartial\\b|\\bminimal\\b|\\bNA\\b|\\bNULL\\b|\\bNaN\\b"),
  jargong = has(paste0(
    "\\b(CTL|TSB|ACWR|TRIMP|ATL)\\b|\\bvs\\b|baseline|\\b7d\\b|SD \u00b1|\u21d2|",
    "Mellanzon-andel|Alternativt:|race-specifik|Race-pace"
  )),
  logg = has("INFO|WARNING|Committed|Done |fetched|failed|MISSLYCKADES|Traceback"),
  dubbelt = has("  "),
  sarskrivning = has("\\b(?i:idag|imorgon|imorron|igår|ikväll|imorse|inatt)\\b"),
  konflikt = has(paste0(
    "\\bGul\\b|\\bRöd\\b|[Vv]ila eller|överväg vila|ta det lugnt|",
    "[Ll]ugn(t|are) i ?morgon|planera lugnare|återhämtningssignal|",
    "koll på återhämtning"
  )) & has("bra läge för|[Ff]orm på topp|tävling\\b|skarpare|bra fönster"),
  motsag = (has("bra återhämtning") & has("\\bGul\\b|\\bRöd\\b")) |
    (has("låg belastning") & has("hög akut volym|mycket träning i går"))
)
cat("\n")
tab <- stats::aggregate(lang, list(trigger = log$trigger), sum)
total <- data.frame(trigger = "TOTALT", t(colSums(lang)))
print(rbind(tab, total), row.names = FALSE)

both <- which(lang$konflikt)
if (length(both) > 0) {
  cat("\nKonfliktnotiser:\n")
  cat(paste(log$ts[both], log$trigger[both], log$message[both], sep = "  "), sep = "\n")
}
