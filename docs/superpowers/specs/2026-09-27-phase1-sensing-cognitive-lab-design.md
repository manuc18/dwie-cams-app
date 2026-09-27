# DWIE Phase 1 sensing, cognitive-task, and lab-assessment design

Date: 2026-09-27

Status: Approved for implementation

## Purpose

This design defines the next Android participant-app release for the DWIE
student study. It standardizes passive sensing, PVT-B, Flanker, laboratory
questionnaires, and CBI-S presentation while preserving data minimization and
the existing encrypted local-storage/export model.

The app supports research into cognitive overload, mental fatigue, perceived
stress, and student burnout. Passive signals are contextual predictors and
coverage measures; they are not diagnoses or direct psychological labels.

## Study boundaries

- Population: students.
- Platform: Android first.
- Study duration: 15 calendar days, with regular remote tasks on the 14
  non-laboratory days and supervised assessments on the laboratory day.
- Sleep is not collected or inferred.
- Samsung Digital Wellbeing data is not read. Android UsageStats and motion
  sensor APIs provide the supported equivalents needed by the protocol.
- No names, messages, message content, typed text, audio, photos, video,
  precise location, SSID, BSSID, IP address, contacts, call logs, browser
  history, notification content, or raw package identifiers are retained.

## Passive sensing

### Permissions and platform access

The app requests only the access needed for the approved streams:

- Notification permission for study reminders and foreground collection
  status.
- Physical Activity / Activity Recognition for step-counter readings.
- Usage Access for app foreground-duration statistics.
- Network-state access for connection transport only.
- A visible health foreground service for collection continuity.
- A guided battery-optimization settings step; the app does not request the
  broad ignore-optimization permission directly.

There is no supported third-party "Digital Wellbeing permission." Usage Access
is the Android mechanism used for app-usage statistics.

### Raw retained events

| Stream | Retained values | Excluded values |
| --- | --- | --- |
| Screen | on, off, unlocked, timestamp | displayed content |
| App usage | broad category, interval duration, timestamp | app label, package name, content |
| Steps | cumulative step-counter reading, timestamp, reboot/reset context | location or route |
| Battery | percentage, charging state, timestamp | unrelated device diagnostics |
| Connectivity | transport category, timestamp | SSID, BSSID, IP, network identity |
| Collection health | heartbeat/status and timestamp | physiological heart rate |
| Operations | permissions, missed windows, clock changes, app/protocol/schema versions | unrelated device settings |

Package identities may be processed transiently in memory to map usage into
Android application categories. They must never be written to the study
database, logs, analytics, crash reports, or exports.

### Collection strategy

App usage will not depend only on reopening DWIE. It will use periodic,
incremental UsageStats queries plus a catch-up query when the app resumes.
Queries use an explicit last-successful checkpoint and idempotent interval IDs
to avoid gaps and double-counting.

Step-counter readings are cumulative since reboot. The app records enough
timestamped checkpoints to calculate daily and hourly deltas, detects a value
decrease as a reboot/reset boundary, and marks coverage instead of creating a
negative delta.

Sampling intervals should be as long as possible while supporting the planned
features. Background work must remain compatible with Android scheduling and
battery restrictions. Missing intervals are retained as missing; they are not
imputed on the device.

### Derived analysis features

Derived files will include:

- daily screen-on duration;
- unlock and use-session counts;
- mean, median, and longest use-session duration;
- short checking-session count;
- screen duration by time-of-day block;
- late-night phone activity, explicitly labelled as phone activity rather than
  sleep;
- app-use duration and proportion by broad category;
- app category switching and session counts when supported by event fidelity;
- app usage preceding EMA and cognitive-task windows;
- daily and hourly step deltas;
- long low-activity intervals, with phone-carrying limitations documented;
- screen-active time overlapping nearby step increases, exported as
  `screen_walking_proxy` rather than verified walking time;
- expected versus observed sensing intervals and usable coverage hours.

Battery, connectivity, permission state, and heartbeat are principally
coverage/confounding variables rather than fatigue or stress outcomes.

## PVT-B

### Administration

- A guided practice of approximately 10 seconds is excluded from scoring.
- The scored block lasts three minutes.
- A trial that has begun at the three-minute boundary may finish; no new trial
  starts after the boundary.
- The participant responds with a dedicated PRESS button. Tapping the stimulus
  or background does not count.
- The response button remains active during the waiting period so premature
  responses can be classified as false starts.

### Timing and classification

- One second of response-time feedback follows a response.
- A random blank delay of 0-3 seconds follows feedback, yielding the PVT-B
  response-to-stimulus interval of 1-4 seconds.
