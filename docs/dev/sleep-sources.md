# Which source describes a night

Three sources record the same night: AutoSleep, Sleep Cycle and the Apple Watch's own sleep tracking. One of them gives the night's hours and times. The choice is made in one place, `.one_sleep_night()` in `R/health_export.R`, for a single file and across files and cache alike.

## The rule

1. Of several versions of the same night from the same source, the longest that measured sleep counts (`.longest_sleep_records()`); one with only time in bed counts when there is no other (`.bed_only()`: no stages, no sleep, and no total of its own below the time in bed, as Sleep Cycle's aggregate of an unstaged night has). A night is delivered while it is going on, and grows. Of two equally long (within half a minute or so), the one that ends first: Sleep Cycle's aggregate can end with its time in bed, its segments with sleep.
2. A source is passed over when it only saw time in bed, when it holds less than half of the longest sleep (a nap), or when it ended more than an hour before another full source (delivered before the night was over, or a watch that stopped at the first awakening).
3. Of those left: AutoSleep, then the watch, then Sleep Cycle (`.sleep_source_priority`). Decided 2026-12-28.
4. The stages come from the watch when it staged at least half the night (`.sleep_stage_priority`), since AutoSleep has none. They are not scaled to the total. Their shares in the readiness score are taken of their own sum, so a missing stage source costs no points. Total and stages can therefore differ, by 0.2 hours in the median and up to 1.4 hours (95th percentile).

The same samples give the same nights however they are filed, in one file or in many, at once or in several imports. The receiver files one night at a time, and a rule can need the neighbour's (a block outside the time in bed is overlapped by the next night's sleep). So the rules for raw segments see the segments of all files. `cache/sleep_candidates.RData` keeps, for each sleep file in `metrics/`, its raw segments and aggregates before any rule, and the nights the segments gave. An import replaces the rows of the files it read, computes again the nights within two days of a changed segment, and chooses among them and the aggregates. Without that file, or with `--force`, every file in `metrics/` is read. A night that no file has is taken from the health cache. `scripts/analysis/sleep_filing.R` imports the same files at once, in batches and through the receiver, and lists what differs.

Raw segments are added up as a union, so a segment exported twice counts once and a night with several blocks counts them all. Sleep outside the source's own time in bed is left out, and so are naps begun between 12 and 18 when the night itself is there. Sleep Cycle exported ghosts of a night, moved some hours, until 2024, and Health Sync exported many nights of 2015 and 2016 twice.

One kind of sleep outside the time in bed is kept: a block that overlaps no other sleep of its source and is longer than the sleep in bed. It is then the night, instead of the sleep in bed, not on top of it (`.lone_blocks()`).

## Sleep outside the time in bed

`sleep_changes.R` counts 262 blocks of an hour or more outside their source's time in bed (2014-2026):

| Block | Blocks | Median hours | Median hours in bed | Overlaps other sleep, median hours |
|---|---|---|---|---|
| Overlaps other sleep of the source (all Sleep Cycle) | 88 | 5.9 | 6.5 | 2.4 |
| Overlaps none, shorter than the sleep in bed | 165 | 5.5 | 6.5 | 0 |
| Overlaps none, longer | 9 | 6.1 | 4.6 | 0 |

A copy overlaps the sleep it was copied from, or its neighbour's, which one person cannot do. The rule changes six nights of the history: 2015-11-17 (5.4 to 5.5 h), 2016-03-23 (4.6 to 6.0), 2018-03-08 (0.8 to 8.0), 2018-03-12 (1.4 to 7.0), 2018-03-16 (2.4 to 5.0) and 2022-10-31 (by the exception below).

The blocks of March 2018 are probably not a second night on the same date. Each overlaps the time in bed of the following night (by 5.1 and 4.2 hours on the 8th and 12th) and none of its own, so it looks like the following night's sleep with times some hours early. The length is right for that stay; which of two nights it belongs to is not known.

## Single nights decided by hand

`$TRANING_DATA/kristian/sleep_exceptions.csv`, optional, names the source of a night where the rules pick the wrong one:

```csv
night,source,reason
2022-10-31,kankad,"Sleep Cycle har en dagpost 13:40-23:26; klockan gäller"
```

`night` is the date of waking, `source` the name as the export has it (surrounding spaces do not matter), `reason` free text. Every reader of sleep goes through it. A night already in the cache changes at the next import that reads a changed file, or at `traning import health --force`. Without the file, or for a source the night does not have, nothing changes.

## What the measurements say

`scripts/analysis/sleep_sources.R`, nights 2025-12-28 to 2026-12-28 with raw segments from 2026-04-24. First minus second:

| Pair | Nights | Hours, median [quartiles] | More than 1 h apart |
|---|---|---|---|
| AutoSleep and watch | 215 | +0.59 [0.27, 1.07] | 28 % |
| AutoSleep and Sleep Cycle | 213 | +0.96 [0.70, 1.38] | 46 % |
| Sleep Cycle and watch | 361 | -0.35 [-0.60, -0.07] | 15 % |

Among the 213 nights with all three, the watch ended more than an hour before both others 7 times, Sleep Cycle 3 and AutoSleep once.

Steps and pulse belong to none of the three and can say who was right in the minutes they disagree on (from 2026-04-08). When two sources agree on sleep, 0.1 % of the minutes have steps and the median pulse is 51. In the hour after both have ended it is about 24 % and 63.

