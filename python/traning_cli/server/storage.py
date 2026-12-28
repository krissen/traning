"""Save incoming HAE health data with content-level deduplication.

Incoming pushes are canonicalized into per-metric-per-day files under
canonical/{metric}/{YYYY-MM-DD}.json.  All known samples for a given
(metric, date) are merged and deduplicated on the full sample content,
with multiplicity preserved (see ``_merge_samples``).
"""

import json
import logging
import re
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

from ..fsutil import atomic_write
from ..garmin.utils import get_data_dir
from ..git_utils import git_commit_paths
from ..health.utils import (
    health_canonical_dir,
    health_metrics_dir,
    health_workouts_dir,
)
from ..metric_taxonomy import load_sum_metrics

log = logging.getLogger(__name__)


# Metrics whose intra-day samples sum to a meaningful daily total
# (steps walked, calories burned, distance covered, etc.). Reading
# these out of 1100+ raw samples per day is wasteful when callers only
# want the day's total; canonical files for these metrics carry a
# `daily_total` field so the R reader can take a fast path.
#
# Single source of truth shared with the R side
# (R/health_export.R::.sum_metrics) is inst/metric_taxonomy.json.
_SUM_METRICS = load_sum_metrics()

# Metric names and sample dates come from the request body and end up in
# file paths, so nothing else is let through.
_METRIC_NAME_RE = re.compile(r"[a-z0-9_]+")
_DATE_RE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")


def _sample_date(sample: dict) -> str | None:
    """Return the sample's ``YYYY-MM-DD``, or None if it has none."""
    date_str = str(sample.get("date", sample.get("startDate", "")))[:10]
    return date_str if _DATE_RE.fullmatch(date_str) else None


def _daily_total(samples: list[dict]) -> float | None:
    """Sum the `qty` values across samples. None if no numeric qty seen."""
    total = 0.0
    found = False
    for s in samples:
        qty = s.get("qty")
        if isinstance(qty, (int, float)):
            total += qty
            found = True
    return total if found else None


# --- Canonical deduplication ------------------------------------------------


def _sample_key(sample: dict) -> str:
    """Return a dedup key for a legacy (sleep_analysis) HAE sample.

    Sleep segments are keyed on (full_timestamp, stage_value, source).
    A night is a chain of non-overlapping segments, so a timestamp plus
    a stage identifies one of them; the remaining fields (durations HAE
    recomputes between exports) would only make identical segments look
    distinct.  Canonical metrics use ``_canonical_sample_key`` instead —
    they can and do carry several samples for the same second.
    """
    ts = sample.get("date", sample.get("startDate", ""))
    src = sample.get("source", "")
    stage = sample.get("value", "")  # sleep stage name, empty for others
    return f"{ts}|{stage}|{src}"


def _canonical_sample_key(sample: dict) -> str:
    """Return a dedup key for a single canonical HAE sample.

    The key is the whole sample, canonicalized: every field, keys sorted
    so that HAE's varying key order cannot make one sample look like two.

    Keying on (timestamp, source) alone — what this did until 2026-09-06
    — silently dropped samples that share a second.  DrinkControl writes
    one dietary_energy sample per drink and stamps a whole logging
    session with the same second: three drinks logged at 23:50:53
    collapsed to one, taking two thirds of the evening's alcohol with
    them.  Any per-event metric can do this: the timestamp is when the
    event was logged, and a whole evening entered in one sitting shares a
    second.

    Two genuinely identical samples in one push (the same beer logged
    twice in the same second, seen 2026-08-28) are indistinguishable by
    content, so multiplicity rather than the key carries them; see
    ``_merge_samples``.
    """
    return json.dumps(sample, sort_keys=True, ensure_ascii=False, default=str)


