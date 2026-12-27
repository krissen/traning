"""An undelivered day summary must fail the systemd unit."""

import subprocess

import pytest
from click.testing import CliRunner
from traning_cli import main
from traning_cli.server import notify, state


@pytest.mark.parametrize(("sent", "code"), [(True, 0), (False, 1)])
def test_push_exit_code(traning_data_dir, monkeypatch, sent, code):
    monkeypatch.setattr(
        main.subprocess, "run", lambda *a, **kw: subprocess.CompletedProcess(a, 0, "Lugnt.", "")
    )
    monkeypatch.setattr(notify, "notify", lambda *a: sent)
    monkeypatch.setattr(notify, "log_notification", lambda *a: None)

    result = CliRunner().invoke(main.cli, ["insight", "day", "--push"])

    assert result.exit_code == code
    assert state.load_notify_state()["day_summary_sent"] is sent
