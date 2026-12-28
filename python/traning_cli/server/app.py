"""FastAPI application for receiving HAE health data."""

import json
import logging
import os
import subprocess
import tempfile
import threading
import time
from contextlib import asynccontextmanager
from datetime import UTC, date, datetime
from pathlib import Path
from typing import Annotated, Literal

from fastapi import BackgroundTasks, Depends, FastAPI, Header, Query, Request
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError

from ..health.utils import health_workouts_dir
from ..r_import import parse_import_summary, run_r_import
from ..settings import get_settings
from .auth import require_api_key
from .coverage import days_covered_by_push, find_gaps, load_ledger, mark_covered
from .dashboard import mount_dashboard
from .day_summary import correct_day_summary
from .models import CoveredDaysPayload, HealthPayload, WorkoutsPayload
from .notify import first_fit, log_notification, notify
from .state import (
    load_notify_state,
    load_pending_state,
    mark_morning_sent,
    mark_update_sent,
    save_pending_state,
    update_notify_state,
)
from .storage import commit_health_data, save_health_push, save_workout_push

log = logging.getLogger(__name__)

# Path to Rscript CLI + notify helper
_CLI_R = Path(__file__).resolve().parent.parent.parent.parent / "inst" / "cli.R"
_NOTIFY_HELPER_R = Path(__file__).resolve().parent.parent.parent.parent / "inst" / "notify_helper.R"


def _run_import_garmin() -> tuple[str, str | None]:
    """Run R import to rebuild Garmin summaries.RData cache.

    Returns (summary, error). On success, summary is the human-readable
    import line ("Import: 1 pass (22 apr), 6.5 km totalt.") or "klart".
    On failure, error contains a short reason and summary is "".

    Acquires the global ``_import_lock`` so a Garmin-trigger import and
    the debounced HAE auto-import (``_flush_pending_workouts``) cannot
    rebuild the cache concurrently. Both paths shell out to the same
    ``cli.R --import`` script, which is not safe to run twice in
    parallel — the second writer can clobber the first's partial state.
    """
    t0 = time.time()
    with _import_lock:
        try:
            result = run_r_import(_CLI_R, ["--import"], timeout=300)
            elapsed = int(time.time() - t0)
            if result.returncode != 0:
                log.warning("Import garmin failed (%ds): %s", elapsed, result.stderr.strip()[-300:])
                return "", "Garmin-importen misslyckades."
            log.info("Import garmin OK (%ds)", elapsed)
            summary = parse_import_summary(result.stdout)
            return summary, None
        except subprocess.TimeoutExpired:
            elapsed = int(time.time() - t0)
            log.warning("Import garmin timed out after %ds", elapsed)
            return "", f"Garmin-importen avbröts efter {elapsed // 60} min utan att bli klar."


def _run_insight_garmin() -> str:
    """Generate a short insight string from cached summaries. Returns "" on failure."""
    cmd = [
        "Rscript",
        "-e",
        (
            'devtools::load_all(".", quiet=TRUE); '
            'td <- Sys.getenv("TRANING_DATA"); '
            'tl <- my_dbs_load(file.path(td,"cache","summaries.RData"), '
            'file.path(td,"cache","myruns.RData")); '
            'cat(report_insight(tl[["summaries"]]))'
        ),
    ]
    try:
        result = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=120,
            cwd=str(_CLI_R.parent.parent),
        )
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
        log.warning("Insight garmin failed: %s", result.stderr.strip()[-200:])
        return ""
    except subprocess.TimeoutExpired:
        log.warning("Insight garmin timed out")
        return ""


def _compose_garmin_message(import_summary: str, insight: str) -> str:
    """Combine the import summary and insight into one notification line.

    For a single-pass import the summary duplicates the insight, so the
    insight alone is used. For multi-pass batches the import line is kept
    as a prefix to give the bulk context. Returns "" when there is nothing
    informative to say (caller should skip the notification).
    """
    summary_low = import_summary.lower()
    nothing_imported = not import_summary or import_summary == "klart" or "inget att" in summary_low
    if not insight:
        return "" if nothing_imported else import_summary
    if nothing_imported or summary_low.startswith("import: 1 pass"):
        return insight
    return first_fit(f"{import_summary} {insight}", insight)


