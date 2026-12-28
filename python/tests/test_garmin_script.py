"""scripts/garmin_fetch_import.sh must fail loudly and stay quiet about it."""

import shutil
import subprocess
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "garmin_fetch_import.sh"


def _stub(path: Path, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)


@pytest.mark.parametrize(
    ("fetch", "r_import", "code", "notified"),
    [
        ("echo 'Error: Authentication failed'; exit 1", "exit 0", 1, False),
        ("echo 'Done — fetched 1 new activities'", "echo boom; exit 1", 1, False),
        ("echo 'Done — fetched 0 new activities'", "exit 1", 0, False),
        ("echo 'Done — fetched 1 new activities'", "echo nothing", 0, True),
    ],
)
def test_exit_code_and_notification(tmp_path, fetch, r_import, code, notified):
    script = tmp_path / "scripts" / SCRIPT.name
    script.parent.mkdir()
    shutil.copy(SCRIPT, script)
    venv = tmp_path / "python" / ".venv" / "bin"
    _stub(venv / "traning", fetch)
    # The inline `-c` programs send; the `-m` call only ends a login alert.
    _stub(venv / "python", f'[ "$1" = -c ] && echo called >> {tmp_path}/notified; true')
    _stub(tmp_path / "bin" / "Rscript", r_import)

    result = subprocess.run(
        ["bash", str(script)],
        env={"PATH": f"{tmp_path}/bin:/usr/bin:/bin"},
        capture_output=True,
    )

    assert result.returncode == code
    assert (tmp_path / "notified").exists() is notified


@pytest.mark.parametrize(("fetched", "corrects"), [(1, True), (0, False)])
def test_a_new_session_may_correct_the_day_summary(tmp_path, fetched, corrects):
    script = tmp_path / "scripts" / SCRIPT.name
    script.parent.mkdir()
    shutil.copy(SCRIPT, script)
    venv = tmp_path / "python" / ".venv" / "bin"
    _stub(
        venv / "traning",
        f'echo "$*" >> {tmp_path}/calls; echo "Done — fetched {fetched} new activities"',
    )
    _stub(venv / "python", "true")
    _stub(tmp_path / "bin" / "Rscript", "echo nothing")

    subprocess.run(["bash", str(script)], env={"PATH": f"{tmp_path}/bin:/usr/bin:/bin"}, check=True)

    calls = (tmp_path / "calls").read_text().splitlines()
    assert ("insight day --correct" in calls) is corrects


def test_import_notification_ignores_warnings(tmp_path):
    script = tmp_path / "scripts" / SCRIPT.name
    script.parent.mkdir()
    shutil.copy(SCRIPT, script)
    venv = tmp_path / "python" / ".venv" / "bin"
    _stub(venv / "traning", "echo 'Done — fetched 1 new activities'")
    _stub(
        venv / "python", f'[ "$1" = -c ] && echo "$TRANING_NOTIFY_MSG" >> {tmp_path}/notified; true'
    )
    _stub(
        tmp_path / "bin" / "Rscript",
        "echo 'Import: 1 pass'; echo 'Warning: import of x failed' >&2",
    )

    result = subprocess.run(
        ["bash", str(script)],
        env={"PATH": f"{tmp_path}/bin:/usr/bin:/bin"},
        capture_output=True,
        text=True,
    )

    notified = (tmp_path / "notified").read_text()
    assert "Import garmin: Import: 1 pass" in notified
    assert "Warning" not in notified
    assert "Warning: import of x failed" in result.stderr
