"""The 21:30 summary is corrected once when more of the day's sessions arrive."""

import json
import subprocess

import pytest
from click.testing import CliRunner
from traning_cli import main
from traning_cli.server import day_summary, state


@pytest.fixture
def sent(traning_data_dir, monkeypatch):
    """Collect what is sent instead of sending it."""
    messages: list[tuple[str, str]] = []
    monkeypatch.setattr(day_summary, "notify", lambda title, text: True)
    monkeypatch.setattr(
        day_summary,
        "log_notification",
        lambda trigger, title, text, ok: messages.append((trigger, text)),
    )
    return messages


def _r_says(monkeypatch, prosa, sessions):
    calls = []

    def run(cmd, **kw):
        calls.append(cmd)
        reply = json.dumps({"prosa": prosa, "sessions": sessions})
        return subprocess.CompletedProcess(cmd, 0, reply + "\n", "")

    monkeypatch.setattr(day_summary.subprocess, "run", run)
    return calls


def _summary_sent(sessions):
    state.update_notify_state(lambda s: state.mark_day_summary_sent(s, sessions))


def test_later_sessions_give_one_correction(sent, monkeypatch):
    _r_says(monkeypatch, "Inga pass har kommit in ännu.", 0)
    assert CliRunner().invoke(main.cli, ["insight", "day", "--push"]).exit_code == 0
    assert sent.pop() == ("day_summary", "Inga pass har kommit in ännu.")

    calls = _r_says(monkeypatch, "Rättad summering. Dagens pass: gång 2,0 km.", 1)
    assert day_summary.correct_day_summary() is True
    assert sent == [("day_summary_correction", "Rättad summering. Dagens pass: gång 2,0 km.")]
    assert calls[0][-2:] == [f"--date={state.load_notify_state()['date']}", "--correction"]

    _r_says(monkeypatch, "Dagens pass: gång 4,0 km (2 pass).", 2)
    assert day_summary.correct_day_summary() is False
    assert len(sent) == 1


@pytest.mark.parametrize("sessions", [1, 2])
def test_no_correction_without_more_sessions(sent, monkeypatch, sessions):
    _summary_sent(2)
    _r_says(monkeypatch, "Dagens pass: gång 2,1 km.", sessions)
    assert day_summary.correct_day_summary() is False
    assert sent == []


def test_r_is_not_run_before_the_summary_has_been_sent(sent, monkeypatch):
    calls = _r_says(monkeypatch, "Dagens pass: gång 2,0 km.", 1)
    assert day_summary.correct_day_summary() is False
    assert calls == []


def test_yesterday_is_not_corrected_after_midnight(sent, monkeypatch):
    _summary_sent(0)

    # Midnight passes while R renders.
    def run(cmd, **kw):
        monkeypatch.setattr(state, "_today_str", lambda: "2999-01-01")
        reply = json.dumps({"prosa": "Dagens pass: gång 2,0 km.", "sessions": 1})
        return subprocess.CompletedProcess(cmd, 0, reply, "")

    monkeypatch.setattr(day_summary.subprocess, "run", run)
    assert day_summary.correct_day_summary() is False
    assert sent == []
    assert day_summary.correct_day_summary() is False  # the state has rolled over


def test_failed_send_is_tried_again(sent, monkeypatch):
    _summary_sent(0)
    _r_says(monkeypatch, "Dagens pass: gång 2,0 km.", 1)
    monkeypatch.setattr(day_summary, "notify", lambda title, text: False)
    assert day_summary.correct_day_summary() is False
    monkeypatch.setattr(day_summary, "notify", lambda title, text: True)
    assert day_summary.correct_day_summary() is True


def test_a_failing_render_never_reaches_the_import(sent, monkeypatch):
    _summary_sent(0)
    monkeypatch.setattr(
        day_summary.subprocess,
        "run",
        lambda cmd, **kw: subprocess.CompletedProcess(cmd, 1, "", "x"),
    )
    assert day_summary.correct_day_summary() is False