def _merge_samples(existing: list[dict], incoming: list[dict]) -> tuple[list[dict], int]:
    """Merge incoming samples into existing ones, preserving multiplicity.

    Deduplication is by *count* per content key, not by presence: a key
    seen twice in one push yields two samples, while pushing that same
    payload again adds nothing.  Idempotence therefore survives without
    forcing identical-but-distinct samples to collapse into one.

    Counts never shrink.  A push covering a window is not authoritative
    about what it omits, and canonical files are append-only for the
    same reason: a short push must not delete a longer one's history.

    Returns (merged, n_added).
    """
    existing_counts = Counter(_canonical_sample_key(s) for s in existing)
    merged = list(existing)
    seen: Counter[str] = Counter()
    n_added = 0
    for s in incoming:
        key = _canonical_sample_key(s)
        seen[key] += 1
        if seen[key] > existing_counts[key]:
            merged.append(s)
            n_added += 1
    return merged, n_added


# Timestamp shape HAE writes: "2026-09-05 18:44:35 +0200".  Group 1 is
# the minute bucket, group 2 the seconds.
_TS_RE = re.compile(r"^(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}):(\d{2})")

# Fields a per-sample export carries and a minute aggregate does not.
_DETAIL_FIELDS = ("foodType", "start", "end")


def _has_detail(sample: dict) -> bool:
    return any(sample.get(f) is not None for f in _DETAIL_FIELDS)


def _suspected_aggregates(samples: list[dict]) -> list[tuple[str, str]]:
    """Find buckets where a minute aggregate looks to sit beside detail.

    HAE's push automation aggregates by minute: one sample per minute
    bucket, stamped at :00 and carrying none of the per-sample fields.
    A manual per-sample fetch of the same day returns the events
    individually at their real seconds.  When both reach the canonical
    file the day is counted twice — 2026-09-05 held a 6-unit aggregate
    at 18:44:00 beside the 6-unit detail at 18:44:35.

    This reports and never removes.  An earlier version of this branch
    deleted the suspected aggregate when its qty equalled the sum of its
    same-minute peers, and that was wrong: arithmetic does not identify
    an aggregate.  A real sample stamped at :00 whose companions happen
    to sum to its value is the same shape, DrinkControl produces exactly
    that shape, and the deletion also removed samples that had been on
    disk for weeks.  An over-counted evening is a number the reader can
    question; a deleted drink cannot be restored by re-pushing, because
    the same rule would delete it again.  Removing a day's samples is
    now an explicit operator action instead; see
    ``canonicalize_paths(replace_source_days=True)``.

    A bucket is reported when, for one source and one minute, exactly
    one sample is stamped at :00, it carries none of ``_DETAIL_FIELDS``,
    and at least one sample later in the same minute carries one.

    Returns (source, minute) pairs.
    """
    buckets: dict[tuple[str, str], list[int]] = defaultdict(list)
    for i, s in enumerate(samples):
        ts = str(s.get("date", s.get("startDate", "")))
        m = _TS_RE.match(ts)
        if m:
            buckets[(str(s.get("source", "")), m.group(1))].append(i)

    found: list[tuple[str, str]] = []
    for (source, minute), idx in buckets.items():
        bare_zeros = []
        detailed_peers = 0
        for i in idx:
            m = _TS_RE.match(str(samples[i].get("date", samples[i].get("startDate", ""))))
            if m is None:
                continue
            sec = m.group(2)
            if sec == "00":
                bare_zeros.append(i)
            elif _has_detail(samples[i]):
                detailed_peers += 1
        if len(bare_zeros) == 1 and detailed_peers and not _has_detail(samples[bare_zeros[0]]):
            found.append((source, minute))
    return found


