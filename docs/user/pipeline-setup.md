# Automated Data Pipeline — Setup & Operations

## Overview

The pipeline runs on **kailash** (Arch Linux server) and automatically collects:

1. **Health data** from iPhone via Health Auto Export (HAE) app → FastAPI receiver
2. **Garmin activities** via a systemd timer that fetches from Garmin Connect
   every 15 minutes (06–23)

Data is committed to `traning-data` git repo on kailash, pushed to GitHub daily,
and pulled to kedar for R analysis.

```
anandavani (iPhone)          kailash (Arch Linux)           kedar (Mac)
┌─────────────┐      ┌──────────────────────────┐     ┌─────────────┐
│ HAE app     │─POST─│ FastAPI :8421             │     │ Development │
│             │      │  /v1/health → metrics/    │     │             │
│             │      │  /v1/workouts → workouts/ │     │             │
│ Garmin watch│      │                           │     │             │
│ → Connect   │      │ systemd timer (15 min) →  │     │             │
│             │      │  traning fetch garmin     │     │             │
└─────────────┘      │                           │     │             │
                     │ git push daily → GitHub ──│─────│→ git pull   │
                     └──────────────────────────┘     └─────────────┘
```

> **Note:** The Garmin trigger was previously a Strava webhook (Garmin →
> Strava → Home Assistant → `POST /v1/trigger/garmin`). Strava moved its
> API behind a paid subscription in 2026, so that path was retired; the
> systemd timer is now the sole trigger. The `/v1/trigger/garmin`
> endpoint still exists and can be called manually.

## Daily operations

### Normal — everything is automatic

Nothing to do. Kailash collects data, runs R import automatically
(rebuilds summaries.RData and health_daily.RData), and pushes to
GitHub at 03:00.

### Get new data on kedar

```bash
traning pull                  # git pull from GitHub
traning import health         # R-parse new HAE files
traning import garmin         # R-parse new TCX files
# or:
traning sync all              # pull + import everything
```

### Seed kailash cache from kedar

After major import changes (e.g., reimport from scratch), build
the cache on kedar (fast) and copy to kailash:

```bash
# Garmin (summaries):
Rscript inst/cli.R --import
scp ~/Documents/traning-data/cache/summaries.RData kailash:~/dokument/traning-data/cache/
ssh kailash "cd ~/dev/traning && Rscript inst/cli.R --import"   # picks up only new files

# Health:
Rscript inst/cli.R --import-health --force
scp ~/Documents/traning-data/cache/health_daily.RData kailash:~/dokument/traning-data/cache/
# Do NOT copy health_import_manifest.json — it contains kedar-specific
# mtime values. Kailash builds its own manifest on next import.
ssh kailash "cd ~/dev/traning && Rscript inst/cli.R --import-health"
```

### Import metric filter

By default, only the 23 actively used metrics are imported into the
health cache. High-volume metrics are skipped to keep import fast (~5s
instead of ~60s on kailash), except where the canonical file carries a
precomputed daily total, which makes inclusion nearly free.

To add a metric to the import:

1. Add it to `.import_metrics` in `R/health_export.R`
2. Run `Rscript inst/cli.R --import-health --force`

Canonical files for all metrics are always saved to disk — no data is
lost by the filter.

### Deploy code changes

```bash
# 1. Develop and test locally
traning serve                 # local FastAPI on :8421

# 2. Commit and push
git push origin master

# 3. Deploy to kailash
bash python/traning_cli/server/deploy/deploy.sh code
```

### Garmin token refresh (~once/year)

```bash
# 1. Re-authenticate locally (opens browser)
traning fetch garmin --reauth --dry-run

# 2. Copy tokens to kailash
bash python/traning_cli/server/deploy/deploy.sh tokens
```

### Change credentials

```bash
# 1. Edit local copy (gitignored)
vim python/traning_cli/server/deploy/traning-env.local

# 2. Deploy to kailash
bash python/traning_cli/server/deploy/deploy.sh secrets
```

### Troubleshooting

