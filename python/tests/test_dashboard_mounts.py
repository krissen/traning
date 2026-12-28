"""The receiver serves the dashboard page and the data files R has built."""

import importlib
from datetime import date, timedelta

import pytest
from fastapi.testclient import TestClient
from traning_cli.settings import get_settings

app_mod = importlib.import_module("traning_cli.server.app")
dashboard_mod = importlib.import_module("traning_cli.server.dashboard")


@pytest.fixture
def client(traning_data_dir):
    # No lifespan: nothing here needs the pending-import resume.
    return TestClient(app_mod.create_app()), traning_data_dir / "cache" / "dashboard"


def test_page_is_served_without_api_key(client):
    http, _ = client
    for path in ("/app", "/app/"):
        resp = http.get(path)
        assert resp.status_code == 200
        assert 'src="app.js"' in resp.text
    assert resp.headers["cache-control"] == "no-cache"


def test_the_site_root_leads_to_the_page(client):
    http, _ = client
    response = http.get("/", follow_redirects=False)
    assert response.status_code == 307
    assert response.headers["location"] == "/app/"


def test_data_is_404_before_the_first_build_and_served_after(client):
    http, out = client
    assert http.get("/app/data/meta.json").status_code == 404
    assert not out.exists()

    out.mkdir(parents=True, exist_ok=True)
    (out / "overview.json").write_text('{"pad": "' + "x" * 2000 + '"}')
    resp = http.get("/app/data/overview.json")
    assert resp.status_code == 200
    assert resp.headers["cache-control"] == "no-cache"
    assert resp.headers["content-encoding"] == "gzip"

    again = http.get("/app/data/overview.json", headers={"If-None-Match": resp.headers["etag"]})
    assert again.status_code == 304
    assert again.headers["cache-control"] == "no-cache"


def test_api_still_needs_its_key(client, monkeypatch):
    monkeypatch.setenv("TRANING_API_KEY", "k")
    get_settings.cache_clear()  # building the app has already read the environment
    http, _ = client
    assert http.get("/v1/status").status_code == 401


def test_race_passes_only_parsed_values_to_r(client, monkeypatch):
    http, _ = client
    calls = []
    monkeypatch.setattr(
        dashboard_mod,
        "_run_r",
        lambda func, args, **_: calls.append((func, args)) or {"type": "data", "data": {"a": 1}},
    )
    day = (date.today() + timedelta(days=30)).isoformat()

    resp = http.get("/app/race", params={"race_date": day, "distance": "21,1", "weeks": "2"})
    assert (resp.status_code, resp.json()) == (200, {"a": 1})
    assert calls == [("report_race", {"race_date": day, "distance_km": 21.1, "taper_weeks": 2})]


@pytest.mark.parametrize(
    ("field", "value", "word"),
    [
        ("race_date", "2001-01-01", "Tävlingsdagen"),
        ("race_date", "system('x')", "datum"),
        ("distance", "nan", "Distansen"),
        ("distance", "0,5", "Distansen"),
        ("distance", "lång", "Distansen"),
        ("weeks", "5", "Nedtrappningen"),
        ("weeks", "2.5", "Nedtrappningen"),
    ],
)
def test_race_refuses_bad_input_in_swedish(client, monkeypatch, field, value, word):
    http, _ = client
    monkeypatch.setattr(dashboard_mod, "_run_r", lambda *a, **k: pytest.fail("R was called"))
    query = {"race_date": date.today().isoformat(), "distance": "10", "weeks": "2", field: value}

    resp = http.get("/app/race", params=query)
    assert resp.status_code == 422
    assert word in resp.json()["detail"]


def test_race_reports_a_failed_r_call(client, monkeypatch):
    http, _ = client
    monkeypatch.setattr(dashboard_mod, "_run_r", lambda *a, **k: {"type": "error", "message": "x"})
    query = {"race_date": date.today().isoformat(), "distance": "10", "weeks": "1"}
    assert http.get("/app/race", params=query).status_code == 502
