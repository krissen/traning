# Sport filtering for sport-agnostic reports.
#
# Replaces the hard-coded ``str_detect(sport, "running")`` filters that
# used to be scattered across report and metric functions.  Callers pass
# a ``sport`` argument; this resolves it to a vector of bucket names and
# filters ``summaries`` accordingly.

# Swedish display labels for the most common sport buckets, used in
# user-facing prose (push notifications, headers).  Falls back to a
# generic "Aktivitet" when an unmapped value is passed.
.SPORT_LABELS_SV <- list(
  "running" = "Löpning",
  "cycling" = "Cykling",
  "walking" = "Gång",
  "swimming" = "Simning",
  "paddelsporter" = "Paddling",
  "rodd" = "Rodd",
  "skridskosporter" = "Skridsko",
  "snosporter" = "Snösport",
  "utforsakning" = "Utförsåkning",
  "strength" = "Styrketräning",
  "karntraning" = "Kärnträning",
  "yoga" = "Yoga",
  "sinne_&_kropp" = "Sinne & kropp",
  "badminton" = "Badminton",
  "bordtennis" = "Bordtennis",
  "tennis" = "Tennis",
  "fotboll" = "Fotboll",
  "hockey" = "Hockey",
  "fitness-spel" = "Konditionsspel",
  "bagskytte" = "Bågskytte",
  "ovrigt" = "Aktivitet",
  "endurance" = "Konditionspass",
  "ballsport" = "Bollsport",
  "wintersport" = "Vintersport",
  "gym" = "Gymträning"
)

#' Swedish display label for a sport bucket
#'
#' Used in user-facing prose like push notifications.
#' @keywords internal
.sport_label_sv <- function(sport) {
  if (is.null(sport) || length(sport) == 0) {
    return("Aktivitet")
  }
  if (length(sport) > 1) {
    return("Aktivitet")
  }
  # NA / blank → generic label. Without this guard the title-case
  # fallback returns "NANA" (paste0(NA, NA)), which the alternative-
  # training line then renders as a whole sentence.
  if (is.na(sport) || !nzchar(sport)) {
    return("Aktivitet")
  }
  s_lower <- tolower(sport)
  # "all"/"any" are sentinels — treat them case-insensitively so
  # "All"/"ANY" don't slip through as literal sport names.
  if (s_lower %in% c("all", "any")) {
    return("Aktivitet")
  }
  label <- .SPORT_LABELS_SV[[s_lower]]
  if (!is.null(label)) {
    return(label)
  }
  # Fallback: capitalize first letter of the raw value
  paste0(toupper(substr(s_lower, 1, 1)), substr(s_lower, 2, nchar(s_lower)))
}

#' Swedish display label for a sport bucket (exported)
#'
#' Public wrapper around \code{.sport_label_sv()}. Useful for UI code
#' (Shiny, plot labelling) that needs a localised label without
#' reaching into non-exported internals.
#'
#' Behaviour summary:
#' \itemize{
#'   \item Known sports return their Swedish name ("running" →
#'     "Löpning", "cycling" → "Cykling", etc.).
#'   \item Curated buckets return their bucket label
#'     ("endurance" → "Konditionspass", "gym" → "Gymträning",
#'     "ballsport" → "Bollsport", "wintersport" → "Vintersport").
#'   \item Unknown sports fall back to a title-cased version of the
#'     raw value ("yoga" → "Yoga").
#'   \item \code{NULL}, \code{character(0)}, vectors of length > 1,
#'     and the \code{"all"}/\code{"any"} sentinels (case-insensitive)
#'     return the generic "Aktivitet".
#' }
#'
#' @param sport Character scalar, vector, or NULL. See behaviour
#'   summary above.
#' @return Character scalar.
#' @export
sport_label <- function(sport) {
  .sport_label_sv(sport)
}

#' Member sports of a curated bucket
#'
#' Returns the canonical sport-column values that belong to a given
#' curated bucket (\code{"endurance"}, \code{"ballsport"},
#' \code{"wintersport"}, \code{"gym"}).
#'
#' Accepts (case-insensitive):
#' \itemize{
#'   \item Curated bucket names — returns the bucket's member sports.
#'   \item Direct sport names — returns the sport itself
#'     (\code{"running"} → \code{"running"}).
#'   \item Swedish aliases — resolves to the canonical English value
#'     (\code{"cykling"} → \code{"cycling"}, \code{"löpning"} →
#'     \code{"running"}; full mapping in \code{.SPORT_ALIASES}).
#'   \item \code{"all"} / \code{"any"} / \code{NULL} — returns
#'     \code{NULL} (no member list; callers should treat as "no bucket
#'     scoping").
#' }
#'
#' Provided so UI code (Shiny pages, prompt builders) doesn't have to
#' reach into the non-exported \code{.SPORT_BUCKETS} list.
#'
#' @param bucket Character scalar — bucket name, sport name, Swedish
#'   alias, or "all".
#' @return Character vector of canonical sport values, or \code{NULL}
#'   for \code{"all"} / \code{NULL}.
#' @export
sport_bucket_members <- function(bucket) {
  if (is.null(bucket) || length(bucket) == 0) {
    return(NULL)
  }
  if (length(bucket) > 1) {
    stop(
      "sport_bucket_members() takes a single bucket name; got length ",
      length(bucket)
    )
  }
  b <- tolower(bucket)
  # "all"/"any" are sentinels — match case-insensitively so "All"/"ANY"
  # also resolve to NULL (no bucket scoping) rather than a literal
  # sport name.
  if (b %in% c("all", "any")) {
    return(NULL)
  }
  if (!is.null(.SPORT_BUCKETS[[b]])) {
    return(.SPORT_BUCKETS[[b]])
  }
  if (!is.null(.SPORT_ALIASES[[b]])) {
    return(.SPORT_ALIASES[[b]])
  }
  b
}

