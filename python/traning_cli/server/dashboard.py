"""The dashboard: a static page and the data files that R builds.

Design: docs/dev/dashboard-rebuild-design.md. The routes have no API key; the
receiver is reachable on the tailnet only. /app/race is the one route that runs R,
through the warm bridge of the MCP server.
"""

import logging
import math
from datetime import date, timedelta
from pathlib import Path

from fastapi import FastAPI, HTTPException
from starlette.middleware.gzip import GZipMiddleware
from starlette.responses import RedirectResponse
from starlette.staticfiles import StaticFiles

from ..mcp.r_bridge import _run_r
from ..settings import get_project_root, get_settings

log = logging.getLogger(__name__)

RACE_DAYS_AHEAD = 730
RACE_KM = (1.0, 200.0)
RACE_WEEKS = (1, 4)


def _invalid(message: str) -> HTTPException:
    return HTTPException(status_code=422, detail=message)


def _race_args(race_date: str, distance: str, weeks: str) -> dict:
    """The form as a date, a number and a whole number; no other text reaches R."""
    today = date.today()
    last = today + timedelta(days=RACE_DAYS_AHEAD)
    try:
        day = date.fromisoformat(race_date)
    except ValueError:
        raise _invalid("Ange tävlingsdagen som ett datum, ÅÅÅÅ-MM-DD.") from None
    if not today <= day <= last:
        raise _invalid(f"Tävlingsdagen måste ligga mellan {today} och {last}.")
    try:
        km = float(distance.replace(",", "."))
    except ValueError:
        km = math.nan
    if not RACE_KM[0] <= km <= RACE_KM[1]:
        raise _invalid(f"Distansen måste vara ett tal mellan {RACE_KM[0]:g} och {RACE_KM[1]:g} km.")
    allowed = [str(n) for n in range(RACE_WEEKS[0], RACE_WEEKS[1] + 1)]
    if weeks not in allowed:
        raise _invalid(
            f"Nedtrappningen måste vara {RACE_WEEKS[0]} till {RACE_WEEKS[1]} hela veckor."
        )
    return {"race_date": day.isoformat(), "distance_km": km, "taper_weeks": int(weeks)}


def race(race_date: str = "", distance: str = "", weeks: str = "") -> dict:
    """Taper plan and race readiness, from report_race() in R."""
    args = _race_args(race_date, distance, weeks)
    out = _run_r("report_race", args, timeout=120)
    if out.get("type") != "data":
        log.error("report_race failed: %s", out.get("message"))
        raise HTTPException(status_code=502, detail="Beräkningen i R misslyckades.")
    return out["data"]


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
    # The site's address without a path leads to the page.
    app.get("/", include_in_schema=False)(lambda: RedirectResponse("/app/"))
    # A plain function: FastAPI runs it in a thread while R works.
    app.get("/app/race")(race)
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