def _notify_garmin(message: str) -> None:
    sent = notify("tRäning", message)
    log_notification("garmin", "tRäning", message, sent)


_import_lock = threading.Lock()


def _import_and_notify(files: list, _kind: str = "health") -> bool:
    """Import files via R and emit a state-aware notification.

    Returns False when the import failed, so the caller keeps the files.

    First flush of the day → readiness/state notification.
    Subsequent flushes → silent unless an update trigger fires (re-render
    after partial morning, or a tier-1 metric not yet reported).
    Errors always notify.
    """
    if not files:
        return True

    ok = False
    with _import_lock:
        state = load_notify_state()

        prev_path: str | None = None
        if state.get("morning_sent"):
            with tempfile.NamedTemporaryFile(
                mode="w", suffix=".json", delete=False, encoding="utf-8"
            ) as tf:
                json.dump(state, tf, ensure_ascii=False)
                prev_path = tf.name

        cmd = [
            "Rscript",
            str(_NOTIFY_HELPER_R),
            f"--files={','.join(files)}",
        ]
        if prev_path:
            cmd.append(f"--prev-state={prev_path}")

        t0 = time.time()
        title = "tRäning"
        message: str | None = None
        result_dict: dict | None = None
        trigger_label = "health_morning" if not state.get("morning_sent") else "health_update"

        try:
            result = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=180,
                cwd=str(_CLI_R.parent.parent),
            )
            elapsed = int(time.time() - t0)

            if result.returncode != 0:
                log.warning("notify_helper failed (%ds): %s", elapsed, result.stderr.strip()[-300:])
                message = (
                    f"Hälsoimporten misslyckades efter {elapsed} s. Felet står i serverloggen."
                )
            else:
                ok = True  # unless the helper reports an error below
                stdout = result.stdout.strip()
                if not stdout:
                    log.info("notify_helper: empty output (%ds)", elapsed)
                else:
                    try:
                        result_dict = json.loads(stdout)
                    except Exception:
                        log.warning("notify_helper: failed to parse JSON: %.300s", stdout)
                    if result_dict:
                        kind_field = result_dict.get("kind")
                        ok = kind_field != "error"
                        if kind_field == "error":
                            err = result_dict.get("error", "okänt fel")
                            log.warning("notify_helper R error: %s", err)
                            message = first_fit(
                                f"Hälsoimporten misslyckades: {err}",
                                "Hälsoimporten misslyckades. Felet står i serverloggen.",
                            )
                        else:
                            prosa = (result_dict.get("prosa") or "").strip()
                            if prosa:
                                message = prosa
                            elif kind_field == "update":
                                log.info("notify_helper: silent flush (no update trigger)")
                            else:
                                log.info("notify_helper: empty readiness prose (no data)")

        except subprocess.TimeoutExpired:
            elapsed = int(time.time() - t0)
            log.warning("notify_helper timed out after %ds", elapsed)
            message = f"Hälsoimporten avbröts efter {elapsed // 60} min utan att bli klar."
        except Exception:
            log.exception("notify_helper unexpected error")
            message = "Hälsoimporten misslyckades med ett oväntat fel."
        finally:
            if prev_path:
                try:
                    os.unlink(prev_path)
                except OSError as e:
                    log.debug("Failed to remove temp state file %s: %s", prev_path, e)

        if message is None:
            # Successful silent flush — nothing to send, log empty notification
            log_notification(
                trigger=trigger_label,
                title=title,
                message="",
                sent=False,
            )
            return ok

        sent = notify(title, message)
        log_notification(
            trigger=trigger_label,
            title=title,
            message=message,
            sent=sent,
        )

        # Only what reached the user counts as reported; otherwise the next
        # flush tries again.
        if sent and result_dict and result_dict.get("kind") in ("readiness", "update"):
            mark = mark_morning_sent if result_dict["kind"] == "readiness" else mark_update_sent
            try:
                update_notify_state(lambda fresh: mark(fresh, result_dict))
            except Exception:
                log.exception("notify_helper: failed to update notify state")

    return ok