A failed unit is reported through `traning-notify@`. A Garmin login failure is reported when it starts, then at most every six hours, and once more when the login works again. The state is `$TRANING_DATA/.garmin_login_alert.json`; delete it to be alerted again at the next run.

The 21:30 day summary is sent again once, starting with "Rättad summering.", if more of the day's sessions are imported before midnight. It is logged as `day_summary_correction`. The rules are in `docs/dev/notify-stance.md`.

```bash
# Service status (start here)
bash python/traning_cli/server/deploy/deploy.sh status

# Specific logs
ssh kailash 'sudo journalctl -u traning-receiver --since "1h ago"'
ssh kailash 'sudo journalctl -u traning-garmin --since "24h ago"'
ssh kailash 'sudo systemctl list-timers traning-*'

# Notifications — what was sent? (notification log, preferred)
ssh kailash 'cat ~/dokument/traning-data/logs/notifications.jsonl | python -m json.tool'
ssh kailash 'tail -5 ~/dokument/traning-data/logs/notifications.jsonl'

# Notifications — systemd journal (fallback)
ssh kailash 'sudo journalctl -u traning-receiver --since "24h ago" | grep "Avisering"'

# Garmin timer — recent fetch runs (new activities picked up?)
ssh kailash 'sudo journalctl -u traning-garmin --since "24h ago" | grep -iE "new activit|Done"'

# Data repo — what was actually saved?
ssh kailash 'cd ~/dokument/traning-data && git log --since="24 hours ago" --format="%ai %s"'

# Manual Garmin fetch on kailash
ssh kailash 'TRANING_DATA=~/dokument/traning-data ~/dev/traning/python/.venv/bin/traning fetch garmin -v'

# Test FastAPI over Tailscale
curl http://100.93.126.68:8421/health
curl -H "X-API-Key: <key>" http://100.93.126.68:8421/v1/status
```

## HAE configuration (iPhone)

Four automations in Health Auto Export app on anandavani. Automation
names are as the app shows them. Metric and period names are given as the
exported configuration stores them, with the Swedish label from the
app's own `sv.lproj/Localizable.strings` in parentheses. The metric
picker can use a different key than the stored name: Basal Energy Burned
is listed as "Vila energigivande" (key Resting Energy).

1. **Exportera metrics:** health metrics, period "Today" (Idag), minute
   (Minuter) aggregation, every 3 hours. REST API POST to
   `http://100.93.126.68:8421/v1/health`.
2. **Exportera workouts:** period "Default" (since 2026-10-21; "Today" before), routes and workout metadata on, metadata interval "Seconds" (since 2026-10-11; "Minutes" before). REST API POST to `http://100.93.126.68:8421/v1/workouts`. "Default" covers yesterday and today, so a workout is lost if no push arrives later the same day or on the following day (see `docs/dev/incidents/2026-10-21-workouts-today-window-gap.md`). Missing days trigger reminders, see "Missing workout days" below.
3. **Vätska:** Alcohol Consumption (Alkoholkonsumtion) and Dietary Energy
   (Dietär Energi) only, period "Previous 7 Days" (Föregående 7 Dagar),
   same aggregation, every 5 hours. POST to
   `http://100.93.126.68:8421/v1/health` (no parameter, see below).
4. **Backsync:** Resting Heart Rate (Vilo hjärtfrekvens), Heart Rate (Puls),
   Heart Rate Variability (Hjärtfrekvensvariabilitet), Step Count
   (Stegräkning), Active Energy (Aktiv energi) and Basal Energy Burned
   (Vila energigivande), period "Yesterday" (Igår), same aggregation,
   every 12 hours. POST to `http://100.93.126.68:8421/v1/health` with the
   extra header `authoritative: day` (in the automation's key/value
   field), or equivalently the URL `…/v1/health?authoritative=day`.

All with header `X-API-Key: <key from traning-env.local>`, and a request
timeout of 300 s. The largest pushes are a few MB (a day of workouts at
second resolution) and upload in seconds, so a run still going after five
minutes is stuck, not slow; a longer timeout only delays noticing it.

