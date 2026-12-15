"""Which days of Apple Watch workouts have been delivered in full.

Health Auto Export's "Default" period sends yesterday and today. A day is
therefore complete once a push arrives on the day after it, and workouts
are lost when none does (docs/dev/incidents/2026-10-21-workouts-today-
window-gap.md). Nothing in a missing day shows up in the stored files, so
the receiver keeps a ledger of the days it knows to be covered.

A day D is covered when any of these holds:

* a push with the automation's window (yesterday and today) arrived on D+1
* a push on a later day carried workouts from D (a manual export)
* the backfill command compared D with the phone and marked it

A day without any workouts counts as a gap too if no push follows it:
only the phone can tell the two apart.

Ledger: ``$TRANING_DATA/.workout_coverage.json``. The receiver is the
only writer.
"""

from __future__ import annotations

import json
import os
import threading
from collections.abc import Iterable
from dataclasses import dataclass, field
from datetime import date, timedelta
from pathlib import Path

LEDGER_FILENAME = ".workout_coverage.json"
_lock = threading.Lock()


@dataclass
class Ledger:
    """Covered days, counted from the day the ledger was started."""

    since: date
    covered: set[date] = field(default_factory=set)


@dataclass(frozen=True)
class Gaps:
    """Uncovered days. ``at_risk`` is yesterday, which a push today still saves."""

    lost: list[date]
    at_risk: date | None


def load_ledger(data_dir: Path) -> Ledger | None:
    """Read the ledger, or None if it was never started.

    Raises ValueError on a malformed file: resetting it would silently
    forget open gaps.
    """
    path = data_dir / LEDGER_FILENAME
    if not path.exists():
        return None
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        return Ledger(
            since=date.fromisoformat(raw["since"]),
            covered={date.fromisoformat(d) for d in raw["covered"]},
        )
    except (KeyError, TypeError, ValueError) as e:
        raise ValueError(f"malformed ledger {path}: {e}") from e


def _save(data_dir: Path, ledger: Ledger) -> None:
    path = data_dir / LEDGER_FILENAME
    tmp = path.with_suffix(f".json.tmp.{os.getpid()}")
    body = {
        "since": ledger.since.isoformat(),
        "covered": sorted(d.isoformat() for d in ledger.covered),
    }
    tmp.write_text(json.dumps(body, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def mark_covered(data_dir: Path, days: Iterable[date], today: date) -> None:
    """Add days to the ledger, starting it at ``today`` if needed."""
    with _lock:
        ledger = load_ledger(data_dir) or Ledger(since=today)
        ledger.covered |= {d for d in days if ledger.since <= d < today}
        _save(data_dir, ledger)


def days_covered_by_push(workouts: list[dict], today: date) -> set[date]:
    """Return the past days that a push received ``today`` completes.

    Yesterday is complete even when the push has nothing from it, but only
    for the automation's own window. Workouts from before yesterday mean a
    manual export of other days, which vouches only for days it contains.
    """
    yesterday = today - timedelta(days=1)
    days: set[date] = set()
    for w in workouts:
        try:
            days.add(date.fromisoformat(str(w.get("start", ""))[:10]))
        except ValueError:
            continue
    if all(d >= yesterday for d in days):
        days.add(yesterday)
    return {d for d in days if d < today}


def find_gaps(ledger: Ledger, today: date) -> Gaps:
    """List the uncovered days from the ledger's start up to yesterday."""
    yesterday = today - timedelta(days=1)
    n = (today - ledger.since).days
    missing = [
        d for d in (ledger.since + timedelta(days=i) for i in range(n)) if d not in ledger.covered
    ]
    return Gaps(
        lost=[d for d in missing if d < yesterday],
        at_risk=yesterday if yesterday in missing else None,
    )