# --- Debounced health import ------------------------------------------------
#
# HAE drops metrics in several batches across the day. Running the R import
# (and notifying) on every push is noisy. We accumulate changed files in a
# pending set and (re)start a debounce timer; the import runs once after the
# pushes go quiet for a while.
#
# The pending set/counter below are in-memory only, so on their own they
# are lost if the receiver restarts while work is queued (uvicorn reload,
# deploy, crash). To survive that, every mutation is mirrored to
# ``$TRANING_DATA/.pending_state.json`` (see state.py, same atomic
# tmp+rename pattern as .notify_state.json), and ``_resume_pending_state``
# reloads it and re-arms the debounce timers on startup.

_DEBOUNCE_SECS = get_settings().traning_health_debounce
_pending_files: set[str] = set()
# Batches being imported right now. Persisted together with the pending set,
# so a restart mid-import does not lose them.
_inflight_files: list[set[str]] = []
_persist_lock = threading.Lock()
_pending_timer: threading.Timer | None = None
_pending_lock = threading.Lock()


def _persist_pending_state() -> None:
    """Mirror the current in-memory pending state to disk.

    Called after every mutation of ``_pending_files`` or
    ``_pending_workouts_count`` (outside the lock that guarded the
    mutation, to keep lock hold times short) so a receiver restart can
    resume queued work via ``_resume_pending_state``.
    """
    with _persist_lock:
        with _pending_lock:
            files = sorted(_pending_files.union(*_inflight_files))
        with _workouts_lock:
            count = _pending_workouts_count
            ok_ts = _last_workouts_import_ok_ts
        save_pending_state(
            {
                "pending_files": files,
                "pending_workouts_count": count,
                "last_workouts_import_ok": ok_ts.isoformat() if ok_ts else None,
            }
        )


def _flush_pending_health() -> None:
    """Run the accumulated import. Called by the debounce timer.

    Files stay queued until the import succeeds; after a failure the next
    push (or a restart) retries them.
    """
    global _pending_timer, _last_import_ts, _last_import_files
    with _pending_lock:
        # A queued sleep file may since have been merged into a new one.
        batch = {f for f in _pending_files if os.path.exists(f)}
        _pending_files.clear()
        _pending_timer = None
        _inflight_files.append(batch)
    ok = False
    try:
        _persist_pending_state()
        if batch:
            ok = _import_and_notify(list(batch), "health")
            _last_import_ts = datetime.now(UTC)
            _last_import_files = len(batch)
    finally:
        with _pending_lock:
            _inflight_files.remove(batch)
            if not ok:
                _pending_files.update(batch)
        _persist_pending_state()


def _schedule_health_import(files: list[str]) -> None:
    """Add files to the pending set and (re)start the debounce timer."""
    global _pending_timer
    if not files:
        return
    with _pending_lock:
        _pending_files.update(files)
        if _pending_timer is not None:
            _pending_timer.cancel()
        _pending_timer = threading.Timer(_DEBOUNCE_SECS, _flush_pending_health)
        _pending_timer.daemon = True
        _pending_timer.start()
    _persist_pending_state()


# --- Debounced HAE workout import -------------------------------------------
#
# HAE workouts arrive via /v1/workouts and previously sat on disk until the
# next Garmin-fetch triggered import_hae_workouts() as a side effect. On
# rest days that meant workouts accumulated for 1–3 days and arrived in a
# single bunt on the next Garmin run — visible to the user as
# "Import: 16 pass (...)" notifications. We now run a silent debounced
# import on every workout push so the cache is current within ~10 min.
#
# Silent by design: per-pass notifications remain Garmin-exclusive. The
# 21:30 day-summary picks the HAE rows up as usual; here we only ensure
# they reach summaries.RData in time. Sessions that arrive after it was sent
# lead to one corrected summary (day_summary.py).