#' Filter a summaries data frame by sport bucket
#'
#' Public wrapper around \code{.filter_sport()}. Same matching rules
#' (direct sport names, Swedish aliases, curated buckets, special
#' values \code{NULL}/\code{"all"}/\code{"any"}). Provided so callers
#' outside the package — most notably the Shiny dashboard — don't have
#' to reach into internal triple-colon helpers.
#'
#' @inheritParams .filter_sport
#' @return Filtered data frame.
#' @export
filter_sport <- function(summaries, sport = "running") {
  .filter_sport(summaries, sport)
}

#' Names of the curated sport buckets exposed via \code{sport=}
#'
#' Returns the names users can pass to disable sport filtering or to
#' aggregate across several sports (\code{"endurance"},
#' \code{"ballsport"}, \code{"gym"}, \code{"wintersport"},
#' \code{"all"}). The Shiny dropdown and any other UI surface should
#' build their bucket lists from this helper rather than hard-coding
#' the names, so they don't drift away from \code{.SPORT_BUCKETS}.
#'
#' @return Character vector.
#' @export
sport_bucket_names <- function() {
  c(names(.SPORT_BUCKETS), "all")
}

# Curated sport buckets — group several raw sport values under one label.
#
# Membership criteria for `endurance`: continuous aerobic load, mean HR
# is a usable intensity proxy, and the session produces a distance.
# Paddling and rowing qualify; intermittent modalities (ball sports,
# strength, yoga) and downhill/snow sports do not. "skridskosporter"
# stays in `wintersport` because HealthKit's "Skating Sports" mixes
# long-distance skating with figure skating and inline skating, and the
# sessions can't be told apart from the name alone.
.SPORT_BUCKETS <- list(
  endurance = c(
    "running", "cycling", "walking", "swimming",
    "paddelsporter", "rodd"
  ),
  # "paddelsporter" is NOT padel — HealthKit's `paddleSports` covers
  # canoeing, kayaking, outrigger and stand-up paddling, so it never
  # belonged in the racket/ball bucket.
  ballsport = c(
    "badminton", "bordtennis", "fotboll", "tennis",
    "hockey", "fitness-spel"
  ),
  wintersport = c("skridskosporter", "snosporter", "utforsakning"),
  gym = c("strength", "karntraning", "yoga", "sinne_&_kropp", "ovrigt")
)

# Swedish → canonical English aliases for the sport-column values.
.SPORT_ALIASES <- list(
  "löpning" = "running",
  "lopning" = "running",
  "cykling" = "cycling",
  "cykel" = "cycling",
  "gång" = "walking",
  "gang" = "walking",
  "promenad" = "walking",
  "simning" = "swimming",
  "styrka" = "strength",
  "styrketräning" = "strength",
  # Canonical values stay as the HAE slugs (they are persisted in the
  # RData cache); the aliases only make natural search words work from
  # the CLI and the Shiny selector.
  "paddling" = "paddelsporter",
  "paddel" = "paddelsporter",
  "kajak" = "paddelsporter",
  "kanot" = "paddelsporter",
  "skridsko" = "skridskosporter",
  "vandring" = "walking"
)

#' Resolve a sport argument to a vector of raw sport-column values
#'
#' Handles direct sport names, Swedish aliases, curated buckets
#' (\code{"endurance"}, \code{"ballsport"}, \code{"gym"},
#' \code{"wintersport"}), the special values \code{"all"}/\code{"any"}/
#' \code{NULL} (no filter), and vectors mixing any of the above.
#'
#' @param sport Character scalar or vector, or NULL.
#' @return Character vector of raw sport values, or \code{NULL} for "all".
#' @keywords internal
.resolve_sport_bucket <- function(sport) {
  if (is.null(sport)) {
    return(NULL)
  }
  if (length(sport) == 0) {
    return(NULL)
  }
  if (length(sport) == 1 && (identical(sport, "all") ||
    identical(sport, "any"))) {
    return(NULL)
  }

  out <- character(0)
  for (s in sport) {
    if (is.null(s) || is.na(s) || !nzchar(s)) next
    s_lower <- tolower(s)
    if (s_lower %in% c("all", "any")) {
      return(NULL)
    }
    if (!is.null(.SPORT_BUCKETS[[s_lower]])) {
      out <- c(out, .SPORT_BUCKETS[[s_lower]])
    } else if (!is.null(.SPORT_ALIASES[[s_lower]])) {
      out <- c(out, .SPORT_ALIASES[[s_lower]])
    } else {
      out <- c(out, s_lower)
    }
  }
  unique(out)
}