def canonicalize_metric(
    metric_name: str,
    units: str,
    samples: list[dict],
    data_dir: Path,
    replace_source_days: bool = False,
    failed: list[str] | None = None,
) -> list[Path]:
    """Merge incoming samples into per-day canonical files.

    The merge is append-only: a day's sample count never shrinks, since
    a push covers a window and says nothing about what it omits.

    ``replace_source_days`` overrides that for the (metric, date, source)
    combinations the incoming samples cover: existing samples from those
    sources are discarded and replaced by the incoming ones, while other
    sources keep theirs. It is off by default and is meant to be set by
    an operator who knows the incoming data is authoritative — a manual
    per-sample fetch of days the automation had already delivered as
    aggregates. It is a decision, not an inference.

    A day that cannot be read or written is logged, appended to ``failed``
    and skipped.

    Returns list of canonical file paths that were created or updated.
    """
    canonical_dir = health_canonical_dir(data_dir) / metric_name
    canonical_dir.mkdir(parents=True, exist_ok=True)

    # Group incoming samples by date
    by_date: dict[str, list[dict]] = defaultdict(list)
    for s in samples:
        if date_str := _sample_date(s):
            by_date[date_str].append(s)

    changed: list[Path] = []
    for date_str, new_samples in by_date.items():
        # One unreadable or unwritable day must not take the others with it.
        try:
            canonical_path = canonical_dir / f"{date_str}.json"

            # Load existing canonical samples
            existing_samples: list[dict] = []
            if canonical_path.exists():
                with open(canonical_path, encoding="utf-8") as f:
                    doc = json.load(f)
                existing_samples = doc.get("samples", [])

            if replace_source_days:
                sources = {str(s.get("source", "")) for s in new_samples}
                kept = [s for s in existing_samples if str(s.get("source", "")) not in sources]
                merged = kept + list(new_samples)
                n_added = len(new_samples)
                n_replaced = len(existing_samples) - len(kept)
                if n_replaced or not existing_samples:
                    log.info(
                        "  %s %s: ersätter %d sample från %s med %d",
                        metric_name,
                        date_str,
                        n_replaced,
                        ", ".join(sorted(sources)),
                        len(new_samples),
                    )
            else:
                merged, n_added = _merge_samples(existing_samples, new_samples)

            if merged == existing_samples:
                continue  # nothing on disk would change

            # Reported on a write, so a suspected double is named when it
            # appears rather than on every push for the rest of the day.
            for source, minute in _suspected_aggregates(merged):
                log.warning(
                    "%s %s: bart sample vid %s:00 (%s) ligger i samma minut "
                    "som samples med per-sample-fält. Sannolikt ett "
                    "minutaggregat ovanpå detaljdata — dygnet kan vara "
                    "dubbelräknat. Inget raderas; kör "
                    "'traning import canonical --replace-source-days' med en "
                    "per-sample-hämtning för att ersätta dygnet.",
                    metric_name,
                    date_str,
                    minute,
                    source,
                )
            log.debug("  %s %s: +%d nya, %d totalt", metric_name, date_str, n_added, len(merged))

            doc = {
                "metric": metric_name,
                "date": date_str,
                "units": units,
                "samples": merged,
            }
            if metric_name in _SUM_METRICS:
                total = _daily_total(merged)
                if total is not None:
                    doc["daily_total"] = total
            atomic_write(canonical_path, json.dumps(doc, ensure_ascii=False))

            changed.append(canonical_path)
        except Exception:
            log.exception("%s %s: kunde inte sparas", metric_name, date_str)
            if failed is not None:
                failed.append(f"{metric_name} {date_str}")

    return changed


# --- Legacy metric merge (sleep_analysis) -----------------------------------


def _parse_legacy_filename(path: Path, metric_name: str) -> tuple[str, str] | None:
    """Extract (first, last) date from a legacy metric filename.

    Filenames look like ``{metric}_{first}_{last}.json``. Returns None if
    the name does not match (e.g., a TCP-backfill file with a suffix).
    """
    stem = path.stem
    prefix = f"{metric_name}_"
    if not stem.startswith(prefix):
        return None
    rest = stem[len(prefix) :]
    parts = rest.rsplit("_", 1)
    if len(parts) != 2:
        return None
    first, last = parts[0], parts[1]
    if len(first) != 10 or len(last) != 10:
        return None
    return first, last


def _sleep_hours(sample: dict) -> float:
    """Length of a sleep sample: a night's total, or one segment's."""
    hours = sample.get("totalSleep", sample.get("qty"))
    return hours if isinstance(hours, (int, float)) else 0.0


