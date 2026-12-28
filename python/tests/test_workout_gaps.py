"""Workout coverage ledger, reminders and backfill."""

import importlib
import json
from datetime import date, datetime

import pytest
from fastapi.testclient import TestClient
from traning_cli.health import missing_workouts
from traning_cli.server import coverage, gap_nag

app_mod = importlib.import_module("traning_cli.server.app")
D = date(2026, 12, 9)


def _ledger(data_dir, since, covered=()):
    body = {"since": since.isoformat(), "covered": [d.isoformat() for d in covered]}
    (data_dir / coverage.LEDGER_FILENAME).write_text(json.dumps(body))


@pytest.mark.parametrize(
    ("push_day", "workout_days", "covers"),
    [
        (9, [8, 9], False),  # same day: later workouts may follow
        (10, [9, 10], True),
        (10, [], True),  # next day, nothing recorded
        (10, [5], False),  # manual export of an older day only
        (10, [5, 9], True),  # manual export that includes the day
        (11, [10], False),  # the December case: a day without a push
        (15, [14], False),
        (15, [9], True),  # manual export
        (15, [8, 10], False),  # exported days around it say nothing about it
    ],
)
def test_push_covers_day(push_day, workout_days, covers):
    workouts = [{"start": f"2026-12-{d:02d} 07:00:00 +0100"} for d in workout_days]
    assert (D in coverage.days_covered_by_push(workouts, date(2026, 12, push_day))) is covers


def test_malformed_start_is_ignored():
    days = coverage.days_covered_by_push([{"start": "?"}, {}], date(2026, 12, 10))
    assert days == {D}


def test_gaps_split_into_lost_and_at_risk(tmp_path):
    _ledger(tmp_path, date(2026, 12, 8), [date(2026, 12, 8)])
    ledger = coverage.load_ledger(tmp_path)
    assert coverage.find_gaps(ledger, date(2026, 12, 9)) == coverage.Gaps([], None)
    assert coverage.find_gaps(ledger, date(2026, 12, 10)) == coverage.Gaps([], D)
    assert coverage.find_gaps(ledger, date(2026, 12, 11)) == coverage.Gaps([D], date(2026, 12, 10))


def test_malformed_ledger_is_not_reset(tmp_path):
    path = tmp_path / coverage.LEDGER_FILENAME
    path.write_text("{")
    with pytest.raises(ValueError, match="malformed"):
        coverage.mark_covered(tmp_path, [D], date(2026, 12, 10))
    assert path.read_text() == "{"


def test_days_before_the_ledger_and_today_are_not_recorded(tmp_path):
    coverage.mark_covered(tmp_path, [], D)
    coverage.mark_covered(tmp_path, [date(2026, 12, 1), D, date(2026, 12, 10)], date(2026, 12, 10))
    assert coverage.load_ledger(tmp_path).covered == {D}


@pytest.fixture
def outbox(monkeypatch):
    sent = {"push": [], "mail": []}
    monkeypatch.setattr(gap_nag, "notify", lambda t, m: sent["push"].append(m) or True)
    monkeypatch.setattr(gap_nag, "log_notification", lambda *a: None)
    monkeypatch.setattr(gap_nag, "send_mail", lambda s, b: sent["mail"].append(b) or True)
    return sent


def test_nags_until_filled_then_closes_once(tmp_path, outbox):
    _ledger(tmp_path, D)
    for hour in (8, 10, 12, 20):
        gap_nag.run(tmp_path, datetime(2026, 12, 11, hour))
    assert len(outbox["push"]) == 4
    assert "9 december" in outbox["push"][0]
    assert len(outbox["mail"]) == 2  # 08 and 20

    coverage.mark_covered(tmp_path, [D], date(2026, 12, 11))
    gap_nag.run(tmp_path, datetime(2026, 12, 11, 21))
    assert outbox["push"][-1] == "Alla dagar med saknade pass är ifyllda."
    coverage.mark_covered(tmp_path, [date(2026, 12, 10)], date(2026, 12, 11))
    assert gap_nag.run(tmp_path, datetime(2026, 12, 12, 8)) is None
    assert len(outbox["push"]) == 5


def test_saveable_day_gets_one_late_push_and_nothing_else(tmp_path, outbox):
    _ledger(tmp_path, D)
    for hour in range(8, 23, 2):
        gap_nag.run(tmp_path, datetime(2026, 12, 10, hour))
    assert len(outbox["push"]) == 1
    assert "före midnatt" in outbox["push"][0]
    coverage.mark_covered(tmp_path, [D], date(2026, 12, 10))
    assert gap_nag.run(tmp_path, datetime(2026, 12, 10, 23)) is None
    assert outbox["mail"] == []


def test_failed_mail_is_retried_next_run(tmp_path, outbox, monkeypatch):
    _ledger(tmp_path, D)
    monkeypatch.setattr(gap_nag, "send_mail", lambda s, b: False)
    gap_nag.run(tmp_path, datetime(2026, 12, 11, 8))
    monkeypatch.setattr(gap_nag, "send_mail", lambda s, b: outbox["mail"].append(b) or True)
    gap_nag.run(tmp_path, datetime(2026, 12, 11, 10))
    assert len(outbox["mail"]) == 1