| Asleep according to only | Hours | Minutes with steps | Median pulse |
|---|---|---|---|
| AutoSleep, after the watch ended | 56 | 1.9 % | 53 |
| AutoSleep, during the watch's night | 43 | 1.9 % | 53 |
| AutoSleep, before the watch began | 46 | 4.8 % | 61 |
| Watch, during Sleep Cycle's night | 128 | 0.6 % | 51 |
| Sleep Cycle, during the watch's night | 51 | 1.1 % | 55 |
| Sleep Cycle, after the watch ended | 32 | 2.5 % | 54 |
| Watch, after Sleep Cycle ended | 11 | 0.0 % | 51 |

This supports AutoSleep first; part of what it adds before the watch began looks like quiet wakefulness. The watch goes before Sleep Cycle: Sleep Cycle misses about 165 hours of what looks like sleep over 258 nights, the watch about 90. Sleep Cycle does end too early less often (4 nights against 15), which rule 2 covers when another source saw the rest of the night. Neither steps nor pulse can tell quiet wakefulness from sleep.

The order matters on nights without AutoSleep, 101 of 249 since 2026-04-24. They come in runs (2026-04-26, 15 nights; 2026-06-24, 20; 2026-09-17, 48; 2026-12-02, 7), evenly over the weekdays, and are no shorter than other nights, so it looks as if AutoSleep was not recording or not writing to Health in those periods, rather than failing on some kind of night.

## The aggregated export loses AutoSleep and freezes nights

The daily push sends one aggregate per source. In the 100 nights of January to April 2026 that exist both raw and aggregated, AutoSleep is in 29 raw and in none aggregated. From 2026-05-06 to 2026-12-27 it is in 41 aggregated nights, and in 148 of the raw ones from 2026-04-24. The new order alone therefore changes little until the phone sends sleep unaggregated, with the automation in [pipeline-setup](../user/pipeline-setup.md#sleep-raw-segments-to-be-set-up). The receiver keeps one file per night, raw segments and aggregates together. Segments are only ever added. That was safe for the one night fetched twice (2026-12-28, 11:20 and 12:00): every segment of the first fetch was in the second, unchanged.

Until 2026-12-28 the receiver also kept the first aggregate of a night and threw away later ones, since they have the same date and source. Compared with raw sleep fetched afterwards, 37 of 41 AutoSleep nights, 27 of 186 watch nights and 12 of 67 Sleep Cycle nights were at least half an hour too short, and none too long. The receiver now keeps the longer, one with measured sleep before one with only time in bed, and of two equally long aggregates the one that ends first.

The earlier note that AutoSleep and the watch end 205 minutes apart was measured on such aggregates, most of them naps and unfinished nights. On raw segments the median is 12 minutes.

## A night that is not over

AutoSleep writes during the night, not only after waking: when it was in the first delivery, that delivery was at least half an hour short 27 times of 30. On 104 nights it was missing at first and came later. Neither its presence nor its absence says that a night is finished.

`scripts/analysis/notify_stance/sleep_delivery.R`, 215 nights from 2026-05-06, first delivery against the finished raw night. 28 nights were still going on:

| Rule on the first delivery | Held back | of which going on | Going on but missed |
|---|---|---|---|
| Before 05:00 | 4 | 4 | 24 |
| Before 06:00 | 13 | 11 | 17 |
| Before 07:00 | 48 | 16 | 12 |
| Before 08:00 | 72 | 22 | 6 |
| Ended less than 30 min before | 45 | 12 | 16 |
| Ended less than 60 min before | 70 | 18 | 10 |
| Less than 5 hours | 14 | 7 | 21 |
| Without AutoSleep | 184 | 7 | 21 |

Today's sleep therefore counts as missing before 06:00 (`.NIGHT_OVER_HOUR` in `R/readiness.R`). The overview cache built before that hour is not read after it, and the dashboard is rebuilt at 06:05. It holds back two finished nights in 215, for a few hours at most. The 17 it misses are corrected by a later delivery, now that the receiver keeps the longer one.

## Blocks in the daytime

Importing the history again (4360 nights before 2025-12-28) makes 956 nights more than an hour longer and 24 more than an hour shorter. Most of the longer ones had no stages and were counted by their longest single segment. Nights over 10 hours go from 1 to 6, over 12 hours stay at 0.

No rule sets daytime blocks aside, beyond the nap rule above. Of the 656 blocks beside the main one, 19 begin between 10 and 18, 18 of them before noon, 21 hours in all. Nights whose main block begins in the daytime (16) are mostly from trips to other time zones, which a rule on the clock would delete.

One known doubt: 2018-03-15 becomes 2.1 hours (4.9 before). Its longer block overlaps other sleep and counts as a copy, though the time in bed was 7 hours.

## Measuring again

```bash
Rscript scripts/analysis/sleep_sources.R METRICS_DIR 2026-04-08 nights.csv RAW_FILES...
Rscript scripts/analysis/notify_stance/sleep_delivery.R DATA_REPO nights.csv
Rscript scripts/analysis/sleep_changes.R METRICS_DIR before.RData after.RData 2025-12-27
Rscript scripts/analysis/sleep_bed_only.R CACHE_DIR
PYTHON=python/.venv/bin/python Rscript scripts/analysis/sleep_filing.R FILE...
```

## Time in bed counted as sleep (open)

A night for which no source measured sleep has the time in bed as its total: 23 of 4750 chosen nights (2026-12-28), none after 2023 (`anandavani` 14, `Klocka` 5, Sleep Cycle March 2018 4; `scripts/analysis/sleep_bed_only.R`). Seven are under 2.5 hours, down to one minute. Giving such a night time in bed but no total would be truer; not changed, since no recent night or score depends on it.
