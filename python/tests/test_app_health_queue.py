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
