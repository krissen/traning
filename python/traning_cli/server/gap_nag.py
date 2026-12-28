"""Nag about missing workout days until they have been filled in.

Run by ``traning-workout-gaps.timer`` every other hour in the daytime.
Each run with a lost day sends a push; mail goes out on the first run and
then at most every ``MAIL_INTERVAL``. One closing push is sent when the
last lost day has been filled in. A day that can still be saved gets a
single push on the last run of the evening, and no mail.
"""

from __future__ import annotations

import json
import logging
import os
import subprocess
from datetime import date, datetime, timedelta
from email.message import EmailMessage
from pathlib import Path

from ..settings import get_settings
from .coverage import Gaps, find_gaps, load_ledger
from .notify import first_fit, log_notification, notify

log = logging.getLogger(__name__)

STATE_FILENAME = ".workout_gap_nag.json"
MAIL_INTERVAL = timedelta(hours=11)
# Yesterday can still be saved by an ordinary push, which usually comes
# on its own: from 21 Oct to 14 Dec 2026 a reminder at 22 would have gone
# out 7 times, 4 of them needed, and one at 18 almost twice as often.
AT_RISK_FROM_HOUR = 22
TITLE = "tRäning: pass saknas"

_MONTHS = [
    "januari",
    "februari",
    "mars",
    "april",
    "maj",
    "juni",
    "juli",
    "augusti",
    "september",
    "oktober",
    "november",
    "december",
]


def _format_days(days: list[date]) -> str:
    names = [f"{d.day} {_MONTHS[d.month - 1]}" for d in days]
    return names[0] if len(names) == 1 else f"{', '.join(names[:-1])} och {names[-1]}"


def build_message(
    gaps: Gaps, now: datetime, short: bool = False, mailed: bool = False
) -> str | None:
    """Return the Swedish reminder, or None when there is nothing to say.

    ``short`` is the push: within the notification limit, with the day that
    can still be saved first. The mail carries the whole text. ``mailed`` says
    that a mail listing these days was delivered; only then may the push
    point at it.
    """
    lost = []
    if gaps.lost:
        intro = f"Pass från Apple Watch kan saknas för {_format_days(gaps.lost)}."
        lost.append(
            f"{intro} Exportera dagarna manuellt från Health Auto Export, eller öppna "
            "appens server och kör: traning fetch missing-workouts --token TOKEN"
        )
        count = len(gaps.lost)
        if mailed:
            lost.append(f"{intro} Kommandot för att hämta dem står i mejlet.")
            lost.append(f"Pass kan saknas för {count} dagar. Dagarna och kommandot står i mejlet.")
        else:
            export = "Exportera dem från Health Auto Export."
            lost.append(f"{intro} {export}")
            first, last = _format_days(gaps.lost[:1]), _format_days(gaps.lost[-1:])
            lost.append(f"Pass kan saknas för {count} dagar mellan {first} och {last}. {export}")
    risk = None
    if gaps.at_risk and now.hour >= AT_RISK_FROM_HOUR:
        risk = (
            f"Passen från {_format_days([gaps.at_risk])} har inte bekräftats. "
            "Öppna Health Auto Export före midnatt, annars kan de gå förlorade."
        )
    if not short:
        return "\n\n".join(part for part in (lost[0] if lost else None, risk) if part) or None
    if risk and lost:
        return first_fit(
            *(f"{risk} {text}" for text in lost),
            f"{risk} Fler dagar saknas, {'se mejlet' if mailed else 'exportera dem också'}.",
        )
    return risk or (first_fit(*lost) if lost else None)


def send_mail(subject: str, body: str) -> bool:
    """Mail the configured address through the local sendmail. Never raises."""
    recipient = get_settings().traning_alert_email
    if not recipient:
        log.warning("TRANING_ALERT_EMAIL not set, no mail sent")
        return False
    msg = EmailMessage()
    msg["To"] = recipient
    msg["Subject"] = subject
    msg.set_content(body)
    try:
        subprocess.run(["sendmail", "-t"], input=msg.as_bytes(), check=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as e:
        log.warning("Mail failed: %s", type(e).__name__)
        return False
    return True


def _load_state(path: Path) -> dict:
    """Read the nag state. An unreadable file only costs an extra mail."""
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        return raw if isinstance(raw, dict) else {}
    except (OSError, ValueError):
        return {}


def _mail_due(state: dict, now: datetime) -> bool:
    try:
        return now - datetime.fromisoformat(state["last_mail"]) >= MAIL_INTERVAL
    except (KeyError, TypeError, ValueError):
        return True


def run(data_dir: Path, now: datetime) -> str | None:
    """Send whatever is due and return the message, or None when silent."""
    ledger = load_ledger(data_dir)
    if ledger is None:
        return None
    gaps = find_gaps(ledger, now.date())
    message = build_message(gaps, now)
    path = data_dir / STATE_FILENAME
    state = _load_state(path)

    title = TITLE
    closing_due = not gaps.lost and bool(state)
    if closing_due:
        closing = "Alla dagar med saknade pass är ifyllda."
        short = build_message(gaps, now, short=True)
        message = first_fit(f"{closing}\n\n{short}", short) if short else closing
        title = "tRäning"
    elif message is None:
        return None
    else:
        mailed = False
        if gaps.lost:
            days = [d.isoformat() for d in gaps.lost]
            if _mail_due(state, now) and send_mail(title, message):
                state["last_mail"] = now.isoformat()
                state["mailed_days"] = days
            mailed = set(days) <= set(state.get("mailed_days", []))
            state["open"] = True
            tmp = path.with_suffix(f".json.tmp.{os.getpid()}")
            tmp.write_text(json.dumps(state), encoding="utf-8")
            os.replace(tmp, path)
        message = build_message(gaps, now, short=True, mailed=mailed) or message

    sent = notify(title, message)
    log_notification("workout_gap_nag", title, message, sent)
    # Forgotten only once the closing push is out; otherwise it is retried.
    if closing_due and sent:
        path.unlink(missing_ok=True)
    return message
