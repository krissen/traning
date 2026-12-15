"""Fill gaps in the stored Apple Watch workouts from the phone.

Compares the phone (HAE's MCP server) with the receiver one day at a
time, sends what is missing through the ordinary ``/v1/workouts`` path
and reports the day as covered, which ends the reminders about it.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from pathlib import Path

import requests

from ..settings import _read_renviron, get_settings
from . import hae_mcp

_ENV_LOCAL = Path(__file__).resolve().parent.parent / "server" / "deploy" / "traning-env.local"
_TIME_FORMAT = "%Y-%m-%d %H:%M:%S %z"
# Garmin Connect's own copies of runs the Garmin pipeline already has.
_SKIPPED_SOURCE = "com.garmin.connect.mobile"


@dataclass
class Receiver:
    """The receiver's workout endpoints."""

    url: str
    api_key: str

    @classmethod
    def from_settings(cls) -> Receiver:
        """Read address and key from the environment, then traning-env.local."""
        s = get_settings()
        local = _read_renviron(_ENV_LOCAL)
        key = s.traning_api_key or local.get("TRANING_API_KEY")
        if not key:
            raise ValueError("TRANING_API_KEY is not set")
        host = s.traning_receiver_host or local.get("TRANING_RECEIVER_HOST") or "127.0.0.1"
        port = s.traning_receiver_port or local.get("TRANING_RECEIVER_PORT") or "8421"
        return cls(s.traning_receiver_url or f"http://{host}:{port}", key)

    def _request(self, method: str, path: str, **kwargs) -> dict:
        headers = {"X-API-Key": self.api_key, "X-Traning-Backfill": "1"}
        resp = requests.request(method, self.url + path, headers=headers, timeout=60, **kwargs)
        resp.raise_for_status()
        return resp.json()

    def lost_days(self) -> list[date]:
        """Return the days the receiver knows to be incomplete."""
        return [date.fromisoformat(d) for d in self._request("GET", "/v1/workouts/gaps")["lost"]]

    def stored_starts(self, day: date) -> set[str]:
        """Return the start times (HHMMSS) stored for ``day``."""
        return set(self._request("GET", f"/v1/workouts/stored/{day}")["starts"])

    def send(self, workout: dict) -> None:
        """Deliver one workout in the shape of a live push."""
        self._request("POST", "/v1/workouts", json={"data": {"workouts": [workout]}})

    def mark_covered(self, day: date) -> None:
        """Report ``day`` as compared with the phone."""
        self._request("POST", "/v1/workouts/covered", json={"days": [day.isoformat()]})


def _day_bounds(day: date) -> tuple[str, str]:
    """Return local midnight to the last second of ``day``, offsets included."""
    start = datetime(day.year, day.month, day.day).astimezone()
    end = datetime(day.year, day.month, day.day, 23, 59, 59).astimezone()
    return start.strftime(_TIME_FORMAT), end.strftime(_TIME_FORMAT)


def _query(start: str, end: str, detailed: bool) -> list[dict]:
    args = {
        "start": start,
        "end": end,
        "includeMetadata": detailed,
        "includeRoutes": detailed,
    }
    if detailed:
        args["metadataAggregation"] = "seconds"
    body = hae_mcp.call("get_workouts", args, timeout=90)
    workouts = body["data"]["workouts"]
    return [w for w in workouts if (w.get("source") or {}).get("identifier") != _SKIPPED_SOURCE]


def _fetch_detailed(start: str) -> dict:
    """Fetch one workout in full. Wider windows can stall the app's server."""
    end = datetime.strptime(start, _TIME_FORMAT) + timedelta(seconds=1)
    matches = [w for w in _query(start, end.strftime(_TIME_FORMAT), True) if w["start"] == start]
    if len(matches) != 1:
        raise RuntimeError(f"expected one workout at {start}, got {len(matches)}")
    return matches[0]


def fill_gaps(
    receiver: Receiver,
    token: str,
    days: list[date],
    *,
    dry_run: bool = False,
    echo: Callable[[str], object] = print,
) -> int:
    """Send the missing workouts of ``days`` and return how many there were.

    An exception leaves the day open, so the reminders go on until a
    complete run.
    """
    days = days or receiver.lost_days()
    if not days:
        echo("Inga luckor")
        return 0
    hae_mcp.init(token=token)
    total = 0
    for day in days:
        stored = receiver.stored_starts(day)
        on_phone = _query(*_day_bounds(day), False)
        missing = [w for w in on_phone if w["start"][11:19].replace(":", "") not in stored]
        for w in missing:
            echo(f"  {w['start'][:16]} {w['name']}")
            if not dry_run:
                receiver.send(_fetch_detailed(w["start"]))
        if not dry_run:
            receiver.mark_covered(day)
        echo(f"{day}: {len(on_phone)} pass på telefonen, {len(missing)} saknades")
        total += len(missing)
    return total