_DEBOUNCE_WORKOUTS_SECS = get_settings().workouts_debounce_secs
_pending_workouts_count: int = 0
_workouts_timer: threading.Timer | None = None
_workouts_lock = threading.Lock()
# Guards against two overlapping flushes (e.g. the debounce timer firing
# again a hair before a prior, slow — up to 300s — import finishes): without
# it, a second flush could snapshot the same not-yet-decremented count and
# double-process/double-decrement it.
_workouts_flushing: bool = False


_last_workouts_import_ts: datetime | None = None
_last_workouts_import_count: int = 0
# Distinct from _last_workouts_import_ts, which bumps on every attempt:
# this one is set ONLY after an import actually succeeds. The two diverge
# under a poison-message wedge — a single malformed file fails every
# import while well-formed pushes keep arriving — where the attempt
# timestamp and the inbox mtime both stay fresh but nothing reaches
# summaries.RData. A freshness check that leans on arrival alone reads
# that as healthy; a stale success timestamp is what exposes it.
_last_workouts_import_ok_ts: datetime | None = None

# Re-arm delay used when a flush is skipped because a prior one is still
# in flight (see _flush_pending_workouts). Short relative to
# _DEBOUNCE_WORKOUTS_SECS/the up-to-300s import timeout: its only job is to
# guarantee the leftover pending count gets flushed on its own once the
# in-flight import finishes, without waiting for the next workout push.
_WORKOUTS_RETRY_SECS = 30


def _decrement_after_flush(current: int, n: int, ok: bool) -> int:
    """Compute the pending-workouts count after a flush attempt.

    Only ever subtracts ``n`` — the snapshot taken atomically at the start
    of the flush — never the live counter value. Pushes that arrive while
    the (up to 300s) import is running increment ``current`` concurrently;
    subtracting the snapshot instead of re-reading "what's pending now"
    means those new pushes survive the flush intact rather than being
    silently absorbed or lost. On failure the count is left untouched so
    the whole batch (old + any new arrivals) retries on the next flush.
    """
    if not ok:
        return current
    return max(0, current - n)


def _flush_pending_workouts() -> None:
    """Silently rebuild summaries.RData via `cli.R --import`.

    Shares the global ``_import_lock`` with the Garmin-trigger path so the
    two cannot race. Failure is logged to journal; no notification is
    sent — HAE pushes are dags-kontext, not per-pass events — except one
    corrected day summary when the day's own has already gone out.

    The pending counter is only decremented after a successful import.
    On failure the counter is left intact and surfaced via /v1/status's
    ``pending_workouts`` field so the next workout push reschedules the
    timer and the import is retried then.

    If a prior flush is still in flight, this run is skipped but re-arms
    a short retry timer of its own (see ``_WORKOUTS_RETRY_SECS``) — the
    leftover pending count is guaranteed to flush without waiting for a
    new workout push.
    """
    global _workouts_timer, _pending_workouts_count, _workouts_flushing
    global _last_workouts_import_ts, _last_workouts_import_count
    global _last_workouts_import_ok_ts
    with _workouts_lock:
        if _workouts_flushing:
            # A prior flush is still running (only reachable if the
            # debounce window fires again before an up-to-300s import
            # finishes). Not counted, but leave nothing stranded: re-arm a
            # short timer so the leftover pending count still gets flushed
            # on its own rather than waiting for the next workout push.
            log.debug(
                "HAE auto-import: flush already in progress, re-arming in %ds",
                _WORKOUTS_RETRY_SECS,
            )
            _workouts_timer = threading.Timer(_WORKOUTS_RETRY_SECS, _flush_pending_workouts)
            _workouts_timer.daemon = True
            _workouts_timer.start()
            return
        n = _pending_workouts_count
        _workouts_timer = None
        if n <= 0:
            return
        _workouts_flushing = True

    # Everything from here on must run inside try/finally: any unhandled
    # exception (including from _persist_pending_state()/disk errors, not
    # just the subprocess call) must still clear _workouts_flushing —
    # otherwise the guard sticks forever and every future flush silently
    # early-returns, so workouts stop importing until the receiver restarts.
    ok = False
    try:
        _persist_pending_state()

        t0 = time.time()
        with _import_lock:
            try:
                result = run_r_import(
                    _CLI_R,
                    ["--import"],
                    cwd=_CLI_R.parent.parent,
                    timeout=300,
                )
                elapsed = int(time.time() - t0)
                if result.returncode != 0:
                    log.warning(
                        "HAE auto-import failed (%ds, %d pending): %s",
                        elapsed,
                        n,
                        result.stderr.strip()[-300:],
                    )
                else:
                    ok = True
                    # Surface the trailing import-summary line for journal logs.
                    summary = parse_import_summary(result.stdout)
                    log.info("HAE auto-import OK (%ds, %d pending): %s", elapsed, n, summary)
            except subprocess.TimeoutExpired:
                elapsed = int(time.time() - t0)
                log.warning("HAE auto-import timed out after %ds (%d pending)", elapsed, n)
            except Exception:
                log.exception("HAE auto-import: unexpected error")

        # /v1/status bookkeeping. Track workout imports in dedicated fields
        # so we don't conflate health "files imported" with workout
        # "pending count" semantics on the shared _last_import_* fields.
        # Timestamp updates on every attempt (matches _flush_pending_health
        # behaviour) so an attempted-but-failed import is still visible.
        # The pending counter is only drained on success; a failed run keeps
        # it surfaced for the next push to retry.
        _last_workouts_import_ts = datetime.now(UTC)
        _last_workouts_import_count = n
        # Success-only timestamp: set here, inside `if ok`, and nowhere
        # else. A freshness check uses it to tell a draining backfill from
        # a wedged import — both keep the attempt timestamp and the inbox
        # fresh, but only a real success moves this. Bumping it on an
        # attempt would recreate the exact lie it exists to expose.
        if ok:
            _last_workouts_import_ok_ts = datetime.now(UTC)
    finally:
        # Always reset the guard and persist the resulting state, even if
        # something above raised. On the normal path ok reflects whether
        # the import actually succeeded; on an early exception ok is still
        # False, so the snapshot n is left un-decremented and the batch
        # retries on the next push (same contract as an R-side failure).
        with _workouts_lock:
            _pending_workouts_count = _decrement_after_flush(_pending_workouts_count, n, ok)
            _workouts_flushing = False
        _persist_pending_state()
    if ok:
        correct_day_summary()