def _save_legacy_metric(
    metric_name: str,
    units: str,
    samples: list[dict],
    metrics_dir: Path,
) -> list[Path]:
    """Merge incoming samples for a legacy metric (e.g., sleep_analysis).

    HAE pushes vary in window size and date range. To prevent shrinking
    pushes from overwriting larger prior files (which corrupted today's
    sleep data), this:

    1. Computes the new push's date range.
    2. Reads samples from any existing legacy files whose filename-encoded
       range overlaps the new push range.
    3. Dedupes existing + new samples via ``_sample_key``. Of two with the
       same key the longer is kept: a night delivered while it is going on
       has the same key as the finished one.
    4. Writes the merged set to a single file named after the merged range.
    5. Removes the now-superseded overlapping files.

    Non-overlapping files are left untouched.
    """
    dates = [d for s in samples if (d := _sample_date(s))]
    if not dates:
        return []
    push_first, push_last = min(dates), max(dates)

    overlapping: list[tuple[Path, str, str]] = []
    for f in metrics_dir.glob(f"{metric_name}_*.json"):
        rng = _parse_legacy_filename(f, metric_name)
        if rng is None:
            continue  # skip files like sleep_analysis_tcp_*.json
        f_first, f_last = rng
        if f_first <= push_last and f_last >= push_first:
            overlapping.append((f, f_first, f_last))

    existing_samples: list[dict] = []
    unreadable: set[Path] = set()
    for f, _, _ in overlapping:
        try:
            with open(f) as fp:
                doc = json.load(fp)
            for m in doc.get("data", {}).get("metrics", []):
                if m.get("name") == metric_name:
                    existing_samples.extend(m.get("data", []))
                    break
        except (ValueError, OSError) as e:
            log.warning("Kunde inte läsa befintlig %s: %s", f, e)
            unreadable.add(f)

    by_key: dict[str, dict] = {}
    n_added = 0
    for i, s in enumerate(existing_samples + samples):
        key = _sample_key(s)
        if key not in by_key or _sleep_hours(s) > _sleep_hours(by_key[key]):
            by_key[key] = s
            n_added += i >= len(existing_samples)
    merged = list(by_key.values())

    if not merged:
        return []

    merged_dates = [d for s in merged if (d := _sample_date(s))]
    new_first, new_last = min(merged_dates), max(merged_dates)
    new_path = metrics_dir / f"{metric_name}_{new_first}_{new_last}.json"

    output = {"data": {"metrics": [{"name": metric_name, "units": units, "data": merged}]}}
    atomic_write(new_path, json.dumps(output, ensure_ascii=False))

    # Remove superseded overlapping files (skip the one we just wrote)
    # An unreadable file was not merged in, so it is not superseded.
    for f, _, _ in overlapping:
        if f not in unreadable and f.resolve() != new_path.resolve() and f.exists():
            f.unlink()

    log.info(
        "  %s: %d new + %d existing → %d total (legacy, range %s..%s, consolidated %d file(s))",
        metric_name,
        n_added,
        len(existing_samples),
        len(merged),
        new_first,
        new_last,
        len(overlapping),
    )
    return [new_path]


# --- Public API -------------------------------------------------------------


def _metric_is_writable(metric: object) -> bool:
    """Whether ``save_health_push`` would write this metric group.

    A group needs a plain name (``a-z``, ``0-9``, ``_``) and a non-empty
    list of dict samples. The
    sample shape is checked rather than assumed truthy: every consumer
    downstream calls ``.get()`` on each element, so a group whose data
    is a string, a number or a list of strings would raise halfway
    through a push and take the metrics after it with it. Rejecting it
    here costs one group and names it in the log.
    """
    if not isinstance(metric, dict):
        return False
    name = metric.get("name")
    if not isinstance(name, str) or not _METRIC_NAME_RE.fullmatch(name):
        return False
    data = metric.get("data")
    if not isinstance(data, list) or not data:
        return False
    return all(isinstance(s, dict) for s in data)