Two things to watch after the 2026-10-11 changes:

- **Workouts at second resolution.** In HAE 10.0.4 the per-workout
  cumulative queries (energy, distance, steps) can stall or be cancelled
  at second resolution (Lybron/health-auto-export#78). If workouts stop
  arriving (`grep "Received .* workouts"` in the receiver journal), set the
  metadata interval back to "Minutes". Heart rate at full resolution for
  a session can still be fetched with `get_health_metrics` and
  `aggregate=false`.
- **Unchanged data is not re-sent.** A manual run shortly after an
  automatic one may deliver only the metrics that changed in between
  (Backsync on 2026-10-11 17:42 sent two of six). An absent push right
  after another is therefore not by itself a failure.

Why the extra two: "Today" only ever exports the current day. iOS pushes
sparsely, so everything after the day's last push was lost for good, and
so were samples entered the next day with an earlier timestamp
(DrinkControl's back-dated drinks). "Since Last Sync" is no alternative:
it anchors on the sample timestamp and permanently misses back-dated
samples (Lybron/health-auto-export#61).

Why `authoritative: day` (header or URL parameter): a "Today" push can catch a minute before the
watch has delivered it in full, and the later whole-day push then carries
a revised aggregate for the same minute. The ordinary merge is
append-only and would keep both, summing a step or energy minute twice.
With it, each (metric, day, source) the push covers replaces
what is stored, as `traning import canonical --replace-source-days` does
for a manual fetch. The receiver logs `Push markerad som hela dygn` for
such a push; if that line is missing after a Backsync run, the header or
parameter did not arrive. Put it only on automations whose period is
whole past days; on a "Today" automation it would replace a full day
with a partial one. An unknown value, in either place, is rejected with
422.

Verified for Backsync: its first push (2026-10-11 16:32) touched only
2026-10-10, and heart rate for that day then ran 00:04–23:59, so
"Yesterday" is a whole calendar day. Not verified for Vätska: whether
"Previous 7 Days" starts at midnight cannot be read off alcohol data
with one sample a day, and a window starting mid-day would make the
replacement wipe the earlier samples of its oldest day. Vätska therefore
stays on the append-only merge, which suffices there: an unchanged day
re-pushed is deduplicated, and only a drink edited after a push would
leave its old minute beside the new one.

The receiver is intended to be Tailscale-only on kailash. If you later move
the HAE client off tailnet, change `TRANING_RECEIVER_HOST` in
`/etc/traning/env` and redeploy the units from the repo.

### Sleep, raw segments (to be set up)

The automations above send sleep as one total per source and night. That
export leaves out AutoSleep
([which source describes a night](../dev/sleep-sources.md)). A separate
automation sends the segments themselves. Keep "Exportera metrics" as it
is.

New automation, type REST API, format JSON:

| Field | Value |
|-------|-------|
| Name | Sömn rå |
| URL | `http://100.93.126.68:8421/v1/health` (no parameter) |
| HTTP header | `X-API-Key` with the key from `traning-env.local` |
| Request timeout | 300 s |
| Data type | Health Metrics, only Sleep Analysis (Sömnanalys) |
| Export version | 2 |
| Period | Default (yesterday and today) |
| Summarize Data (Sammanfatta data) | off |
| Batch requests | off |
| Sync frequency | every hour |

"Default" starts at midnight yesterday, so it sends only part of the
night before last. That is harmless: the receiver adds to what it has and
never removes.

Tap "Run Now", then look at the receiver log:

```bash
ssh kailash 'sudo journalctl -u traning-receiver --since "10 min ago" | grep sleep_analysis'
```

Each night is one line:

```text
sleep_analysis 2026-12-28: 113 inkomna, 115 totalt (113 råa segment, 2 aggregat; källor: Apple Watch för Kristian, AutoSleep, Sleep Cycle)
```

"råa segment" above zero means it works. If a night only gets aggregates,
the app has kept `aggregateSleep: true` although Summarize Data is off,
which has happened before
([Lybron/health-auto-export#51](https://github.com/Lybron/health-auto-export/issues/51)).
There is no switch for it: export the automation's configuration, change
`"aggregateSleep": true` to `"aggregateSleep": false`, import the file and
run again. Check this after every change to the automation in the app.

### Recordings on the wrong session

`traning doctor run --check recordings` compares the first time stamp of every per-second recording with the session it is stored on. A recording on the wrong session gives that session another one's heart-rate zones and decoupling, without any error. R corrects this in memory each time it reads the cache; `Rscript scripts/myruns_pairing.R [CACHE_DIR] --apply` corrects the files (without `--apply` it only reports). Run `Rscript inst/cli.R --repair` afterwards to read in recordings that are missing altogether.

### Running the freshness check from a dev machine

`traning doctor run --check freshness` asks the receiver when each flow
last delivered. On kailash the API key comes from `/etc/traning/env`, so
it just works. Elsewhere, set `TRANING_RECEIVER_HOST`,
`TRANING_RECEIVER_PORT` and `TRANING_API_KEY` in `.Renviron` (see
`.Renviron.example`) with the key from `/etc/traning/env`.

Without the key the check reports `warn` and says the receiver was not
queried — not `fail`. That distinction is deliberate: a dev box's copy
of the data is as old as its last `git pull`, so judging it by file age
alone would report a red pipeline on a perfectly healthy one, and an
alarm that cries wolf is worse than no alarm.

HAE pushes automatically in the background. iOS may delay execution;
frequency depends on Background App Refresh and device state (charging
improves reliability).

The automations are independent. Workouts can stop while metrics keep
flowing (and vice versa) — always check both endpoints separately.

### When HAE data stops arriving

**1. Ask the server what it last saw.**

```bash
# Last actual POST per endpoint, with the app version that sent it
ssh kailash 'sudo journalctl -u traning-receiver --since "14 days ago" | grep -E "push from|rejected|POST /v1/(health|workouts)"'

# In-memory counters (last_received, last_workouts_import, pending_files)
ssh kailash 'curl -s -H "X-API-Key: <key>" http://100.93.126.68:8421/v1/status'

# What actually landed on disk — authoritative, survives journal rotation.
# Sorted by write time, so the top entry is the most recent arrival.
ssh kailash 'ls -lt ~/dokument/traning-data/kristian/health_export/workouts | head -4'
ssh kailash 'ls -lt ~/dokument/traning-data/kristian/health_export/canonical/heart_rate | head -4'
```

Two caveats: `/v1/status` counters live in the process and reset on every
receiver restart (compare against `uptime_seconds`), and the journal can
have gaps. When the two disagree, trust the files on disk.

Every push logs one line identifying its sender, written before the payload
is validated so even a rejected push leaves a trace. The shape of the line
is fixed by the code; what fills the second field is whatever the app sends:

```
/v1/health push from <client ip> (User-Agent: <client string>)
```

The User-Agent normally carries the HAE app's version. Compare the last
push before the silence with the first one after it: a string that changed
across the gap makes an app update the likely trigger — it is a correlation,
not proof, but it is the only version signal the server has.

A push rejected as malformed logs a second line naming the field that
failed and why, so a changed payload shape can be read off the journal:

```
/v1/health rejected by validation: body.data.metrics: too_short
```

The values are deliberately left out — they are health samples, and the
journal is not the place for them. To see the payload itself, look at the
export in the app.

**2. Read the outcome.**

| What you see | Where the fault is |
|--------------|--------------------|
| `401`/`403` on POST | API key mismatch — key in HAE no longer matches `/etc/traning/env` |
| `422` on POST | Payload rejected — app changed its format; the log names the field |
| Connection resets, no POST logged | Network — Tailscale down on phone or on kailash |
| No POST at all, `/health` still 200 | Phone side — automation disabled, expired, or never fired |

**Known failure mode: silent stop after an HAE app update.** After the app
updates, its automations can stay dormant until the app is opened manually
once. Nothing fails visibly — no error on the phone, no request at the
receiver, and `/health` keeps answering 200. The only symptom is that
`last_received` in `/v1/status` stands still while the clock moves.

Check the User-Agent from step 1 afterwards — a string that differs on
either side of the gap points to the update as the likely trigger.

Fix: open Health Auto Export on anandavani and leave it in the foreground
for a few seconds. A dormant automation catches up with one large backfill
push covering the whole silence, so a fresh commit in the data repo right
after opening the app confirms this was the cause.

The two flows wake independently and not at the same pace. Metrics usually
arrive within a minute; workouts can take considerably longer, since the app
works through every session in the gap. Give workouts time before concluding
that its automation is disabled — count the files in
`health_export/workouts/` again after a while rather than immediately.

**3. Total silence — check the phone (anandavani).**

- All four automations still **enabled** in Health Auto Export.
- Last run / error status per automation — a failed run usually shows there.
- `X-API-Key` header still present. App updates and re-installs can drop
  custom headers; re-paste from `deploy/traning-env.local` if unsure.
- Tailscale connected, and `http://100.93.126.68:8421/health` reachable
  from Safari on the phone (should return `{"status":"ok"}`).
- Background App Refresh on for the app, and Low Power Mode off.

**4. Verify the flow is alive again.**

Trigger a manual export in the app, then:

```bash
# The files themselves — written during the push, so they are there at once
ssh kailash 'ls -t ~/dokument/traning-data/kristian/health_export/workouts | head -3'
ssh kailash 'cd ~/dokument/traning-data && git log --since="1 hour ago" --format="%ai %s"'

# The POST itself, with sending client and metric/sample counts
ssh kailash 'sudo journalctl -u traning-receiver --since "10 min ago" | grep -E "push from|rejected|Received|POST /v1/"'

# last_received should move to now
ssh kailash 'curl -s -H "X-API-Key: <key>" http://100.93.126.68:8421/v1/status'
```

Files land **during the push**, not after a delay: workouts in
`health_export/workouts/`, metrics in
`health_export/canonical/<metric>/<date>.json` (sleep is in
`health_export/metrics/`, one file per night). The 10-minute debounce delays only the R import
that folds the data into the caches — `TRANING_HEALTH_DEBOUNCE` for metrics,
`TRANING_WORKOUTS_DEBOUNCE` for workouts (which falls back to the health
value when unset). A manual export backfills the whole gap in one push, so
expect a large sample count.

Check the files, not the counters. `pending_files` and `pending_workouts`
are non-zero only between the push and the flush — after the debounce they
read 0 again, whether the push succeeded or never happened. The files on
disk and the data-repo commits are the lasting evidence.

Confirm both endpoints separately — `last_received` moving proves only that
*something* arrived. Test arrival, not content: a canonical file named with
today's date may well have been written by an earlier push the same day.
Ask which files were **touched** instead:

```bash
# Metrics that arrived in the last 10 minutes (0 = nothing came in)
ssh kailash 'find ~/dokument/traning-data/kristian/health_export/canonical -name "*.json" -newermt "10 minutes ago" | wc -l'

# Same question for workouts
ssh kailash 'find ~/dokument/traning-data/kristian/health_export/workouts -name "*.json" -newermt "10 minutes ago" | wc -l'
```

## Services on kailash

| Service | Type | Schedule |
|---------|------|----------|
| `traning-receiver` | long-running | Always on, auto-start at boot |
| `traning-garmin.timer` | timer (primary) | Every 15 min, 06–23 |
| `traning-push.timer` | timer | Daily 03:00 |

The `traning-garmin.timer` is the sole Garmin trigger. (The former
Strava-webhook trigger was retired when Strava paywalled its API — see
the Overview note.)

## Dashboard

The receiver serves a dashboard at `/app/` (design: [dashboard-rebuild-design.md](../dev/dashboard-rebuild-design.md)). `Rscript inst/cli.R --dashboard` writes its data files to `$TRANING_DATA/cache/dashboard/`: `overview.json`, `health.json`, one `sport/<sport>.json`, `profile/<sport>.json` and `perf/<sport>.json` per sport choice, one `mix/<bucket>.json` per sport group, `theme.css` and `meta.json`. On kailash `traning-dashboard.path` runs that after an import and `traning-dashboard.timer` at 00:05 and at 06:05, when today's sleep starts to count; on kedar run it by hand. `journalctl -u traning-dashboard` shows each build and its duration. The first build computes decoupling for every sport from the recordings into `cache/decoupling_<sport>.RData` and takes much longer than the ones after it.

The address without a path redirects to `/app/`. `/app` has no API key.

### Reverse proxy (Caddy)

The site `traning.niemi.cc` is configured in the infrastructure repository. It pointed at the Shiny app, which is gone, and must point at the receiver: replace the upstream `127.0.0.1:8423` with `100.93.126.68:8421`, for the dashboard paths only. The receiver listens on the Tailscale address, not on loopback (`TRANING_RECEIVER_HOST` in `/etc/traning/env`).

```
traning.niemi.cc {
    # keep the existing tailnet-only matcher and TLS settings
    @dashboard path / /app /app/*
    handle @dashboard {
        reverse_proxy 100.93.126.68:8421
    }
    handle {
        respond 404
    }
}
```

Only `/` and `/app` go through the site. The API under `/v1` and `/health` stays on the receiver's own port, so the site name never carries the API. The site must stay closed to everyone outside the tailnet, because `/app` and the data files under it have no API key. The two `handle` blocks are needed: Caddy runs a bare `respond` before `reverse_proxy`, whatever their order in the file, and the whole site then answers 404.

The Tävling tab is the one part that is computed on request: `/app/race` runs `report_race()` in the warm R bridge that the MCP server also uses, inside the receiver. The bridge loads the installed package, so a code deploy needs `deploy.sh code` (which installs it), not only a `git pull`. The first request after the receiver has started, or after the bridge has been recycled (once an hour), also pays for starting R.

## Sensitive files

| File | Contains | Synced via |
|------|----------|------------|
| `/etc/traning/env` on kailash | API key, Garmin creds, HA token | `deploy.sh secrets` |
| `.garmin_tokens/` in traning-data | Garmin OAuth session | `deploy.sh tokens` |
| `deploy/traning-env.local` | Local copy of env (gitignored) | Never committed |
| `.Renviron` | TRANING_DATA, R_LIBS_USER, LANG (per-machine) | Generated by `deploy.sh secrets` |

## Missing workout days

The receiver keeps a ledger of the days whose workouts have arrived in full (`$TRANING_DATA/.workout_coverage.json`). A day is complete when a push arrives on the day after it, or when a later push contains workouts from that day. `traning-workout-gaps.timer` checks the ledger every other hour between 08 and 22:

- **Yesterday still unconfirmed at 22:00:** one push notification, no mail, to open Health Auto Export before midnight, since a push today still saves yesterday's workouts.
- **A day is missing:** a push notification on every run and mail morning and evening, until the day has been filled in. One closing notification follows.

The receiver cannot tell a lost day from a day without workouts, so a rest day followed by a silent day also triggers reminders. The backfill closes those too.

To fill in the missing days, open the app, start its server, copy the token from the Server screen and run on kedar:

```bash
traning fetch missing-workouts --token TOKEN             # all open days
traning fetch missing-workouts --token TOKEN --day 2026-12-09 --dry-run
```

The command needs `HAE_HOST` (the phone's Tailscale name) or `HAE_URL`, and reads the receiver's address and API key from the environment or `deploy/traning-env.local`. It fetches one workout at a time at second resolution, skips Garmin Connect's copies, and closes a day only when all of it has been sent. A manual export of the day from the app closes it as well.

Mail goes to `TRANING_ALERT_EMAIL` in `/etc/traning/env` through the local `sendmail`. Without it, only push notifications are sent.
