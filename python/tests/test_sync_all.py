"""``traning sync`` imports what git pulled, not only what it fetched itself."""

import subprocess

import pytest
from click.testing import CliRunner
from traning_cli import garmin, health, main


@pytest.mark.parametrize(
    ("command", "imports"),
    [
        ("all", [["--import"], ["--import-health"]]),
        ("garmin", [["--import"]]),
        ("health", [["--import-health"]]),
    ],
)
def test_import_runs_although_nothing_was_fetched(traning_data_dir, monkeypatch, command, imports):
    monkeypatch.setattr(garmin, "authenticate", lambda *a, **kw: None)
    monkeypatch.setattr(garmin, "fetch_new_activities", lambda *a, **kw: 0)
    monkeypatch.setattr(health, "check_server", lambda: False)
    monkeypatch.setattr(health, "fetch_inbox", lambda *a, **kw: 0)
    ran = []
    monkeypatch.setattr(
        main,
        "run_r_import",
        lambda cli, args, **kw: ran.append(args) or subprocess.CompletedProcess(args, 0),
    )

    result = CliRunner().invoke(main.cli, ["sync", command])

    assert result.exit_code == 0, result.output
    assert ran == imports


def test_failed_pull_is_printed(traning_data_dir, monkeypatch, capsys):
    monkeypatch.setattr(main, "_has_remote", lambda d: True)
    monkeypatch.setattr(
        main.subprocess,
        "run",
        lambda *a, **kw: subprocess.CompletedProcess(a, 1, b"", b"diverged"),
    )

    main._maybe_pull(traning_data_dir)

    assert "diverged" in capsys.readouterr().err


def test_sync_all_exits_nonzero_when_an_import_fails(traning_data_dir, monkeypatch):
    monkeypatch.setattr(garmin, "authenticate", lambda *a, **kw: None)
    monkeypatch.setattr(garmin, "fetch_new_activities", lambda *a, **kw: 0)
    monkeypatch.setattr(health, "check_server", lambda: False)
    monkeypatch.setattr(health, "fetch_inbox", lambda *a, **kw: 0)
    monkeypatch.setattr(
        main, "run_r_import", lambda cli, args, **kw: subprocess.CompletedProcess(args, 1)
    )

    result = CliRunner().invoke(main.cli, ["sync", "all"])

    assert result.exit_code == 1
    assert "Garmin R-import, Health R-import" in result.output
