"""Home Assistant notification helper."""

import json
import logging
import re
from datetime import datetime
from pathlib import Path

import requests

from ..settings import get_settings

log = logging.getLogger(__name__)

# The phone showed exactly the first 255 characters of a longer body (observed
# 2026-12-28; no vendor documentation states this figure). The R side keeps
# the same number in R/notify_fit.R.
NOTIFY_MAX_CHARS = 255


def notify_length(text: str) -> int:
    """Length in UTF-16 units, so that an emoji counts as two."""
    return len(text.encode("utf-16-le")) // 2


def first_fit(*wordings: str) -> str:
    """Return the first wording within the limit, else the last one.

    Order the wordings from fullest to shortest; the last must always fit.
    Nothing is ever cut.
    """
    for text in wordings:
        if notify_length(text) <= NOTIFY_MAX_CHARS:
            return text
    return wordings[-1]


def fetch_message(fetch_output: str) -> str:
    """The Garmin timer's "new activities" line, from the fetch command's output."""
    found = re.findall(r"fetched (\d+)", fetch_output)
    if not found:
        return "Garmin: nya aktiviteter hämtade."
    count = int(found[-1])
    noun = "ny aktivitet hämtad" if count == 1 else "nya aktiviteter hämtade"
    return f"Garmin: {count} {noun}."


def notify(title: str, message: str) -> bool:
    """Send a push notification via Home Assistant REST API.

    Requires HA_URL and HA_TOKEN environment variables.
    Returns True if notification was sent, False otherwise.
    Never raises — notification failure must not block data operations.
    """
    settings = get_settings()
    ha_url = settings.ha_url
    ha_token = settings.ha_token

    if notify_length(message) > NOTIFY_MAX_CHARS:
        log.warning("Avisering längre än %d tecken: %s", NOTIFY_MAX_CHARS, title)

    if not ha_token:
        log.debug("HA_TOKEN not set, skipping notification")
        return False

    try:
        resp = requests.post(
            f"{ha_url}/api/services/script/traning_notify",
            headers={
                "Authorization": f"Bearer {ha_token}",
                "Content-Type": "application/json",
            },
            json={"title": title, "message": message},
            timeout=5,
            verify=not ha_url.startswith("https://localhost"),
        )
        resp.raise_for_status()
        log.info("Avisering skickad: [%s] %s", title, message)
        return True
    except Exception as e:
        log.warning("Avisering misslyckades: [%s] %s — %s", title, message, e)
        return False


def log_notification(
    trigger: str,
    title: str,
    message: str,
    sent: bool,
    error: str | None = None,
) -> None:
    """Append notification event to JSONL log file.

    Log path: $TRANING_DATA/logs/notifications.jsonl
    Never raises — logging failure must not affect operation.
    """
    data_dir = get_settings().traning_data
    if not data_dir:
        return

    log_path = Path(data_dir) / "logs" / "notifications.jsonl"

    try:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        entry = {
            "ts": datetime.now().strftime("%Y-%m-%dT%H:%M:%S"),
            "trigger": trigger,
            "title": title,
            "message": message,
            "sent": sent,
        }
        if error:
            entry["error"] = error

        with open(log_path, "a") as f:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")
    except Exception:
        pass
