"""Every notification the Python side composes: within the limit, Swedish, clean."""

import importlib
import re
from datetime import date, datetime
from pathlib import Path

import pytest
from traning_cli.garmin import download
from traning_cli.server import notify as notify_mod
from traning_cli.server import notify_cli
from traning_cli.server.coverage import Gaps
from traning_cli.server.gap_nag import build_message

app_mod = importlib.import_module("traning_cli.server.app")

# Em dash, spaced en dash, percent glued to its number, two spaces, enum leaks.
DEFECT = re.compile(
    r"\u2014|\s\u2013\s|\d%|  |\b(partial|minimal|NA|NULL)\b|\b(?i:idag|imorgon|imorron|igår|ikväll|imorse|inatt)\b"
)

LONG_NAME = "Mycket långt aktivitetsnamn " * 12
LOGIN = "Dec 28 21:00:01 host traning[1]: Authentication failed"
TRACE = "Dec 28 21:00:01 host traning[1]: " + "x" * 600


def check(text: str) -> None:
    assert notify_mod.notify_length(text) <= notify_mod.NOTIFY_MAX_CHARS, text
    assert not DEFECT.search(text), text


def test_the_limit_is_the_same_in_r():
    source = Path(__file__).parents[2] / "R" / "notify_fit.R"
    found = re.search(r"\.NOTIFY_MAX_CHARS <- (\d+)L", source.read_text(encoding="utf-8"))
    assert int(found[1]) == notify_mod.NOTIFY_MAX_CHARS


def test_length_counts_an_emoji_as_two():
    assert notify_mod.notify_length("å\U0001f534") == 3


@pytest.mark.parametrize("journal", ["", LOGIN, TRACE, "Dec 28 21:00:01 host r[2]: stopp"])
def test_unit_failure(journal):
    text = notify_cli._failure_message("traning-doctor.service", journal)
    check(text)
    assert "journalctl -u traning-doctor.service" in text


@pytest.mark.parametrize(
    "output",
    ["12:00 INFO x\nDone — fetched 1 new activities\n12:00 INFO Committed", "fetched 12", ""],
)
def test_timer_fetch_line(output):
    check(notify_mod.fetch_message(output))


@pytest.mark.parametrize("mailed", [False, True])
@pytest.mark.parametrize("lost_days", [0, 1, 4, 30])
@pytest.mark.parametrize("at_risk", [None, date(2026, 11, 30)])
def test_gap_reminder(lost_days, at_risk, mailed):
    gaps = Gaps(lost=[date(2026, 9, d + 1) for d in range(lost_days)], at_risk=at_risk)
    text = build_message(gaps, datetime(2026, 11, 30, 22, 0), short=True, mailed=mailed)
    if not (lost_days or at_risk):
        assert text is None
        return
    check(text)
    assert mailed or "mejl" not in text
    assert "Health Auto Export" in text or "i mejlet" in text
    if at_risk:
        assert text.startswith("Passen från 30 november")


def test_long_import_line_gives_way_to_the_insight():
    insight = "Tröskelpass. " * 18
    text = app_mod._compose_garmin_message("Import: 5 pass, 171 km totalt.", insight)
    assert text == insight


@pytest.mark.parametrize("name", ["Lunchpass", LONG_NAME])
def test_skipped_activity(monkeypatch, name):
    sent = []
    monkeypatch.setattr(notify_mod, "notify", lambda title, message: sent.append(message))
    download._notify_giveup(123456789, {"activityName": name, "startTimeGMT": "x"}, 3)
    check(sent[0])