#' Filter a summaries data frame by sport bucket
#'
#' Centralised replacement for inline \code{stringr::str_detect(sport,
#' "running")}.  When \code{sport} is \code{NULL} or \code{"all"}, returns
#' summaries unchanged.
#'
#' Each bucket is matched as a literal substring (via
#' \code{stringr::fixed()}), so values like \code{"trail running"} or
#' \code{"running (treadmill)"} still match \code{"running"} without
#' interpreting parentheses or other regex metacharacters.
#'
#' @param summaries Data frame with a \code{sport} column.
#' @param sport Character (scalar or vector) — see
#'   \code{\link{.resolve_sport_bucket}}.
#' @return Filtered data frame.
#' @keywords internal
.filter_sport <- function(summaries, sport = "running") {
  matches <- .sport_match_mask(summaries, sport)
  if (all(matches)) {
    return(summaries)
  }
  if (!any(matches)) {
    return(summaries[0, , drop = FALSE])
  }
  dplyr::filter(summaries, matches)
}

#' Logical mask telling which rows of \code{summaries} match \code{sport}
#'
#' Same matching rules as \code{.filter_sport()} but returns a logical
#' vector aligned to \code{summaries} so callers that need positional
#' alignment (e.g. \code{compute_decoupling()} indexing into
#' \code{myruns[[i]]}) can keep their indices.
#'
#' Treats \code{NULL}, \code{character(0)}, \code{"all"} and \code{"any"}
#' as "match everything", and an explicit-but-unrecognised sport input
#' (e.g. \code{""}, \code{NA_character_}) as "match nothing" — never as
#' silent pass-through.
#'
#' @param summaries Data frame with a \code{sport} column.
#' @param sport Character (scalar or vector), or NULL.
#' @return Logical vector with \code{length(.) == nrow(summaries)}.
#' @keywords internal
.sport_match_mask <- function(summaries, sport = "running") {
  n <- nrow(summaries)
  buckets <- .resolve_sport_bucket(sport)
  if (is.null(buckets)) {
    return(rep(TRUE, n))
  }
  if (length(buckets) == 0) {
    return(rep(FALSE, n))
  }
  if (!"sport" %in% names(summaries)) {
    return(rep(FALSE, n))
  }
  matches <- Reduce(`|`, lapply(buckets, function(b) {
    stringr::str_detect(summaries$sport, stringr::fixed(b))
  }))
  # str_detect returns NA when the input is NA, which propagates into
  # all()/any() and causes "missing value where TRUE/FALSE needed" in
  # callers like .filter_sport(). Treat NA sport values as no match.
  matches[is.na(matches)] <- FALSE
  matches
}

# Swedish display labels for the curated bucket *values* exported by
# sport_bucket_names(). Any new bucket added to .SPORT_BUCKETS
# in R/sport_filter.R that we haven't given a Swedish name yet falls
# back to a capitalised version of the bucket name itself.
.bucket_labels_sv <- list(
  ballsport   = "Bollsport",
  gym         = "Gymträning",
  wintersport = "Vintersport",
  all         = "Alla sporter"
)

# Short forms used in the endurance parenthetical. A member without a
# short form falls back to its Swedish label, so extending
# .SPORT_BUCKETS$endurance widens the label instead of quietly making
# it lie (which is what "löp+cyk+gång+sim" did once paddling and
# rowing joined the bucket).
.sport_short_sv <- list(
  running       = "löp",
  cycling       = "cyk",
  walking       = "gång",
  swimming      = "sim",
  paddelsporter = "paddel",
  rodd          = "rodd"
)

.endurance_label <- function() {
  members <- sport_bucket_members("endurance")
  short <- vapply(members, function(m) {
    s <- .sport_short_sv[[m]]
    if (is.null(s)) tolower(sport_label(m)) else s
  }, character(1))
  paste0("Konditionspass (", paste(short, collapse = "+"), ")")
}

# Build the "Sammansatta" choices from the package's bucket helper so
# the selector stays in sync with .SPORT_BUCKETS automatically.
.composite_choices <- function() {
  vals <- sport_bucket_names()
  labels <- vapply(vals, function(v) {
    if (identical(v, "endurance")) {
      return(.endurance_label())
    }
    lab <- .bucket_labels_sv[[v]]
    if (is.null(lab)) tools::toTitleCase(v) else lab
  }, character(1))
  out <- vals
  names(out) <- labels
  out
}

# Choices of the sport selector, shared by tRanat and the dashboard.
.sport_choices <- function() {
  list(
    "Direkta sporter" = c(
      "Löpning"       = "running",
      "Cykling"       = "cycling",
      "Gång"          = "walking",
      "Simning"       = "swimming",
      "Paddling"      = "paddelsporter",
      "Styrketräning" = "strength",
      "Bordtennis"    = "bordtennis",
      "Badminton"     = "badminton",
      "Övrigt"        = "ovrigt"
    ),
    "Sammansatta" = .composite_choices()
  )
}