def save_health_push(
    payload: dict, data_dir: Path | None = None, replace_source_days: bool = False
) -> tuple[int, list[Path]]:
    """Save HAE JSON payload via canonical deduplication.

    1. Canonicalize each metric into per-day files under canonical/.
    2. Track changed files for downstream import.

    ``replace_source_days`` is passed through to ``canonicalize_metric``;
    see there. The receiver sets it only when the push URL carries
    ``?authoritative=day``, which an operator puts on an automation whose
    window is whole past days; an ordinary push is not authoritative
    about days it did not intend to correct. Legacy metrics (sleep_analysis) ignore it: their files span
    midnight and are merged by date range rather than per day.

    Returns (n_metrics, changed_files).
    """
    if data_dir is None:
        data_dir = get_data_dir()

    data = payload.get("data", {})
    metrics = data.get("metrics", [])

    if not metrics:
        return 0, []

    n_written = 0
    n_received = len(metrics)
    skipped: list[str] = []
    all_changed: list[Path] = []
    error: Exception | None = None

    # Sleep segments span midnight — per-day canonical files would break
    # the R sleep parser which needs to see whole nights together.
    _LEGACY_METRICS = {"sleep_analysis"}

    metrics_dir = health_metrics_dir(data_dir)
    metrics_dir.mkdir(parents=True, exist_ok=True)

    for m in metrics:
        if not _metric_is_writable(m):
            if isinstance(m, dict):
                label = str(m.get("name") or "(namnlös)")
                keys = ",".join(sorted(str(k) for k in m))
            else:
                label = "(namnlös)"
                keys = type(m).__name__
            skipped.append(label)
            log.warning(
                "Hoppar över metrikgrupp utan namn eller giltiga samples: %s (nycklar: %s)",
                label,
                keys,
            )
            continue
        name = m.get("name")
        samples = m.get("data", [])
        units = m.get("units", "")

        failed_days: list[str] = []
        try:
            if name in _LEGACY_METRICS:
                changed = _save_legacy_metric(name, units, samples, metrics_dir)
            else:
                changed = canonicalize_metric(
                    name,
                    units,
                    samples,
                    data_dir,
                    replace_source_days=replace_source_days,
                    failed=failed_days,
                )
                log.info(
                    "  %s: %d samples, %d canonical files updated",
                    name,
                    len(samples),
                    len(changed),
                )
        except Exception as e:
            log.exception("%s: kunde inte sparas", name)
            skipped.append(str(name))
            error = e
            continue

        all_changed.extend(changed)
        skipped.extend(failed_days)
        if failed_days and not changed:
            error = OSError(f"kunde inte spara {', '.join(failed_days)}")
            continue
        n_written += 1

    # Nothing at all got through: let the caller answer with an error.
    if error is not None and not n_written:
        raise error

    if skipped:
        log.warning(
            "Sparade %d av %d metrikgrupper; hoppade över %d: %s",
            n_written,
            n_received,
            len(skipped),
            ", ".join(skipped),
        )

    return n_written, all_changed


def _read_hae_payload(path: Path) -> dict | None:
    """Load a HAE metric export file, normalized to push payload shape.

    Accepts both the receiver's ``{"data": {"metrics": [...]}}`` envelope
    and the bare ``{"metrics": [...]}`` some exports use. Returns None
    for anything that is not a readable HAE metric file.
    """
    try:
        with open(path) as f:
            raw = json.load(f)
    except (json.JSONDecodeError, OSError, UnicodeDecodeError) as e:
        log.warning("Kunde inte läsa %s: %s", path, e)
        return None
    if not isinstance(raw, dict):
        return None
    metrics = raw.get("data", {}).get("metrics") if isinstance(raw.get("data"), dict) else None
    if metrics is None:
        metrics = raw.get("metrics")
    if not isinstance(metrics, list) or not metrics:
        return None
    return {"data": {"metrics": metrics}}


