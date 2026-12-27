"""The dashboard: a static page and the data files that R builds.

Design: docs/dev/dashboard-rebuild-design.md. The routes have no API key; the
receiver is reachable on the tailnet only.
"""

import logging
from pathlib import Path

from fastapi import FastAPI
from starlette.middleware.gzip import GZipMiddleware
from starlette.staticfiles import StaticFiles

from ..settings import get_project_root, get_settings

log = logging.getLogger(__name__)


class _Files(StaticFiles):
    """StaticFiles that makes the browser ask before reusing a cached file."""

    async def check_config(self) -> None:
        """Answer 404, not 500, before the first build has made the directory."""

    def file_response(self, *args, **kwargs):
        response = super().file_response(*args, **kwargs)
        response.headers["Cache-Control"] = "no-cache"
        return response


def mount_dashboard(app: FastAPI, page_dir: Path | None = None) -> None:
    """Serve the page at /app/ and its data files at /app/data/."""
    app.add_middleware(GZipMiddleware, minimum_size=1000)
    try:
        data_dir = get_settings().get_data_dir()
    except OSError as err:
        log.warning("Dashboard data is not served: %s", err)
    else:
        # Mounted first: /app would otherwise catch /app/data/.
        app.mount(
            "/app/data",
            _Files(directory=data_dir / "cache" / "dashboard", check_dir=False),
            name="dashboard-data",
        )
    app.mount(
        "/app",
        _Files(directory=page_dir or get_project_root() / "app" / "dashboard", html=True),
        name="dashboard",
    )
