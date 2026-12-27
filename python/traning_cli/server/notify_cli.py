"""CLI entry point for OnFailure= systemd notifications.

Invoked by traning-notify@<unit>.service template. Reads the last
journal lines for the failing unit and forwards them to Home Assistant
via the existing notify() helper.

A Garmin login failure repeats on every timer run, so it is reported when it
starts and then at most every six hours; ``recovered`` reports that it is over.

Usage:
    python -m traning_cli.server.notify_cli failure <unit-name>
    python -m traning_cli.server.notify_cli recovered <unit-name>
"""

import json
import subprocess
import sys
from datetime import datetime, timedelta
from pathlib import Path

from ..fsutil import atomic_write
from ..settings import get_settings
from .notify import log_notification, notify

_LOGIN_FAILURE = "Authentication failed"
_REPEAT_AFTER = timedelta(hours=6)


def _login_state_path() -> Path | None:
    """State of an ongoing login failure, beside the other notification state."""
    data_dir = get_settings().traning_data
    return Path(data_dir) / ".garmin_login_alert.json" if data_dir else None


def _last_login_alert(path: Path) -> datetime | None:
    try:
        return datetime.fromisoformat(json.loads(path.read_text())["last_alert"])
    except (OSError, ValueError, KeyError, TypeError):
        return None


def _send(trigger: str, title: str, message: str) -> bool:
    sent = notify(title=title, message=message)
    log_notification(trigger=trigger, title=title, message=message, sent=sent)
    return sent


def _failure(unit: str) -> None:
    journal = _journal_tail(unit, lines=200)
    state = _login_state_path() if _LOGIN_FAILURE in journal else None
    if state is not None:
        last = _last_login_alert(state)
        if last is not None and datetime.now() - last < _REPEAT_AFTER:
            return
    tail = "\n".join(journal.splitlines()[-20:])
    sent = _send(
        f"systemd-onfailure:{unit}",
        f"tRäning: {unit} failed",
        f"systemd reported a failure of {unit}.\n\nLast journal lines:\n{tail}",
    )
    # Only a delivered alert starts the quiet period.
    if state is not None and sent:
        atomic_write(state, json.dumps({"last_alert": datetime.now().isoformat()}))


def _recovered(unit: str) -> None:
    state = _login_state_path()
    if state is None or not state.exists():
        return
    title = f"tRäning: {unit} works again"
    if _send(f"recovered:{unit}", title, "The Garmin login works again."):
        state.unlink(missing_ok=True)


def _journal_tail(unit: str, since: str = "5min ago", lines: int = 20) -> str:
    """Return the last journal lines for `unit`. Best-effort, never raises.

    journalctl writes permission errors and other failures to stderr
    with empty stdout; surface those instead of a misleading
    "(no recent journal output)" so the HA notification carries
    actionable context.
    """
    try:
        result = subprocess.run(
            ["journalctl", "-u", unit, "--since", since, "--no-pager", "-n", str(lines)],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except Exception as e:
        return f"(could not read journal: {e})"

    out = result.stdout.strip()
    if out:
        return out
    err = result.stderr.strip()
    if err:
        return f"(journalctl exit {result.returncode}: {err})"
    if result.returncode != 0:
        return f"(journalctl exit {result.returncode}, no output)"
    return "(no recent journal output)"


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    actions = {"failure": _failure, "recovered": _recovered}
    if len(args) < 2 or args[0] not in actions:
        print("usage: notify_cli failure|recovered <unit>", file=sys.stderr)
        return 2

    actions[args[0]](args[1])
    return 0


if __name__ == "__main__":
    sys.exit(main())
