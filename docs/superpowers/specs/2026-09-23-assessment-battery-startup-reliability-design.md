# DWIE Assessment Battery and Startup Reliability Design

**Date:** 2026-09-23  
**Status:** Approved for implementation planning  
**Audience:** DWIE researchers and application developers

## Objective

Extend the Android-first DWIE participant app with a standardized research assessment battery while ensuring that passive-sensing failures can never prevent a participant from opening the app or completing an assessment.

Phase 1 recruits students only. The study lasts 15 calendar days: seven pre-lab days, the lab day, and seven post-lab days. The app continues to store research data locally in encrypted form and exports a password-protected `.dwie` archive containing readable CSV, NDJSON, a manifest, and a data dictionary after verified extraction.

## Approved participant flow

The app uses a fixed guided battery. Participants cannot reorder tasks because task order would become an avoidable experimental confound. The home screen shows the currently available battery, completion progress, estimated duration, and one action for continuing the next required task.

The participant-facing day number is ordinal from 1 through 15. The existing relative research day from -7 through +7 remains available for compatibility and analysis. Day 8 is the lab day.

| Study day | Morning window, 07:00-11:00 | Evening window, 18:00-22:00 |
| ---: | --- | --- |
| 1 | EMA, PVT | EMA, PVT, CBI-S |
| 2 | EMA, PVT | EMA, Flanker, PVT |
| 3 | EMA, PVT | EMA, PVT |
| 4 | EMA, PVT | EMA, PVT, CBI-S |
| 5 | EMA, PVT | EMA, Flanker, PVT |
| 6-7 | EMA, PVT | EMA, PVT |
| 8, lab day | No remote battery | CBI-S only |
| 9 | EMA, PVT | EMA, Flanker, PVT |
| 10 | EMA, PVT | EMA, PVT |
| 11 | EMA, PVT | EMA, PVT, CBI-S |
| 12 | EMA, PVT | EMA, Flanker, PVT |
| 13-15 | EMA, PVT | EMA, PVT |

EMA is always first so it captures the participant's state before cognitive testing. On Flanker evenings, Flanker precedes PVT. CBI-S follows PVT so the 25-item burnout questionnaire cannot prime or fatigue the participant before timed vigilance measurement. Day 8 intentionally has no EMA or PVT and has CBI-S in the evening.

## EMA instrument

The approved five morning and five evening questions remain unchanged. Responses change from the current 0-10 chips to a discrete 1-7 slider. No value is selected by default. The current value, its verbal anchor, endpoint meanings, question progress, back navigation, review, and explicit submission remain visible and accessible.

The general intensity anchors are:

1. Not at all
2. Very slightly
3. Slightly
4. Moderately
5. Quite a bit
6. Very much
7. Extremely

The sleep item uses: Very poorly, Poorly, Somewhat poorly, Neither poorly nor well, Somewhat well, Well, Very well.

The capability item uses: Not at all capable, Very slightly capable, Slightly capable, Moderately capable, Quite capable, Very capable, Completely capable.

The event records the raw integer, displayed anchor, question ID, period, instrument version, source timestamp, ordinal day, and relative day. Completed EMA responses remain immutable. A partially answered EMA is stored as an encrypted draft and resumes at the first unanswered item.

## Three-minute PVT-B

PVT runs after EMA in both daily windows on the 14 non-lab days, producing 28 scheduled sessions. Each session contains a 10-second unscored practice followed by exactly 180 seconds of scored trials.

The participant taps a large central target as soon as it appears after a pseudorandom delay sampled in milliseconds from the inclusive 0-4 second range. Reaction time uses a monotonic clock. A response before target onset is a false start, receives 500 ms of neutral early-response feedback, and starts a fresh trial. A scored response greater than 355 ms is a PVT-B lapse. Failure to respond within 30 seconds is an omission. A valid response receives 1 second of neutral reaction-time feedback without normative labels or health claims. At the 180-second scored-block boundary, an active unfinished trial is excluded rather than extending the block.

The app retains each scored trial's attempt ID, trial index, planned delay, target monotonic onset, reaction time in milliseconds, classification, and local/UTC source time. It derives trial count, valid response count, median and mean reaction time, reciprocal response speed, reaction-time variability, fastest and slowest 10 percent summaries, lapse count/rate, false starts, and omissions. Derived fields include the algorithm version and lapse threshold.

