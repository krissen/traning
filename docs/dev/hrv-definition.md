# HRV: what the value is and how it is judged

Decided by the product owner 2026-12-27. The sources are read and quoted in `research/_analys/hrv-daily-value__implications.md`; the paths below are relative to `research/_txt/`. The code is `R/hrv.R`.

## Decision

- **Measure.** RMSSD from 2026-09-26, the first night it exists. SDNN before that. They are two series, `heart_rate_variability_rmssd` and `heart_rate_variability`, and no window, baseline or comparison holds both. A night without RMSSD after the change is missing, not filled with SDNN.
- **Value of a night.** The mean of ln(measurement) while asleep, shown in ms. The same definition for the whole of both series.
- **Judgement in the readiness score.** The mean of the last 7 days against the person's own normal zone, not the single night.

## Definition

1. The window runs from falling asleep to waking in the night's sleep record. A night belongs to the date of the morning. One record is used per night, the best source that saw at least half of the longest sleep.
2. A night without a sleep record uses 01:00 to 05:00, once the clock has passed 05:00.
3. Some exports hold the day's mean as a sample at 00:00:00. It is removed. An export with daily means only therefore gives no night values.
4. The measurements of a day come from its file in `canonical/`. A day without one is taken from the exports in `metrics/`, which is where `traning fetch health` and the inbox put them.
5. The week is the last 7 days and needs 4 nights. The baseline is the 42 days before that week and needs 14 nights. The normal zone is the baseline mean plus or minus 0.5 SD of ln(ms).
6. The score is 50 at the lower edge of the zone, 75 at the baseline and 100 at the upper edge. A score below 50, and so a week below the zone, pulls the form down in the texts (docs/dev/notify-stance.md).
7. Without a judgement HRV drops out of the score, the other components are reweighted, and the data quality is at most `partial`. That is what happens for the first 20 nights after a change of measure: 14 for the baseline and 7 to be judged. The first judged night with RMSSD is 2026-10-16.

## What has support

| Part | Support |
|---|---|
| RMSSD is what the literature means by HRV, SDNN is another quantity | `Plews2013_excerpts.txt:4,8`, `Shaffer2017_excerpts.txt:5,8-9` |
| Work on the ln scale | `Plews2013_excerpts.txt:8-9` |
| 7-day mean instead of a single day | `Plews2013_excerpts.txt:6-7` |
| 3 to 4 measurements a week at least | `Buchheit2014.txt:873-875` |
| Compare with the individual's own variation | `Plews2013_excerpts.txt:9`, `Buchheit2014.txt:801-818` |

Two reservations. The literature measures on waking, and Buchheit has doubts about whole-night values without sleep stages (`Buchheit2014.txt:129-133,265-267`). None of the sources validates the watch's background values, and applying the method to SDNN is an extrapolation.

## What is convention

The numbers come from `Rscript scripts/analysis/hrv_definitions.R` on the data of 2026-12-27.

| Choice | Why |
|---|---|
| Zone of 0.5 SD | Studies have used 0.5 or 1 times the individual's variation, and there is no evidence that any fraction is meaningful in practice (`Buchheit2014.txt:801-813`). Of the two, 0.5 is the more sensitive. |
| At least 14 nights in the baseline | With no real change, a week falls below the zone 21 % of the time after 7 nights, 17 % after 14, 12 % after 42. Fourteen removes about half of the excess and costs three weeks without HRV. |
| Baseline of 42 days | 28, 42 and 60 days give the same share of flags within two percentage points. 42 is also the length of the alcohol-free baseline. |
| The judged week is outside the baseline | Otherwise a bad week lowers the level it is compared with. |
| 01:00 to 05:00 without sleep data | Covers 91 of 93 nights with RMSSD, against 88 with sleep records only; the other two have no measurements. On recorded nights 0.5 % of the measurements in those hours are awake, against 2.4 % for 00 to 06 and 3.8 % for the person's usual hours. |
| Scores 50, 75 and 100 | The shape used for HRV before, moved to the edges of the zone. |

## Density

RMSSD nights hold 44 to 110 measurements, median 75. SDNN nights before the change hold 1 to 6, median 3, so a single SDNN night is uncertain. Before 2021 only about twenty nights a year have any measurement.