def _schedule_workouts_import(n_new: int) -> None:
    """Note new workouts and (re)start the debounce timer."""
    global _workouts_timer, _pending_workouts_count
    if n_new <= 0:
        return
    with _workouts_lock:
        _pending_workouts_count += n_new
        if _workouts_timer is not None:
            _workouts_timer.cancel()
        _workouts_timer = threading.Timer(_DEBOUNCE_WORKOUTS_SECS, _flush_pending_workouts)
        _workouts_timer.daemon = True
        _workouts_timer.start()
    _persist_pending_state()


def _resume_pending_state() -> None:
    """Reload persisted pending state and re-arm debounce timers.

    Called once at startup so work queued before a receiver restart
    (health files awaiting import, workouts awaiting the debounced
    ``cli.R --import``) is not silently dropped — it resumes with a
    fresh full debounce window rather than being lost.
    """
    global _pending_timer, _workouts_timer, _pending_workouts_count
    global _last_workouts_import_ok_ts
    persisted = load_pending_state()
    files = persisted.get("pending_files") or []
    count = persisted.get("pending_workouts_count") or 0
    ok_value = persisted.get("last_workouts_import_ok")
    if ok_value:
        try:
            _last_workouts_import_ok_ts = datetime.fromisoformat(ok_value)
        except (TypeError, ValueError):
            _last_workouts_import_ok_ts = None
            log.warning("pending_state: could not parse last_workouts_import_ok, ignoring")

    if files:
        with _pending_lock:
            _pending_files.update(files)
            if _pending_timer is not None:
                _pending_timer.cancel()
            _pending_timer = threading.Timer(_DEBOUNCE_SECS, _flush_pending_health)
            _pending_timer.daemon = True
            _pending_timer.start()
        log.info("Resumed %d pending health file(s) after restart", len(files))

    if count > 0:
        with _workouts_lock:
            _pending_workouts_count += count
            if _workouts_timer is not None:
                _workouts_timer.cancel()
            _workouts_timer = threading.Timer(_DEBOUNCE_WORKOUTS_SECS, _flush_pending_workouts)
            _workouts_timer.daemon = True
            _workouts_timer.start()
        log.info("Resumed %d pending workout(s) after restart", count)