Leaving the app, locking the phone, receiving an interruption that pauses the activity, or otherwise losing timing integrity aborts the attempt. An interrupted attempt cannot resume mid-test; it restarts from practice. Aborted attempts remain available for quality-control analysis.

The implementation follows the published brief PVT design but does not copy licensed Inquisit source code or assets.

## Three-minute Flanker task

Flanker runs in the evening on ordinal days 2, 5, 9, and 12. It targets selective attention and inhibitory control through the direction of a central arrow surrounded by congruent or incongruent arrows. The app implements the general Eriksen flanker paradigm and does not copy the licensed Mobile Toolbox implementation, source, scoring, or visual assets.

Each session contains instructions, 10 practice trials with 500 ms correctness feedback, and exactly 180 seconds of scored trials. Scored trials are generated in balanced blocks of eight containing two instances of each target-direction-by-congruency combination. Each block is shuffled while preventing more than three consecutive trials with the same target direction or congruency. Generation is deterministic from a stored non-identifying session seed so the presented sequence can be audited.

Each trial presents a 500 ms fixation, followed by a five-arrow array for up to 1500 ms, followed by a 300 ms inter-trial interval. A response ends the stimulus period. A missing response at 1500 ms is an omission. Scored trials provide no correctness or cumulative-performance feedback. Reaction time uses a monotonic clock from stimulus presentation. Only correct-trial reaction times enter condition reaction-time summaries. At the 180-second boundary, an active unfinished trial is excluded rather than extending the block.

The app retains attempt ID, trial index, condition, target direction, flanker direction, reaction time, correctness, omission state, trial timing, and source timestamp. It derives total and condition-specific accuracy, median correct reaction time, congruent/incongruent reaction times, reaction-time interference, accuracy interference, omissions, and excluded-trial counts. Derived fields include the scoring algorithm version.

Any timing-integrity interruption aborts the attempt and requires a restart from practice. Aborted attempts remain available for quality-control analysis.

## CBI-S

CBI-S runs in the evening on ordinal days 1, 4, 8, and 11. The supplied English 25-item questionnaire is administered in its original order and grouped as personal, studies-related, colleagues-related, and teachers-related burnout. The app displays one item at a time using a discrete 1-5 slider with no default selection:

1. Never
2. Rarely
3. Sometimes
4. Frequently
5. Always

Raw ordinal responses are always preserved. For scale scoring, values map to 0, 25, 50, 75, and 100. The full 25-item exploratory score reverse-scores item 10. The primary refined 23-item score excludes items 10 and 22, matching the refinement reported in the supplied validation paper. Primary subscale membership is personal items 1-6, studies-related items 7-9 and 11-13, colleagues-related items 14-19, and teachers-related items 20-21 and 23-25. Exploratory subscales use all items in their printed sections, with item 10 reverse-scored. Because submission requires all responses, scores are arithmetic means of complete mapped item sets and are never imputed. The app exports personal, studies-related, colleagues-related, teachers-related, primary refined total, and exploratory full total scores with explicit instrument/scoring versions. Scores are research outcomes and are not shown as clinical diagnoses to participants.

A partially answered CBI-S is saved as an encrypted draft after each response and resumes at the first unanswered item. Submission requires all 25 responses and is immutable.

## Task orchestration and event model

A pure schedule component maps enrollment, local date, ordinal day, relative day, and period to an ordered list of required task kinds. A battery coordinator exposes the next required task and progress. It does not allow a later task to start before the preceding task is complete.

Every battery and task attempt has a stable identifier. Append-only operational events represent battery availability, task start, task completion, task abortion, and draft updates. Completed result events contain immutable questionnaire responses or buffered cognitive trial data. Writing cognitive trials after the timed block avoids storage latency contaminating reaction-time measurement. A lifecycle pause flushes the captured attempt as aborted when possible. On next startup, an unmatched task-start event is classified as an interrupted attempt.

The schema advances to version 3. Version 1 and 2 enrollment and EMA records remain readable. The encrypted database is migrated without reset, deletion, or reenrollment.