- The visible counter updates every 50 ms.
- Reaction time is measured with a monotonic high-resolution clock and is not
  calculated from the rendered counter value.
- The response window is 30 seconds.
- No response by 30 seconds is an omission stored with a 30,000 ms value.
- A response before the stimulus or below 100 ms is a false start.
- A valid response at or above 355 ms is a PVT-B lapse.
- No lapse/slow warning is shown during the scored block.

The 1-4 second parameter is not a response deadline. It is the randomized
response-to-next-stimulus interval.

### Visual specification

- Portrait orientation.
- Persistent 240 x 140 dp stimulus panel, capped at approximately 70% of usable
  width on compact screens.
- Panel centered in the upper-middle of the screen.
- Dark-red panel: `#7F0000`.
- Yellow counter: `#FFEB3B`.
- Monospaced tabular numerals, 48 sp, medium/semibold.
- Separate PRESS button approximately 280 x 72 dp or 82% of usable width.
- At least 32 dp between stimulus and response button.
- DWIE teal button `#087F78` with white, uppercase, 22 sp bold text.
- No layout shift between waiting, stimulus, response, and feedback states.

### Exported PVT-B measures

Trial export includes trial number, randomized delay, monotonic timing fields,
stimulus/response wall-clock timestamps for alignment, reaction time, outcome,
and task/app/device versions.

Session export includes valid trials, median reaction time, mean reciprocal
reaction time, fastest and slowest 10% measures, lapse count/rate, false starts,
omissions, and overall performance score. Scoring and instrument versions are
explicit.

## Flanker / Arrow Matching adaptation

The task is a versioned DWIE adaptation of the published Mobile Toolbox Arrow
Matching protocol. It must not be labelled as the proprietary Mobile Toolbox
test itself.

### Administration and timing

- Landscape orientation.
- Five arrows rendered as five identical fixed-size vector cells; no Unicode
  text run or proportional-font arrows.
- Four flanking arrows appear first.
- The center target appears 100 ms later.
- Reaction time starts at center-target onset.
- Separate left and right response buttons.
- Response deadline: 2,000 ms.
- Fifty scored trials in a reproducible pseudorandom order.
- Approximately one-third incongruent and two-thirds congruent trials.
- Direction and congruency runs are constrained.
- A central neutral indicator is shown for a balanced 500, 1,250, or 2,000 ms
  inter-trial interval.
- High-contrast monochrome arrows; condition is not colour-coded.
- The fixed trial count defines completion. Typical duration is approximately
  three minutes; the task is not truncated at an exact three-minute wall-clock
  cutoff.

### Scoring and export

Primary score is correct trials per second. Secondary measures include overall
accuracy, median correct reaction time, congruent and incongruent accuracy/RT,
incongruent-minus-congruent RT cost, accuracy cost, anticipations, and
omissions.

Trial records include flank direction, target direction, congruency, assigned
ISI, onset timestamps, response, correctness, RT, timeout status, and
instrument/app/device versions. OS and display metadata are exported because
device timing can influence RT measures. Participants must use the same phone
throughout the study.

## Laboratory-day workflow

The existing six-digit researcher PIN is reused. No second lab PIN is created.
The PIN is stored only through the existing salted, derived verifier and retains
the existing failed-attempt lockout.

### Access control

- Lab assessments appear only on the enrolled lab date.
- The participant sees a locked laboratory card and is instructed to ask the
  researcher.
- Researcher authorization unlocks only the relevant participant assessment;
  export and deployment controls remain hidden.
- Backgrounding the app clears the authorization.
- Interrupted encrypted drafts require another researcher unlock.
- Submitted questionnaires are immutable in the participant UI.
- Researcher authorization is an operational supervision control, not proof of
  physical location. The app does not collect location.

### Sequence

1. Researcher unlocks the pre-experiment battery.
2. Participant completes PSS-10.
3. Participant completes pre-experiment VAS-F.
4. App records pre-assessment completion and experiment-start marker.
5. App returns to a locked lab status while the external experiment runs.
6. Researcher unlocks the post-experiment battery.
7. Participant completes post-experiment VAS-F.
8. App records experiment-end and lab-session completion.

Regular EMA, PVT-B, Flanker, and CBI-S batteries do not appear on the laboratory
day.

### PSS-10

- Administered before the experiment only.
- Exact 10 items with the last-month recall period.
- Two items per page.
- Response options: 0 Never, 1 Almost Never, 2 Sometimes, 3 Fairly Often,
  4 Very Often.
- Items 4, 5, 7, and 8 are reverse-scored.
- Total score range: 0-40.
- Raw responses, scored responses, total, timestamps, and instrument/scoring
  versions are exported.