@pytest.mark.parametrize("address", [None, "runner@example.org"])
def test_push_never_points_at_a_mail_that_did_not_arrive(tmp_path, monkeypatch, address):
    pushes = []
    monkeypatch.setattr(gap_nag, "notify", lambda t, m: pushes.append(m) or True)
    monkeypatch.setattr(gap_nag, "log_notification", lambda *a: None)
    if address:
        monkeypatch.setenv("TRANING_ALERT_EMAIL", address)
    else:
        monkeypatch.delenv("TRANING_ALERT_EMAIL", raising=False)

    def no_sendmail(*args, **kwargs):
        raise OSError("no sendmail")

    monkeypatch.setattr(gap_nag.subprocess, "run", no_sendmail)
    _ledger(tmp_path, date(2026, 11, 1))
    for hour in (8, 22):
        gap_nag.run(tmp_path, datetime(2026, 12, 11, hour))

    for text in pushes:
        assert "mejl" not in text
        assert "Health Auto Export" in text
        assert "mellan 1 november och 9 december" in text
    assert pushes[1].startswith("Passen från 10 december")


def test_push_points_at_the_mail_only_for_days_it_listed(tmp_path, outbox):
    _ledger(tmp_path, date(2026, 11, 1))
    gap_nag.run(tmp_path, datetime(2026, 12, 11, 20))
    assert "i mejlet" in outbox["push"][-1]
    # A further day is lost before the next mail is due.
    gap_nag.run(tmp_path, datetime(2026, 12, 12, 0))
    assert len(outbox["mail"]) == 1
    assert "mejl" not in outbox["push"][-1]


def test_silent_without_a_ledger(tmp_path, outbox):
    assert gap_nag.run(tmp_path, datetime(2026, 12, 11, 8)) is None


def test_mail_goes_to_the_configured_address(monkeypatch):
    calls = []
    monkeypatch.setenv("TRANING_ALERT_EMAIL", "runner@example.org")
    monkeypatch.setattr(gap_nag.subprocess, "run", lambda *a, **kw: calls.append((a, kw)))
    assert gap_nag.send_mail("Ämne", "Gång")
    (args,), kwargs = calls[0]
    assert args == ["sendmail", "-t"]
    assert b"To: runner@example.org" in kwargs["input"]


def test_no_mail_without_an_address(monkeypatch):
    monkeypatch.delenv("TRANING_ALERT_EMAIL", raising=False)
    assert gap_nag.send_mail("Ämne", "Gång") is False


class _Date(date):
    @classmethod
    def today(cls):
        return cls(2026, 12, 11)


@pytest.fixture
def receiver(traning_data_dir, monkeypatch):
    """Route the backfill client's requests into the real FastAPI app."""
    monkeypatch.setenv("TRANING_API_KEY", "k")
    monkeypatch.setattr(app_mod, "commit_health_data", lambda **kw: True)
    monkeypatch.setattr(app_mod, "_schedule_workouts_import", lambda n: None)
    client = TestClient(app_mod.create_app())
    # After create_app(): FastAPI resolves the annotations there, and needs
    # the real ``date`` for them.
    monkeypatch.setattr(app_mod, "date", _Date)

    def request(method, url, timeout, **kw):
        return client.request(method, url, **kw)

    monkeypatch.setattr(missing_workouts.requests, "request", request)
    return missing_workouts.Receiver("http://testserver", "k")


def _workout(clock, identifier="com.apple.health.X"):
    return {
        "name": "Utomhus Gång",
        "start": f"2026-12-09 {clock} +0100",
        "source": {"identifier": identifier},
    }


def test_push_updates_the_ledger_but_backfill_does_not(receiver, traning_data_dir):
    _ledger(traning_data_dir, D)
    receiver.send(_workout("07:00:00"))
    assert receiver.lost_days() == [D]
    missing_workouts.requests.request(
        "POST",
        "http://testserver/v1/workouts",
        headers={"X-API-Key": "k"},
        timeout=1,
        json={"data": {"workouts": [_workout("07:00:00")]}},
    )
    assert receiver.lost_days() == []


@pytest.mark.parametrize("dry_run", [True, False])
def test_fill_gaps_sends_only_what_is_missing(receiver, traning_data_dir, monkeypatch, dry_run):
    _ledger(traning_data_dir, D)
    receiver.send(_workout("07:00:00"))
    phone = [
        _workout("07:00:00"),
        _workout("19:04:38"),
        _workout("12:00:00", "com.garmin.connect.mobile"),
    ]
    monkeypatch.setattr(missing_workouts.hae_mcp, "init", lambda token: None)
    monkeypatch.setattr(
        missing_workouts.hae_mcp, "call", lambda n, a, timeout: {"data": {"workouts": phone}}
    )
    n = missing_workouts.fill_gaps(receiver, "t", [], dry_run=dry_run, echo=lambda s: None)
    assert n == 1
    assert receiver.stored_starts(D) == ({"070000"} if dry_run else {"070000", "190438"})
    assert receiver.lost_days() == ([D] if dry_run else [])


def test_failed_fetch_leaves_the_day_open(receiver, traning_data_dir, monkeypatch):
    _ledger(traning_data_dir, D)
    replies = iter([{"data": {"workouts": [_workout("19:04:38")]}}, {"data": {"workouts": []}}])
    monkeypatch.setattr(missing_workouts.hae_mcp, "init", lambda token: None)
    monkeypatch.setattr(missing_workouts.hae_mcp, "call", lambda n, a, timeout: next(replies))
    with pytest.raises(RuntimeError, match="expected one workout"):
        missing_workouts.fill_gaps(receiver, "t", [], echo=lambda s: None)
    assert receiver.lost_days() == [D]


def test_undelivered_closing_push_is_retried(tmp_path, outbox, monkeypatch):
    state_file = tmp_path / gap_nag.STATE_FILENAME
    state_file.write_text('{"open": true}')
    _ledger(tmp_path, date(2026, 1, 1), covered=[date(2026, 1, 1)])
    monkeypatch.setattr(gap_nag, "notify", lambda t, m: False)

    gap_nag.run(tmp_path, datetime(2026, 1, 2, 12))

    assert state_file.exists()
