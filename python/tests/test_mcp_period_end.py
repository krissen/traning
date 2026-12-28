"""The end date a Vayu tool gets is the period's last day, and reaches R unshifted."""

from traning_cli.mcp import tools


def test_before_reaches_r_unchanged():
    for before in ("2026-03-31", "2026-03", "-2w"):
        assert tools._build_args("2026-01-01", before)["to"] == before


def test_compare_periods_sends_both_ends(monkeypatch):
    sent = []
    monkeypatch.setattr(tools, "r_report", lambda _f, args: sent.append(args) or {})
    tools.compare_periods("2026-01-01", "2026-01-31", "2026-02-01", "2026-02-28")
    assert [a["to"] for a in sent] == ["2026-01-31", "2026-02-28"]
