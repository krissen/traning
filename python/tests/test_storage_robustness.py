"""One broken file or item must not cost the rest of a delivery."""

import json

import pytest
from traning_cli.server import storage


def _metric(name, day):
    return {"name": name, "data": [{"date": f"{day} 07:00:00 +0100", "qty": 1, "source": "w"}]}


def test_corrupt_day_does_not_stop_other_days_or_metrics(tmp_path):
    broken = tmp_path / "kristian/health_export/canonical/heart_rate/2026-01-01.json"
    broken.parent.mkdir(parents=True)
    broken.write_text('{"samples": [')
    heart = _metric("heart_rate", "2026-01-01")
    heart["data"] += _metric("heart_rate", "2026-01-02")["data"]
    payload = {"data": {"metrics": [heart, _metric("step_count", "2026-01-01")]}}

    n, changed = storage.save_health_push(payload, tmp_path)

    assert n == 2
    assert sorted(f"{p.parent.name}/{p.name}" for p in changed) == [
        "heart_rate/2026-01-02.json",
        "step_count/2026-01-01.json",
    ]
    assert broken.read_text() == '{"samples": ['  # left for inspection


def test_push_where_nothing_can_be_saved_raises(tmp_path):
    broken = tmp_path / "kristian/health_export/canonical/heart_rate/2026-01-01.json"
    broken.parent.mkdir(parents=True)
    broken.write_text("{")

    with pytest.raises(OSError):
        storage.save_health_push(
            {"data": {"metrics": [_metric("heart_rate", "2026-01-01")]}}, tmp_path
        )


def test_interrupted_write_keeps_the_old_file(tmp_path, monkeypatch):
    storage.save_health_push({"data": {"metrics": [_metric("step_count", "2026-01-01")]}}, tmp_path)
    path = tmp_path / "kristian/health_export/canonical/step_count/2026-01-01.json"
    before = path.read_text()

    def boom(*_args):
        raise OSError("disk full")

    monkeypatch.setattr("traning_cli.fsutil.os.replace", boom)
    more = _metric("step_count", "2026-01-01")
    more["data"][0]["qty"] = 2
    with pytest.raises(OSError):
        storage.save_health_push({"data": {"metrics": [more]}}, tmp_path)

    assert path.read_text() == before
    assert list(path.parent.iterdir()) == [path]


def test_bad_workout_does_not_stop_the_others(tmp_path):
    good = {"name": "Running", "start": "2026-01-01 07:00:00 +0100"}
    bad = {"name": None, "start": "2026-01-01 08:00:00 +0100"}

    assert storage.save_workout_push({"data": {"workouts": [bad, good]}}, tmp_path) == 1
    files = list((tmp_path / "kristian/health_export/workouts").iterdir())
    assert [json.loads(f.read_text())["data"]["workouts"] for f in files] == [[good]]


def test_unreadable_sleep_file_is_not_deleted_by_a_consolidation(tmp_path):
    metrics = tmp_path / "kristian/health_export/metrics"
    metrics.mkdir(parents=True)
    broken = metrics / "sleep_analysis_2026-01-01_2026-01-02.json"
    broken.write_text("{")

    storage.save_health_push(
        {"data": {"metrics": [_metric("sleep_analysis", "2026-01-02")]}}, tmp_path
    )

    assert broken.read_text() == "{"


@pytest.mark.parametrize("name", ["../../escape", "/abs/path", "Step Count", "a.b", 7])
def test_metric_name_cannot_leave_the_data_dir(tmp_path, name):
    n, changed = storage.save_health_push(
        {"data": {"metrics": [_metric(name, "2026-01-01")]}}, tmp_path / "data"
    )

    assert (n, changed) == (0, [])
    assert not (tmp_path / "escape").exists()


@pytest.mark.parametrize("metric", ["step_count", "sleep_analysis"])
def test_sample_date_cannot_leave_the_data_dir(tmp_path, metric):
    group = {"name": metric, "data": [{"date": "../../../x", "qty": 1}]}

    storage.save_health_push({"data": {"metrics": [group]}}, tmp_path / "data")

    assert [p for p in tmp_path.rglob("*") if p.is_file()] == []


def test_workout_start_cannot_leave_the_data_dir(tmp_path):
    workout = {"name": "Run", "start": "/../../x"}

    storage.save_workout_push({"data": {"workouts": [workout]}}, tmp_path)

    (saved,) = [p for p in tmp_path.rglob("*") if p.is_file()]
    assert saved.parent == tmp_path / "kristian/health_export/workouts"


def _push_sleep(tmp_path, *samples):
    payload = {"data": {"metrics": [{"name": "sleep_analysis", "data": list(samples)}]}}
    storage.save_health_push(payload, tmp_path)
    (path,) = (tmp_path / "kristian/health_export/metrics").iterdir()
    return json.loads(path.read_text())["data"]["metrics"][0]["data"]


