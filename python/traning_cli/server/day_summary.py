"""The 21:30 day summary: rendering, sending, and one correction.

The summary is sent before the phone has always delivered the day's workouts.
When more sessions of the day reach the cache after it was sent,
``correct_day_summary`` sends it again, once per day and never after midnight:
the state rolls over with the date.
"""

import json
import logging
import subprocess
from datetime import date
from pathlib import Path
from typing import Any

from .notify import log_notification, notify
from .state import load_notify_state, mark_day_summary_sent, update_notify_state

log = logging.getLogger(__name__)

_CLI_R = Path(__file__).resolve().parents[3] / "inst" / "cli.R"
_TITLE = "tRäning"


def render_day_summary(day: str | None = None, correction: bool = False) -> tuple[str, int]:
    """Return the summary text and the number of sessions it rests on."""
    cmd = ["Rscript", str(_CLI_R), "--day-summary-json"]
    if day:
        cmd.append(f"--date={day}")
    if correction:
        cmd.append("--correction")
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
    if result.returncode != 0:
        raise RuntimeError(f"day-summary R-anrop misslyckades: {result.stderr.strip()}")
    try:
        reply = json.loads(result.stdout)
        text, sessions = reply["prosa"].strip(), int(reply["sessions"])
    except (ValueError, KeyError, TypeError, AttributeError) as e:
        raise RuntimeError(f"day-summary gav oväntat svar: {result.stdout.strip()[:200]}") from e
    if not text:
        raise RuntimeError("day-summary returnerade tom prosa")
    return text, sessions


def send_day_summary(text: str, sessions: int) -> bool:
    """Send the summary and remember what it was based on."""
    sent = notify(_TITLE, text)
    log_notification("day_summary", _TITLE, text, sent)
    if sent:
        update_notify_state(lambda state: mark_day_summary_sent(state, sessions))
    return sent


def _set_corrected(day: str, value: bool) -> bool:
    """Set today's correction mark. False if it already had that value."""
    changed = False

    def change(state: dict[str, Any]) -> None:
        nonlocal changed
        if state["date"] == day and state["day_summary_corrected"] is not value:
            state["day_summary_corrected"] = value
            changed = True

    return update_notify_state(change) and changed


def correct_day_summary() -> bool:
    """Send a corrected summary if sessions came in after today's was sent.

    Call after every session import. Never raises: a failed correction must
    not fail the import.
    """
    try:
        state = load_notify_state()
        known = state["day_summary_sessions"]
        if not state["day_summary_sent"] or state["day_summary_corrected"] or known is None:
            return False
        day = state["date"]
        text, sessions = render_day_summary(day, correction=True)
        # Marked before sending, since the receiver and the Garmin timer may
        # both get here; the mark also fails if midnight has passed.
        if sessions <= known or day != date.today().isoformat() or not _set_corrected(day, True):
            return False
        sent = notify(_TITLE, text)
        log_notification("day_summary_correction", _TITLE, text, sent)
        if not sent:
            _set_corrected(day, False)  # the next import tries again
        return sent
    except Exception:
        log.exception("day summary correction failed")
        return False