## Notifications and participant UI

Notifications refer to "Morning tasks" and "Evening tasks" rather than only EMA. The notification schedule follows the battery matrix, including a CBI-S-only evening notification on lab day. Opening a reminder navigates to the current battery overview.

The battery overview shows task order, completed/current/upcoming states, total estimated time, the open-window deadline, and one primary Continue action. PVT and Flanker provide full-screen, distraction-minimized test surfaces with readable instructions, large touch targets, and an explicit practice transition. Accessibility text scaling must not clip instructions or response anchors. Timed-test orientation is portrait and does not change during an active attempt.

## Export contract

The encrypted `.dwie` format continues to provide authenticated encryption and integrity verification. Verified extraction produces:

- `tables/ema.csv`
- `tables/pvt_sessions.csv`
- `tables/pvt_trials.csv`
- `tables/flanker_sessions.csv`
- `tables/flanker_trials.csv`
- `tables/cbi_s_responses.csv`
- `tables/cbi_s_scores.csv`
- `tables/task_attempts.csv`
- the existing sensing, laboratory, permission, and coverage tables
- versioned raw NDJSON event domains
- an updated data dictionary and manifest

All relevant tables include participant pseudonym, deployment ID, battery/task/attempt IDs, schema and instrument versions, source timestamp, UTC timestamp, source offset, ordinal study day, and relative study day. Session tables state thresholds and scoring algorithm versions. Trial and raw-response tables make every derived value independently reproducible. Aborted and incomplete attempts are clearly separated from completed research outcomes.

## Startup and sensing reliability

Participant access and passive sensing are separate availability domains. Startup first opens secure storage and the encrypted repository, restores enrollment and task state, and renders the participant app. Notification and CAMS initialization then run independently. A recoverable sensing failure never prevents EMA or another task from opening.

The Android manifest restores `android.permission.WAKE_LOCK`, which the selected CAMS background plugin requires. The app continues to omit `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` and uses the explicit participant-facing system settings flow. CAMS starts only when required physical-activity and battery setup prerequisites are satisfied. Usage access remains optional.

Sensing start is single-flight and idempotent. Initialization, deployment, resume, and measurement-stream errors become structured collection-health states rather than escaping through application startup. The app does not claim collection is active until background execution succeeds. Study Status offers Review setup and Retry collection actions.

Privacy-safe operational codes include `wake_lock_unavailable`, `battery_optimization_required`, `activity_permission_required`, `foreground_service_start_failed`, `sensing_retry_succeeded`, `database_key_unavailable`, and `encrypted_database_unreadable`. Participant messaging is plain language; exports include code and time but not raw stack traces.

Only secure-key or encrypted-database failure remains a fatal startup condition. Missing-key-with-existing-database and unreadable-database cases must not silently create a replacement study or erase the existing file.

## Verification and acceptance

Implementation uses test-driven development. Required automated coverage includes:

- Exact 15-day task matrix and lab-day exclusions.
- EMA 1-7 validation and anchor rendering.
- CBI-S completeness, reverse mapping, refined/full scoring, and draft restoration.
- Deterministic balanced Flanker trials and interference summaries.
- PVT practice exclusion, 180-second boundary, 355 ms lapse classification, false starts, omissions, and summaries.
- Task-order enforcement, immutable completion, interruption recovery, and unmatched-start recovery.
- Version 1/2 data compatibility and version 3 export contents.
- Sensing failure cannot block the participant home or assessments.
- Android manifest contains the wake-lock and foreground-health declarations.
- Notification schedules match required batteries.

Release verification includes static analysis, the full Flutter test suite, a release APK build, signature verification, installation as an upgrade over the existing signed build, cold launch from the icon, force-stop/relaunch, denied-permission launch, battery-optimized launch, questionnaire completion without sensing, timed-task interruption, screen-off background collection, readable export verification, and preservation of existing participant data.

## Out of scope

- Professional/employee questionnaires.
- Heart-rate or Health Connect integration.
- Server synchronization or remote researcher dashboard.
- Clinical diagnosis, participant-facing burnout classification, or health recommendations.
- Copying proprietary Inquisit or Mobile Toolbox task implementations.
