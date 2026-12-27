"""Health files stay queued until their import has succeeded."""

import importlib
import json
import subprocess

import pytest
from traning_cli.server import state

app_mod = importlib.import_module("traning_cli.server.app")


@pytest.fixture(autouse=True)
def _queue(monkeypatch, traning_data_dir):
    monkeypatch.setattr(app_mod, "_pending_files", set())
    monkeypatch.setattr(app_mod, "_inflight_files", [])
    monkeypatch.setattr(app_mod, "_pending_timer", None)
    monkeypatch.setattr(app_mod, "notify", lambda *a: True)


def _queued_file(tmp_path, name="a.json"):
    f = tmp_path / name
    f.write_text("{}")
    app_mod._pending_files.add(str(f))
    return str(f)


def _helper(returncode, stdout):
    return lambda *a, **kw: subprocess.CompletedProcess(a, returncode, stdout, "boom")


@pytest.mark.parametrize(
    "run",
    [
        _helper(1, ""),
        _helper(0, json.dumps({"kind": "error", "error": "trasig fil"})),
    ],
)
def test_failed_import_keeps_files(tmp_path, monkeypatch, run):
    path = _queued_file(tmp_path)
    monkeypatch.setattr(app_mod.subprocess, "run", run)

    app_mod._flush_pending_health()

    assert app_mod._pending_files == {path}
    assert state.load_pending_state()["pending_files"] == [path]


def test_successful_import_drains_queue_and_skips_vanished_files(tmp_path, monkeypatch):
    path = _queued_file(tmp_path)
    app_mod._pending_files.add(str(tmp_path / "gone.json"))
    seen = []

    def run(cmd, **kw):
        seen.append(cmd[2])
        # Still on disk while the import runs, so a restart would resume it.
        assert state.load_pending_state()["pending_files"] == [path]
        return subprocess.CompletedProcess(cmd, 0, "", "")

    monkeypatch.setattr(app_mod.subprocess, "run", run)

    app_mod._flush_pending_health()

    assert seen == [f"--files={path}"]
    assert app_mod._pending_files == set()
    assert state.load_pending_state()["pending_files"] == []


def test_file_changed_during_import_stays_queued(tmp_path, monkeypatch):
    path = _queued_file(tmp_path)

    def run(cmd, **kw):
        app_mod._pending_files.add(path)  # a new push touched the same day
        return subprocess.CompletedProcess(cmd, 0, "", "")

    monkeypatch.setattr(app_mod.subprocess, "run", run)

    app_mod._flush_pending_health()

    assert app_mod._pending_files == {path}


@pytest.mark.parametrize("sent", [True, False])
@pytest.mark.parametrize(
    ("reply", "key", "expected"),
    [
        ({"kind": "readiness", "prosa": "Pigg."}, "morning_sent", True),
        (
            {"kind": "update", "prosa": "HRV.", "trigger": "tier1", "tier1_metric": "hrv"},
            "afternoon_updates_sent",
            ["hrv"],
        ),
    ],
)
def test_state_is_marked_only_when_the_notification_went_out(
    tmp_path, monkeypatch, sent, reply, key, expected
):
    _queued_file(tmp_path)
    monkeypatch.setattr(app_mod, "notify", lambda *a: sent)
    monkeypatch.setattr(app_mod.subprocess, "run", _helper(0, json.dumps(reply)))

    app_mod._flush_pending_health()

    assert state.load_notify_state()[key] == (expected if sent else state.empty_state()[key])


def test_day_summary_flag_set_during_an_import_survives(tmp_path, monkeypatch):
    _queued_file(tmp_path)

    def run(cmd, **kw):
        state.update_notify_state(state.mark_day_summary_sent)  # the 21:30 timer
        reply = json.dumps({"kind": "readiness", "prosa": "Pigg."})
        return subprocess.CompletedProcess(cmd, 0, reply, "")

    monkeypatch.setattr(app_mod.subprocess, "run", run)

    app_mod._flush_pending_health()

    saved = state.load_notify_state()
    assert saved["morning_sent"] and saved["day_summary_sent"]