def plan_replacements(payload: dict, data_dir: Path) -> list[tuple[str, str, str, int, int]]:
    """What ``replace_source_days`` would displace, without writing.

    Returns (metric, date, source, n_existing, n_incoming) per
    combination that already has samples on disk from the same source.
    Combinations that would only add are left out: nothing is replaced
    there.

    Accurate only because the caller passes the payload it is about to
    write, folded across every input file. Computing it per file would
    model each file against the original state and so miss one input
    displacing another.
    """
    plan: list[tuple[str, str, str, int, int]] = []
    canonical_base = health_canonical_dir(data_dir)
    for m in payload.get("data", {}).get("metrics", []):
        if not _metric_is_writable(m):
            continue
        name = str(m["name"])
        by_date: dict[str, list[dict]] = defaultdict(list)
        for sample in m["data"]:
            if date_str := _sample_date(sample):
                by_date[date_str].append(sample)
        for date_str, incoming in sorted(by_date.items()):
            path = canonical_base / name / f"{date_str}.json"
            if not path.exists():
                continue
            try:
                with open(path) as f:
                    existing = json.load(f).get("samples", [])
            except (json.JSONDecodeError, OSError) as e:
                log.warning("Kunde inte läsa %s: %s", path, e)
                continue
            for source in sorted({str(s.get("source", "")) for s in incoming}):
                n_existing = sum(1 for s in existing if str(s.get("source", "")) == source)
                if not n_existing:
                    continue
                n_incoming = sum(1 for s in incoming if str(s.get("source", "")) == source)
                plan.append((name, date_str, source, n_existing, n_incoming))
    return plan


def canonicalize_paths(
    paths: list[Path],
    data_dir: Path | None = None,
    dry_run: bool = False,
    replace_source_days: bool = False,
) -> tuple[int, int, list[Path]]:
    """Canonicalize HAE metric JSON files that are already on disk.

    Each path may be a file or a directory (searched non-recursively for
    ``*.json``). Files run through the same ``save_health_push`` the
    receiver uses, so a manual fetch is deduplicated by exactly the rules
    a live push is — the alternative, ad hoc scripts calling
    ``canonicalize_metric`` directly, is how the two paths drift apart.

    All input files are folded into a single payload before anything is
    written, so a (metric, date, source) is written once per call no
    matter how many of the files cover it.

    ``replace_source_days`` makes the incoming files authoritative for
    every (metric, date, source) they cover: existing samples from those
    sources are replaced rather than merged, other sources untouched.
    Use it when a manual per-sample fetch supersedes what the automation
    delivered as minute aggregates for the same days. The default merge
    is append-only and will otherwise leave both, which double-counts.
    Nothing infers this; it is the operator asserting that the file in
    hand is the better record.

    Returns (n_files, n_metrics, changed_files).
    """
    if data_dir is None:
        data_dir = get_data_dir()

    files: list[Path] = []
    for p in paths:
        p = Path(p)
        if p.is_dir():
            files.extend(sorted(p.glob("*.json")))
        elif p.is_file():
            files.append(p)
        else:
            log.warning("Hoppar över, finns inte: %s", p)

    # One payload for the whole invocation, not one per file. Range
    # files overlap as a matter of course — the metrics directory this
    # command is pointed at holds pairs like
    # active_energy_2026-04-03_2026-04-06 beside
    # active_energy_2026-04-05_2026-04-07 — and under
    # replace_source_days a per-file write meant the second file
    # replaced what the first had just written, leaving whichever file
    # came last in sorted order as the whole of that day. Folding the
    # files together first makes each (metric, date, source) replaced
    # once, by the union of everything supplied, and lets the dry run be
    # computed on exactly what the real run would write.
    #
    # The fold uses the same multiplicity rule as the merge onto disk,
    # so a sample present in two overlapping files counts once while two
    # identical samples inside one file both survive. For the
    # append-only default this is equivalent to the old file-by-file
    # sequence, since per-key counts fold the same way whichever order
    # they are combined in.
    n_files = 0
    merged: dict[str, dict] = {}
    for f in files:
        payload = _read_hae_payload(f)
        if payload is None:
            log.warning("Inte en HAE-metricfil, hoppar över: %s", f.name)
            continue
        n_files += 1
        names: list[str] = []
        for m in payload["data"]["metrics"]:
            if not _metric_is_writable(m):
                log.warning("%s: hoppar över metrikgrupp utan namn eller giltiga samples", f.name)
                continue
            name = str(m["name"])
            names.append(name)
            units = str(m.get("units", "") or "")
            entry = merged.get(name)
            if entry is None:
                merged[name] = {"name": name, "units": units, "data": list(m["data"])}
                continue
            if units and not entry["units"]:
                entry["units"] = units
            elif units and units != entry["units"]:
                log.warning(
                    "%s: %s anges i %s men %s sedan tidigare — behåller %s",
                    f.name,
                    name,
                    units,
                    entry["units"],
                    entry["units"],
                )
            entry["data"], _ = _merge_samples(entry["data"], m["data"])
        log.info("%s → %s", f.name, ", ".join(names) if names else "inget att skriva")

    if not merged:
        return n_files, 0, []

    payload = {"data": {"metrics": list(merged.values())}}

    if dry_run:
        if replace_source_days:
            for metric, date_str, source, n_old, n_new in plan_replacements(payload, data_dir):
                log.info(
                    "  ersätter %s %s (%s): %d sample → %d", metric, date_str, source, n_old, n_new
                )
        return n_files, len(merged), []

    n_metrics, changed = save_health_push(
        payload, data_dir, replace_source_days=replace_source_days
    )

    # One metric can still touch many canonical days, and a caller reads
    # this as the set of files to hand downstream (import, git add).
    # First occurrence wins, so the order still follows the input.
    return n_files, n_metrics, list(dict.fromkeys(changed))