### VAS-F

- All 18 approved items and endpoint anchors.
- Administered before and after the experiment.
- Electronic instrument version: `vas-f-electronic-0-100-v1`.
- Two items per page.
- Continuous horizontal 0-100 slider with integer storage.
- No default response and no intermediate category labels.
- Endpoint phrases are shown at the ends of the response line.
- The marker appears only after the participant taps or drags.
- Fatigue subscale: items 1-5 and 11-18.
- Energy subscale: items 6-10.
- Raw items, subscale scores, assessment phase, lab session, timestamps, and
  instrument/scoring versions are exported.

Because phone displays cannot reproduce a literal 100 mm line consistently,
the electronic version is explicitly distinguished from the paper instrument.

## CBI-S presentation

- Retain the validated five response categories: Never, Rarely, Sometimes,
  Frequently, Always.
- Do not convert the scale to 1-7.
- Present two items per page, producing 13 pages for 25 items.
- Keep page boundaries within a CBI-S domain where possible.
- The final page contains item 25.
- Use a five-position discrete slider with no default selection and no
  misleading thumb at the minimum before interaction.
- Display verbal and numeric selection feedback.
- Enable Next only after all visible questions are answered.
- Show question range and a progress bar.
- Autosave every answer in the encrypted draft.
- Support Back and a final review screen with navigation to a selected page.
- Make submitted answers and scores read-only.

## Data model and export

New event families must preserve participant ID, deployment ID, study-relative
day, phase, source timestamp with offset, protocol version, app version, schema
version, task/battery/attempt IDs, and lab session where relevant.

The encrypted DWIE package continues to include human-readable CSV files after
authorized decryption. Add or update:

- sensing events and derived daily/hourly features;
- sensing coverage;
- PVT-B trials and session summaries;
- Flanker trials and session summaries;
- PSS-10 item responses and total;
- VAS-F item responses and pre/post subscale summaries;
- CBI-S item responses and domain summaries;
- lab session timeline;
- data dictionary describing units, missingness, thresholds, and versions.

Schema changes require a version increment and backward-compatible loading of
existing encrypted local records. Existing participant data must not be erased
or silently reinterpreted.

## Reliability and failure handling

- Startup failure must not block access to already-scheduled active tasks when
  safe local state is available.
- Permission denial degrades only the affected passive stream and produces a
  clear coverage state.
- Background scheduling records last successful checkpoints and missed ranges.
- Reboots, clock/time-zone changes, app upgrades, and permission changes are
  explicit operational events.
- Cognitive trials use monotonic clocks for RT and wall-clock timestamps only
  for alignment.
- Draft questionnaire responses survive process termination.
- Duplicate events are prevented through deterministic interval/session IDs or
  repository idempotency.

## Verification

Implementation is complete only after:

- unit tests cover sensing aggregation, privacy filtering, checkpoint
  idempotency, reboot/reset handling, derived features, and exports;
- fake-clock tests cover all PVT-B and Flanker timing boundaries;
- widget tests verify fixed-size Flanker arrows, dedicated PVT-B response area,
  no default questionnaire responses, pagination, drafts, and lab locking;
- study-engine tests cover lab-date/PIN/state transitions and disallow invalid
  sequence changes;
- migration tests load records written by the current schema;
- export tests verify every new CSV and the data dictionary;
- Android integration checks cover Usage Access, Activity Recognition,
  foreground collection, battery settings, process restart, and device reboot;
- manual testing is completed on at least one Samsung phone and one non-Samsung
  Android phone, with display size and text scaling variants;
- `flutter analyze` and the complete automated test suite pass.

## Research references

- Basner M, Mollicone D, Dinges DF. Validity and Sensitivity of a Brief
  Psychomotor Vigilance Test (PVT-B) to Total and Partial Sleep Deprivation.
  Acta Astronautica. 2011;69:949-959.
- Young SR et al. Mobile Toolbox remote measures of executive function and
  processing speed: development and validation. 2024.
- Cohen S, Kamarck T, Mermelstein R. A global measure of perceived stress.
  Journal of Health and Social Behavior. 1983;24:386-396.
- Lee KA, Hicks G, Nino-Murcia G. Validity and reliability of a scale to assess
  fatigue. Psychiatry Research. 1991;36:291-298.
- Android Developers: UsageStatsManager, ApplicationInfo categories, motion
  sensors, and foreground-service health documentation.
- Rohani DA et al. Systematic review of smartphone-based passive sensing for
  health and wellbeing. 2018.
- Sequeira L et al. Digital phenotyping for mental health of college students:
  a clinical review. 2020.

