"""The receiver serves the dashboard page and the data files R has built."""

import importlib

import pytest
from fastapi.testclient import TestClient
from traning_cli.settings import get_settings

app_mod = importlib.import_module("traning_cli.server.app")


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
