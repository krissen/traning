#!/usr/bin/env Rscript
# Count three wording defects per notification type in notifications.jsonl.
#
#   Rscript scripts/analysis/notify_stance/measure.R [path/to/notifications.jsonl]
#
# Default path: $TRANING_DATA/logs/notifications.jsonl. Read-only.
# Columns (number of non-empty messages per trigger that match):
#   n         non-empty messages
#   konflikt  a hold-back cue AND a go-hard cue in the same message
#   enum      an internal quality grade or R missing value in the text
#   motsag    a recovery claim beside Gul/Röd, or "låg belastning" beside
#             "hög akut volym"
#   ctl, tsb, acwr, trimp  unexplained load jargon

args <- commandArgs(trailingOnly = TRUE)
path <- if (length(args) > 0) {
  args[1]
} else {
  file.path(Sys.getenv("TRANING_DATA"), "logs", "notifications.jsonl")
}
log <- jsonlite::stream_in(file(path), verbose = FALSE)
log <- log[!is.na(log$message) & nzchar(log$message), ]

patterns <- list(
  lugn = paste0(
    "\\bGul\\b|\\bRöd\\b|[Vv]ila eller|överväg vila|ta det lugnt|",
    "[Ll]ugn(t|are) i ?morgon|planera lugnare|återhämtningssignal|",
    "koll på återhämtning"
  ),
  gasa = "bra läge för|[Ff]orm på topp|tävling\\b|skarpare|bra fönster",
  enum = "\\bpartial\\b|\\bminimal\\b|\\bfull\\b|\\bNA\\b|\\bNULL\\b|\\bNaN\\b",
  ctl = "\\bCTL\\b",
  tsb = "\\bTSB\\b",
  acwr = "\\bACWR\\b",
  trimp = "\\bTRIMP\\b|\\bATL\\b"
)
hit <- as.data.frame(lapply(patterns, grepl, x = log$message, perl = TRUE))
hit$konflikt <- hit$lugn & hit$gasa
has <- function(p) grepl(p, log$message, perl = TRUE)
hit$motsag <- (has("bra återhämtning") & has("\\bGul\\b|\\bRöd\\b")) |
  (has("låg belastning") & has("hög akut volym"))
hit$n <- TRUE
cols <- c(
  "n", "konflikt", "motsag", "gasa", "enum", "ctl", "tsb", "acwr", "trimp"
)

cat("Fil:", path, "\n")
cat("Period:", min(log$ts), "till", max(log$ts), "\n\n")
tab <- stats::aggregate(hit[cols], list(trigger = log$trigger), sum)
total <- data.frame(trigger = "TOTALT", t(colSums(hit[cols])))
print(rbind(tab, total), row.names = FALSE)

cat("\nKonfliktnotiser:\n")
for (i in which(hit$konflikt)) {
  cat(log$ts[i], log$trigger[i], log$message[i], sep = "  ")
  cat("\n")
}