# Endpoints whose clients are worth identifying — the HAE pushes only.
# Leaving /health out keeps the monitoring probes from burying the signal.
_CLIENT_LOG_PATHS = frozenset({"/v1/health", "/v1/workouts"})


def _log_client(request: Request, endpoint: str) -> None:
    """Log which client sent a push, one line per push.

    The User-Agent carries the HAE app version, which is what lets a
    silent outage be correlated with an app update afterwards. Only the
    client host and User-Agent are read — never the API key header.

    Never raises: a push must not fail because its log line could not be
    written.
    """
    try:
        client = request.client.host if request.client else "unknown"
        log.info(
            "%s push from %s (User-Agent: %s)",
            endpoint,
            client,
            request.headers.get("user-agent", "unknown"),
        )
    except Exception as err:
        # The exception itself is never rendered: it may quote the value
        # that broke, and the values here are health data.
        log.debug("Could not log client for %s (%s)", endpoint, type(err).__name__)


def _describe_validation_error(exc: RequestValidationError) -> str:
    """Summarise a rejection as field paths and error types.

    Deliberately drops pydantic's ``input`` and ``msg`` fields: both can
    echo the rejected payload back, and the payload is health data that
    has no business in the journal.

    Repeated failures collapse into one entry with a count, so a payload
    where every element is malformed yields ``metrics.*: dict_type
    (x500)`` rather than five hundred near-identical ones.

    Never raises — a rejection must still get its ordinary 422 response
    if this summary cannot be built.
    """
    try:
        seen: dict[str, tuple[str, int]] = {}
        for err in exc.errors():
            parts = err.get("loc", ())
            exact = ".".join(str(part) for part in parts)
            # Collapse list indices so element 0 and element 499 of the
            # same broken field count as one finding.
            collapsed = ".".join("*" if isinstance(part, int) else str(part) for part in parts)
            err_type = err.get("type", "?")
            key = f"{collapsed}: {err_type}"
            first, count = seen.get(key, (f"{exact}: {err_type}", 0))
            seen[key] = (first, count + 1)
        return (
            "; ".join(
                first if count == 1 else f"{key} (x{count})" for key, (first, count) in seen.items()
            )
            or "no field detail"
        )
    except Exception as err:
        log.debug("Could not describe validation error (%s)", type(err).__name__)
        return "undescribable"


def _record_workout_coverage(workouts: list[dict]) -> None:
    """Note which days a workouts push completes.

    Never raises: the workouts are already on disk, and answering with an
    error would only make the app resend them.
    """
    try:
        today = date.today()
        mark_covered(get_settings().get_data_dir(), days_covered_by_push(workouts, today), today)
    except Exception:
        log.exception("Could not update the workout coverage ledger")


# Track state for /v1/status endpoint
_start_time = time.time()
_last_received: datetime | None = None
_total_received: int = 0
_last_import_ts: datetime | None = None
_last_import_files: int = 0


@asynccontextmanager
async def _lifespan(_application: FastAPI):
    _resume_pending_state()
    yield


