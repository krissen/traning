"""A repeating Garmin login failure is reported once per six hours."""

import json
from datetime import datetime, timedelta

from traning_cli.server import notify_cli

UNIT = "traning-garmin.service"
LOGIN = "Error: Authentication failed: 401"


def test_fail_fail_fail_ok(tmp_path, monkeypatch):
    sent = []
    journal = LOGIN
    monkeypatch.setenv("TRANING_DATA", str(tmp_path))
    monkeypatch.setattr(notify_cli, "_journal_tail", lambda unit, **kw: journal)
    monkeypatch.setattr(notify_cli, "notify", lambda title, message: not sent.append(title))
    monkeypatch.setattr(notify_cli, "log_notification", lambda **kw: None)

    for _ in range(3):
        notify_cli.main(["failure", UNIT])
    assert len(sent) == 1

    notify_cli.main(["recovered", UNIT])
    notify_cli.main(["recovered", UNIT])
    assert sent[1:] == [f"tRäning: {UNIT} fungerar igen"]

    # A new failure is reported at once, and again after six hours.
    notify_cli.main(["failure", UNIT])
    state = tmp_path / ".garmin_login_alert.json"
    old = datetime.now() - timedelta(hours=7)
    state.write_text(json.dumps({"last_alert": old.isoformat()}))
    notify_cli.main(["failure", UNIT])
    assert len(sent) == 4

    # Other failures are reported every time.
    journal = "Error: Fetch failed: boom"
    notify_cli.main(["failure", UNIT])
    notify_cli.main(["failure", UNIT])
    assert len(sent) == 6