def save_workout_push(payload: dict, data_dir: Path | None = None) -> int:
    """Save HAE workout JSON payload to workouts/ directory.

    Each workout is saved as a separate JSON file named
    {workout_name}_{start_timestamp}.json.

    Returns the number of workout files written. A workout that cannot be
    written is logged and skipped; if none can, the error is raised.
    """
    if data_dir is None:
        data_dir = get_data_dir()

    workouts_dir = health_workouts_dir(data_dir)
    workouts_dir.mkdir(parents=True, exist_ok=True)

    data = payload.get("data", {})
    workouts = data.get("workouts", [])

    if not workouts:
        return 0

    n_written = 0
    error: Exception | None = None
    for w in workouts:
        try:
            name = w.get("name", "workout")
            start = w.get("start", "")

            # Build filename from name + start timestamp
            # "2026-04-06 07:00:35 +0200" → "20260406_070035"
            ts = start[:19].replace("-", "").replace(":", "").replace(" ", "_")
            ts = re.sub(r"[^0-9_+]", "", ts)
            # Normalize: å→a, ö→o, ä→a, strip remaining non-ASCII
            safe_name = unicodedata.normalize("NFKD", name)
            safe_name = safe_name.encode("ascii", "ignore").decode("ascii")
            safe_name = safe_name.replace(" ", "_").replace("/", "_")
            filename = f"{safe_name}-{ts}.json"

            filepath = workouts_dir / filename
            atomic_write(filepath, json.dumps({"data": {"workouts": [w]}}, ensure_ascii=False))

            log.info("  %s", filename)
            n_written += 1
        except Exception as e:
            log.exception("Kunde inte spara pass med start %s", w.get("start"))
            error = e

    if error is not None and not n_written:
        raise error
    return n_written


def commit_health_data(
    data_dir: Path | None = None, n_metrics: int = 0, n_workouts: int = 0
) -> bool | None:
    """Git add + commit new health metric files.

    Returns True if a commit was made, False if there was nothing new and
    None if git failed.
    """
    if data_dir is None:
        data_dir = get_data_dir()

    parts = []
    if n_metrics:
        parts.append(f"{n_metrics} metrics")
    if n_workouts:
        parts.append(f"{n_workouts} workouts")
    desc = " + ".join(parts) or "health data"

    committed = git_commit_paths(
        data_dir,
        [
            "kristian/health_export/canonical/",
            "kristian/health_export/metrics/",
            "kristian/health_export/workouts/",
        ],
        f"(health) Receive {desc} via API",
    )
    if committed:
        log.info("Committed health data: %s", desc)
    elif committed is False:
        log.info("No new health data to commit")
    return committed