def create_app() -> FastAPI:
    """Create and configure the FastAPI application."""
    application = FastAPI(
        title="tRäning Health Receiver",
        version="0.1.0",
        docs_url=None,
        redoc_url=None,
        lifespan=_lifespan,
    )

    @application.middleware("http")
    async def log_push_client(request: Request, call_next):
        """Log the pushing client before the request is validated.

        Sitting in the handler is not enough: a payload whose shape the
        app changed is rejected with 422 before the handler runs, and
        that is precisely the outage the User-Agent is meant to explain.
        """
        if request.method == "POST" and request.url.path in _CLIENT_LOG_PATHS:
            _log_client(request, request.url.path)
        return await call_next(request)

    @application.exception_handler(RequestValidationError)
    async def log_validation_error(request: Request, exc: RequestValidationError):
        """Name the field that failed validation, then answer as usual.

        A 422 means the app changed its payload shape; without this the
        journal says a push was rejected but not what about it. Only the
        field path and error type are logged — never the rejected values,
        which are health samples.
        """
        if request.url.path in _CLIENT_LOG_PATHS:
            log.warning(
                "%s rejected by validation: %s",
                request.url.path,
                _describe_validation_error(exc),
            )
        return await request_validation_exception_handler(request, exc)

    @application.get("/health")
    async def healthcheck():
        return {"status": "ok"}

    @application.get("/v1/status", dependencies=[Depends(require_api_key)])
    async def status():
        with _pending_lock:
            pending_count = len(_pending_files)
            timer_armed = _pending_timer is not None
        with _workouts_lock:
            pending_workouts = _pending_workouts_count
            workouts_timer_armed = _workouts_timer is not None
        return {
            "uptime_seconds": int(time.time() - _start_time),
            "last_received": _last_received.isoformat() if _last_received else None,
            "total_pushes": _total_received,
            "last_import": _last_import_ts.isoformat() if _last_import_ts else None,
            "last_import_files": _last_import_files,
            "pending_files": pending_count,
            "pending_timer_armed": timer_armed,
            "debounce_seconds": _DEBOUNCE_SECS,
            "pending_workouts": pending_workouts,
            "workouts_timer_armed": workouts_timer_armed,
            "workouts_debounce_seconds": _DEBOUNCE_WORKOUTS_SECS,
            # Despite the name this is the last import *attempt*, not the
            # last success: _flush_pending_workouts() bumps the timestamp
            # on every run and only drains pending_workouts on success
            # (see there). A consumer using it as arrival evidence is
            # safe — an attempt only happens after a real push armed the
            # debounce — but must not read it as "workouts were imported":
            # a failed run leaves it fresh while pending_workouts stays
            # non-zero. That pairing (recent attempt, non-empty queue,
            # no re-armed timer) is a stuck import, not a live feed.
            "last_workouts_import": (
                _last_workouts_import_ts.isoformat() if _last_workouts_import_ts else None
            ),
            "last_workouts_import_count": _last_workouts_import_count,
            # Last import that actually succeeded (drained the queue), as
            # opposed to last attempt above. A freshness check reads this
            # to catch a poison-message wedge: fresh arrivals + a growing
            # queue + a stale success = a broken import, not a live feed.
            "last_workouts_import_ok": (
                _last_workouts_import_ok_ts.isoformat() if _last_workouts_import_ok_ts else None
            ),
        }

    @application.post("/v1/health", dependencies=[Depends(require_api_key)])
    async def receive_health(
        payload: HealthPayload,
        authoritative: Literal["day"] | None = Query(default=None),
        authoritative_header: Literal["day"] | None = Header(default=None, alias="authoritative"),
    ):
        global _last_received, _total_received

        metrics = payload.data.metrics
        # ?authoritative=day is set in the URL of an automation whose
        # pushes cover whole days (HAE's "Yesterday" or "Previous 7 Days"
        # windows). Each (metric, date, source) such a push covers then
        # replaces what is stored, so a minute that an earlier same-day
        # push caught half-filled is superseded instead of doubled. Pushes
        # without the parameter keep the append-only merge. Health Auto
        # Export's key/value field sends headers, so an `authoritative: day`
        # header means the same; any other value in either place is a 422.
        whole_days = "day" in (authoritative, authoritative_header)
        if whole_days:
            log.info("Push markerad som hela dygn: ersätter täckta (metrik, dag, källa)")
        n, changed_files = save_health_push(payload.model_dump(), replace_source_days=whole_days)
        if n > 0:
            commit_health_data(n_metrics=n)
            # save_health_push returns Path objects; downstream join + R CLI
            # need plain strings.
            _schedule_health_import([str(f) for f in changed_files])

        _last_received = datetime.now(UTC)
        _total_received += 1

        total_samples = sum(
            len(m["data"])
            for m in metrics
            if isinstance(m, dict) and isinstance(m.get("data"), list)
        )
        n_received = len(metrics)
        log.info(
            "Received %d metrics, %d samples; saved %d, skipped %d",
            n_received,
            total_samples,
            n,
            n_received - n,
        )

        return {
            "status": "ok",
            "metrics_received": n_received,
            "metrics_saved": n,
            "metrics_skipped": n_received - n,
            "total_samples": total_samples,
        }

    @application.post("/v1/workouts", dependencies=[Depends(require_api_key)])
    async def receive_workouts(
        payload: WorkoutsPayload,
        x_traning_backfill: Annotated[str | None, Header()] = None,
    ):
        global _last_received, _total_received

        body = payload.model_dump()
        n = save_workout_push(body)
        # The backfill command sends only the workouts that were missing,
        # so its push says nothing about yesterday. It reports the days it
        # has checked to /v1/workouts/covered instead.
        # A push with a lost workout must not close its days either.
        if not x_traning_backfill and n == len(body["data"]["workouts"]):
            _record_workout_coverage(body["data"]["workouts"])
        if n > 0:
            commit_health_data(n_workouts=n)
            # Schedule a silent debounced import so HAE workouts hit
            # summaries.RData without waiting for the next Garmin fetch.
            _schedule_workouts_import(n)

        _last_received = datetime.now(UTC)
        _total_received += 1

        log.info("Received %d workouts", n)

        return {
            "status": "ok",
            "workouts_saved": n,
        }

    @application.get("/v1/workouts/gaps", dependencies=[Depends(require_api_key)])
    async def workout_gaps():
        """List the days whose workouts have not been delivered in full."""
        ledger = load_ledger(get_settings().get_data_dir())
        if ledger is None:
            return {"lost": [], "at_risk": None}
        gaps = find_gaps(ledger, date.today())
        return {"lost": gaps.lost, "at_risk": gaps.at_risk}

    @application.get("/v1/workouts/stored/{day}", dependencies=[Depends(require_api_key)])
    async def stored_workouts(day: date):
        """List the start times (HHMMSS) of the stored workouts of one day."""
        directory = health_workouts_dir(get_settings().get_data_dir())
        return {
            "starts": sorted(
                p.stem[-6:] for p in directory.glob(f"*-{day.strftime('%Y%m%d')}_*.json")
            )
        }

    @application.post("/v1/workouts/covered", dependencies=[Depends(require_api_key)])
    async def workouts_covered(payload: CoveredDaysPayload):
        """Close days that have been compared with the phone."""
        mark_covered(get_settings().get_data_dir(), payload.days, date.today())
        return {"status": "ok"}

    @application.post("/v1/trigger/garmin", dependencies=[Depends(require_api_key)])
    async def trigger_garmin(background_tasks: BackgroundTasks):
        """Trigger a Garmin fetch in the background."""

        def _run_fetch():
            traning_bin = (
                Path(__file__).resolve().parent.parent.parent.parent
                / "python"
                / ".venv"
                / "bin"
                / "traning"
            )
            try:
                result = subprocess.run(
                    [str(traning_bin), "fetch", "garmin"],
                    capture_output=True,
                    text=True,
                    timeout=120,
                )
            except subprocess.TimeoutExpired:
                log.warning("Garmin fetch timed out")
                _notify_garmin("Garmin-hämtningen avbröts efter 2 min utan att bli klar.")
                return
            log.info("Garmin fetch: %s", result.stdout.strip())
            if result.returncode != 0:
                log.warning("Garmin fetch stderr: %s", result.stderr.strip())
                _notify_garmin("Garmin-hämtningen misslyckades.")
                return

            # No new activities → no notification, no re-import needed.
            if "fetched 0" in result.stdout:
                return

            import_summary, import_error = _run_import_garmin()
            if import_error:
                _notify_garmin(import_error)
                return

            insight = _run_insight_garmin()
            msg = _compose_garmin_message(import_summary, insight)
            if msg:
                _notify_garmin(msg)
            correct_day_summary()

        background_tasks.add_task(_run_fetch)
        return {"status": "ok", "message": "Garmin fetch triggered"}

    mount_dashboard(application)

    return application