def test_finished_night_replaces_the_one_delivered_while_it_was_going_on(tmp_path):
    def night(hours, end, source="AutoSleep"):
        return {
            "date": "2026-12-12 00:00:00 +0100",
            "source": source,
            "totalSleep": hours,
            "sleepEnd": f"2026-12-12 {end}:00 +0100",
        }

    early, late, watch = night(5.8, "05:00"), night(9.2, "08:52"), night(6.4, "08:36", "Watch")
    assert _push_sleep(tmp_path, early) == [early]
    assert _push_sleep(tmp_path, late, watch) == [late, watch]
    # A shorter delivery afterwards (a nap, a cut window) does not undo it.
    assert _push_sleep(tmp_path, early) == [late, watch]


def test_a_sleep_segment_that_grew_is_replaced(tmp_path):
    def segment(hours):
        return {
            "startDate": "2026-12-12 04:00:00 +0100",
            "date": "2026-12-12 04:00:00 +0100",
            "value": "REM",
            "qty": hours,
            "source": "Watch",
        }

    _push_sleep(tmp_path, segment(0.2))
    assert _push_sleep(tmp_path, segment(0.5)) == [segment(0.5)]


def _segment(start, end, value="Sova", source="AutoSleep", hours=1.0):
    return {
        "startDate": f"{start}:00 +0100",
        "endDate": f"{end}:00 +0100",
        "date": f"{start}:00 +0100",
        "value": value,
        "qty": hours,
        "source": source,
    }


def _sleep_files(tmp_path):
    return {
        f.name: json.loads(f.read_text())["data"]["metrics"][0]["data"]
        for f in (tmp_path / "kristian/health_export/metrics").iterdir()
    }


def test_raw_sleep_is_stored_one_file_per_night(tmp_path):
    # An export from before, spanning both nights, is left as it is.
    old = tmp_path / "kristian/health_export/metrics/sleep_analysis_2026-12-01_2026-12-28.json"
    old.parent.mkdir(parents=True)
    old.write_text('{"data": {"metrics": [{"name": "sleep_analysis", "data": []}]}}')

    # Begun in the evening, after midnight, and in the morning: the night is
    # the day of waking, as the R parser counts it.
    first = _segment("2026-12-26 23:00", "2026-12-27 06:00")
    evening = _segment("2026-12-27 23:55", "2026-12-28 00:30")
    morning = _segment("2026-12-28 06:54", "2026-12-28 09:46")
    _push_sleeps(tmp_path, first, evening, morning)
    aggregated = {
        "date": "2026-12-28 00:00:00 +0100",
        "totalSleep": 3.3,
        "source": "AutoSleep",
    }
    _push_sleeps(tmp_path, aggregated)

    files = _sleep_files(tmp_path)
    assert files.pop(old.name) == []
    assert files == {
        "sleep_analysis_2026-12-27_2026-12-27.json": [first],
        "sleep_analysis_2026-12-28_2026-12-28.json": [evening, morning, aggregated],
    }


def test_an_unreadable_night_is_not_overwritten(tmp_path):
    metrics = tmp_path / "kristian/health_export/metrics"
    metrics.mkdir(parents=True)
    broken = metrics / "sleep_analysis_2026-01-02_2026-01-02.json"
    broken.write_text("{")
    good = _metric("sleep_analysis", "2026-01-03")["data"]

    _push_sleeps(tmp_path, *_metric("sleep_analysis", "2026-01-02")["data"], *good)

    assert broken.read_text() == "{"
    assert (metrics / "sleep_analysis_2026-01-03_2026-01-03.json").exists()


def _push_sleeps(tmp_path, *samples):
    payload = {"data": {"metrics": [{"name": "sleep_analysis", "data": list(samples)}]}}
    return storage.save_health_push(payload, tmp_path)


def test_of_two_equally_long_aggregates_the_earlier_end_is_kept(tmp_path):
    def aggregate(end):
        return {
            "date": "2026-12-28 00:00:00 +0100",
            "source": "Sleep Cycle",
            "totalSleep": 6,
            "sleepEnd": f"2026-12-28 {end} +0100",
        }

    early, late = aggregate("07:00:00"), aggregate("08:15:00")
    for i, deliveries in enumerate(([early, late], [late, early])):
        metrics = tmp_path / str(i)
        metrics.mkdir()
        for sample in deliveries:
            storage._save_sleep("sleep_analysis", "hr", [sample], metrics, [])
        (path,) = metrics.iterdir()
        assert json.loads(path.read_text())["data"]["metrics"][0]["data"] == [early]


def test_an_aggregate_with_sleep_is_kept_over_a_longer_time_in_bed(tmp_path):
    def aggregate(total, in_bed):
        return {
            "date": "2026-12-28 00:00:00 +0100",
            "source": "Sleep Cycle",
            "totalSleep": total,
            "inBed": in_bed,
        }

    bed, measured = aggregate(9, 9), aggregate(6.8, 8.4)
    for i, deliveries in enumerate(([bed, measured], [measured, bed])):
        metrics = tmp_path / str(i)
        metrics.mkdir()
        for sample in deliveries:
            storage._save_sleep("sleep_analysis", "hr", [sample], metrics, [])
        (path,) = metrics.iterdir()
        assert json.loads(path.read_text())["data"]["metrics"][0]["data"] == [measured]
