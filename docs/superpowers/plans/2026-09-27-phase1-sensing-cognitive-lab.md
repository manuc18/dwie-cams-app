# DWIE Phase 1 Sensing, Cognitive Tasks, and Lab Assessments Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the approved Android participant-app update with reliable minimized passive sensing, fixed PVT-B and Flanker tasks, supervised lab questionnaires, improved CBI-S pagination, and analysis-ready encrypted exports.

**Architecture:** Keep CARP as the sensing runtime, replace lifecycle-only app-usage sampling with one periodic historic probe, and derive analysis features deterministically at export time from minimized raw events. Keep cognitive protocols as pure Dart domain objects, keep questionnaire instruments/scoring separate from widgets, and add an explicit lab state machine gated by the existing researcher authenticator. Version all changed instruments and the export schema together.

**Tech Stack:** Flutter/Dart, Kotlin Android bridge, CARP Mobile Sensing, encrypted SQLite repository, `archive`/`cryptography` export pipeline, Flutter widget/unit/integration tests.

**Spec:** `docs/superpowers/specs/2026-09-27-phase1-sensing-cognitive-lab-design.md`

## Global Constraints

- Android first; preserve existing saved participant data and load older schema events.
- Sleep is neither collected nor inferred, and Samsung Digital Wellbeing is not read.
- Never persist or export app labels, package identifiers, content, precise location, network identifiers, or physiological claims from collection heartbeats.
- PVT-B uses a three-minute scored block, 0-3 second blank delay after one-second feedback, 30-second response timeout, `<100 ms` false starts, and `>=355 ms` lapses.
- Flanker uses 50 scored trials, a 100 ms flanker lead, 2,000 ms response deadline, approximately one-third incongruent trials, and balanced 500/1,250/2,000 ms inter-trial intervals.
- PSS-10 is pre-experiment only; VAS-F is pre and post; regular remote batteries do not run on lab day.
- CBI-S retains its five validated response categories and shows two questions per page.
- All reaction-time calculations use monotonic clocks; wall-clock timestamps exist only for study alignment.
- Preserve unrelated dirty-worktree changes and generated platform folders.

## Review Focus

- Process death or permission loss between sensing checkpoints must produce an explicit coverage gap, not duplicated or invented measurements; Task 7 tests checkpoint intervals, overlap, and missing coverage.
- Device reboot resetting the cumulative step counter must never create negative daily steps; Task 8 tests reset boundaries and daily/hourly aggregation.
- Backgrounding during an unlocked lab questionnaire must relock access without losing the encrypted draft; Task 6 tests lifecycle locking and resumption.
- A press at exactly 100 ms or 355 ms must receive the intended PVT-B boundary classification; Task 1 tests both boundaries.
- A compact phone with large text scaling must not change arrow geometry or make questionnaire actions unreachable; Tasks 2, 4, and 6 include compact-layout widget tests.

---

### Task 1: Lock PVT-B domain timing and scoring

**Files:**
- Modify: `lib/study/pvt.dart`
- Modify: `test/study/pvt_test.dart`

**Interfaces:**
- Produces: `PvtProtocol.standard`, `PvtClassifier.classify(...)`, `PvtTrial.toJson()`, and `PvtSummary.toJson()` used by Task 2 and the existing export service.
- Consumes: no new interfaces.

- [ ] **Step 1: Write failing protocol and boundary tests**

Add tests asserting practice `10s`, scored duration `3m`, blank delay `0..3s`, feedback `1s`, timeout `30s`, `<100 ms` false start, `100..354 ms` valid, `355 ms` lapse, and `30,000 ms` omission representation.

- [ ] **Step 2: Run the focused test and verify RED**

Run: `flutter test test/study/pvt_test.dart`

Expected: FAIL because the current maximum delay is four seconds and sub-100 ms post-stimulus responses are not classified as false starts.

- [ ] **Step 3: Implement the protocol boundary changes**

Add `minimumValidResponseMs`, set `maximumDelay` to three seconds, classify `responseMs < 100` as `falseStart`, classify `responseMs >= 355` as `lapse`, and expose `overallPerformanceScore` plus reciprocal/decile measures in `PvtSummary`.

- [ ] **Step 4: Add failing serialization and summary tests**

Assert that trial JSON includes trial index, assigned delay, onset/response monotonic values, classification, and aligned timestamps; assert summary counts and `1 - (false starts + lapses) / all trials`.

- [ ] **Step 5: Implement the minimal model/serialization additions and run GREEN**

Run: `flutter test test/study/pvt_test.dart`

Expected: PASS.

- [ ] **Step 6: Run the full suite and commit**

Run: `flutter test`

Commit: `feat: standardize PVT-B protocol and scoring`

### Task 2: Rebuild the PVT-B participant interaction

**Files:**
- Modify: `lib/ui/participant/pvt_screen.dart`
- Modify: `test/ui/pvt_screen_test.dart`
- Modify: `test/visual/participant_visual_test.dart`

**Interfaces:**
- Consumes: PVT-B boundaries and models from Task 1; existing `AppController.completePvt(...)`.
- Produces: a dedicated response-button UI and correctly timestamped `PvtSessionResult`.

- [ ] **Step 1: Write failing widget tests for separated controls**

Assert the 240x140 dp stimulus panel, dark-red/yellow semantics, 48 sp monospaced counter, 280x72/82%-width PRESS button, 32 dp minimum separation, ignored background/stimulus taps, and premature PRESS classification.

- [ ] **Step 2: Run the focused test and verify RED**

Run: `flutter test test/ui/pvt_screen_test.dart`

Expected: FAIL because the current whole-screen `InkWell` accepts taps and uses a circular target.

- [ ] **Step 3: Implement the fixed layout and state machine**

Keep the response button mounted for every trial state, keep the stimulus panel geometry fixed, use a `Stopwatch` for RT, refresh only the rendered counter every 50 ms, complete an in-flight trial after the three-minute boundary, and never start another trial afterward.

- [ ] **Step 4: Add fake-clock tests for late response and timeout**

Assert a 10-second response is retained as a lapse, a 30-second no-response is an omission, feedback lasts one second, and no new trial starts after time expiry.

- [ ] **Step 5: Run focused, visual, then full tests**

Run: `flutter test test/ui/pvt_screen_test.dart test/visual/participant_visual_test.dart`

Run: `flutter test`

Expected: PASS.

- [ ] **Step 6: Commit**

Commit: `feat: separate PVT-B stimulus and response control`

### Task 3: Implement the 50-trial Flanker protocol

**Files:**
- Modify: `lib/study/flanker.dart`
- Modify: `test/study/flanker_test.dart`

**Interfaces:**
- Produces: `FlankerProtocol.standard`, seeded `FlankerSequenceGenerator.generate()`, trial ISI assignments, and rate/interference summaries used by Task 4 and export.
- Consumes: no new interfaces.

- [ ] **Step 1: Write failing protocol and sequence tests**

Assert 100 ms flanker lead, 2,000 ms deadline, 50 scored trials, 33 congruent/17 incongruent, direction balance differing by at most one, balanced 500/1,250/2,000 ms ISIs differing by at most one, deterministic seed output, and no runs longer than three for condition or target direction.

- [ ] **Step 2: Run the focused test and verify RED**

Run: `flutter test test/study/flanker_test.dart`

Expected: FAIL against the current 500/1,500/300 ms, 50/50 generator.

- [ ] **Step 3: Implement the exact protocol and generator**

Add `flankerLeadDuration`, `scoredTrialCount`, and `interTrialIntervals`; extend `FlankerTrialSpec` with `interTrialInterval`; generate the fixed ratio and balanced directions/ISIs before constrained pseudorandom shuffling.

- [ ] **Step 4: Write failing summary tests**

Assert correct-trials-per-second primary score, overall/congruency accuracy, congruent/incongruent median RT, RT/accuracy costs, anticipations, and omissions.

- [ ] **Step 5: Implement summary fields, run focused and full tests**

Run: `flutter test test/study/flanker_test.dart`

Run: `flutter test`

Expected: PASS.

- [ ] **Step 6: Commit**

Commit: `feat: align Flanker with mobile arrow matching protocol`

### Task 4: Fix Flanker rendering and execution

**Files:**
- Modify: `lib/ui/participant/flanker_screen.dart`
- Modify: `test/ui/flanker_screen_test.dart`
- Modify: `test/visual/participant_visual_test.dart`

**Interfaces:**
- Consumes: protocol, specs, and summaries from Task 3; existing `AppController.completeFlanker(...)`.
- Produces: trial records with flanker onset, center onset, response, timeout, and assigned ISI.

- [ ] **Step 1: Write failing geometry and orientation tests**

Assert five identical keyed arrow cells, equal constraints, vector/icon rendering rather than one Unicode string, landscape orientation while mounted, restoration on dispose, and reachable controls on a compact large-text viewport.

- [ ] **Step 2: Run the focused test and verify RED**

Run: `flutter test test/ui/flanker_screen_test.dart`

Expected: FAIL because arrows are currently one proportional text run.

- [ ] **Step 3: Implement staged arrow presentation**

Render four flankers, add the center after 100 ms without moving any cell, start the monotonic response clock at center onset, use separate left/right buttons, apply the trial-specific ISI, and stop after exactly 50 scored trials.

- [ ] **Step 4: Add fake-clock interaction tests**

Assert the center is absent before 100 ms, the response closes at 2,000 ms, RT begins at center onset, and the 50th scored trial completes the session.

- [ ] **Step 5: Run focused, visual, then full tests and commit**

Run: `flutter test test/ui/flanker_screen_test.dart test/visual/participant_visual_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `fix: standardize Flanker timing and arrow geometry`

### Task 5: Add PSS-10, electronic VAS-F, and lab state models

**Files:**
- Create: `lib/study/pss10_instrument.dart`
- Create: `lib/study/vas_f_instrument.dart`
- Create: `lib/study/lab_assessment.dart`
- Create: `test/study/pss10_instrument_test.dart`
- Create: `test/study/vas_f_instrument_test.dart`
- Create: `test/study/lab_assessment_test.dart`
- Modify: `lib/study/study_models.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/app/app_controller.dart`
- Modify: `test/study/study_engine_test.dart`

**Interfaces:**
- Produces: `Pss10Instrument`, `Pss10Response`, `VasFInstrument`, `VasFResponse`, `LabAssessmentPhase`, and lab transition methods used by Task 6 and Task 9.
- Consumes: existing `StudyEvent`, `SourceTimestamp`, `ResearcherAuthenticator`, and repository append semantics.

- [ ] **Step 1: Write failing PSS-10 instrument/scoring tests**

Assert the supplied ten prompts and five anchors, reverse scoring for items 4/5/7/8, range 0-40, response completeness, and `pss-10-en-v1`/scoring version fields.

- [ ] **Step 2: Implement PSS-10 and run GREEN**

Run: `flutter test test/study/pss10_instrument_test.dart`

Expected: PASS after observing RED first.

- [ ] **Step 3: Write failing VAS-F instrument/scoring tests**

Assert all supplied 18 prompt/anchor pairs, integer range 0-100, fatigue items 1-5/11-18, energy items 6-10, completeness, pre/post phase, and `vas-f-electronic-0-100-v1` versioning.

- [ ] **Step 4: Implement VAS-F and run GREEN**

Run: `flutter test test/study/vas_f_instrument_test.dart`

Expected: PASS after observing RED first.

- [ ] **Step 5: Write failing lab state-machine tests**

Assert lab-date-only access; sequence locked -> pre PSS -> pre VAS-F -> experiment -> post VAS-F -> complete; no PSS post; no post before pre; immutable submissions; stable lab session ID; and existing events reconstruct state after restart.

- [ ] **Step 6: Implement event types and controller/engine transitions**

Add explicit start, draft, submit, experiment-start/end, and completion events without changing existing event meanings. Reject invalid transitions with `StateError` and keep older records readable.

- [ ] **Step 7: Run focused and full tests and commit**

Run: `flutter test test/study/pss10_instrument_test.dart test/study/vas_f_instrument_test.dart test/study/lab_assessment_test.dart test/study/study_engine_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: add supervised lab assessment domain`

### Task 6: Build the researcher-gated lab questionnaire UI

**Files:**
- Create: `lib/ui/common/continuous_vas_slider.dart`
- Create: `lib/ui/participant/lab_gate_screen.dart`
- Create: `lib/ui/participant/pss10_screen.dart`
- Create: `lib/ui/participant/vas_f_screen.dart`
- Create: `lib/ui/participant/lab_session_screen.dart`
- Create: `test/ui/lab_session_screen_test.dart`
- Create: `test/ui/pss10_screen_test.dart`
- Create: `test/ui/vas_f_screen_test.dart`
- Modify: `lib/ui/participant/today_screen.dart`
- Modify: `lib/ui/participant/participant_home_screen.dart`
- Modify: `test/ui/today_screen_test.dart`

**Interfaces:**
- Consumes: lab instruments/state methods from Task 5 and the existing `ResearcherAuthenticator.authenticate(String)`.
- Produces: PIN-gated pre/post participant flows and encrypted draft calls through `AppController`.

- [ ] **Step 1: Write failing gate and sequence widget tests**

Assert non-lab dates hide/disable the lab flow, the lab date requires the existing six-digit PIN, wrong PIN follows lockout handling, pre opens PSS then VAS-F, post remains locked until pre completion, and researcher tools never appear in the participant handoff flow.

- [ ] **Step 2: Run focused tests and verify RED**

Run: `flutter test test/ui/lab_session_screen_test.dart test/ui/today_screen_test.dart`

Expected: FAIL because participant-facing start/end controls are currently unprotected.

- [ ] **Step 3: Implement lab gate and participant session shell**

Reuse `ResearcherAuthenticator`; keep authorization in memory; clear it on `AppLifecycleState.inactive`, `paused`, or `detached`; route only to the currently valid lab phase.

- [ ] **Step 4: Write failing PSS/VAS pagination and draft tests**

Assert two questions/items per page, no defaults, Next gating, autosave, Back, restart restoration, exact PSS labels, unlabelled continuous VAS interior, 0-100 bounds, and immutable completed responses.

- [ ] **Step 5: Implement the questionnaire widgets**

Use five explicit PSS response choices and a custom VAS control whose marker does not render before interaction. Persist drafts through controller events after each response.

- [ ] **Step 6: Add background/relock and compact-layout tests**

Assert backgrounding relocks without discarding a draft and all actions remain reachable at compact size with large text.

- [ ] **Step 7: Run focused, visual, full tests and commit**

Run: `flutter test test/ui/lab_session_screen_test.dart test/ui/pss10_screen_test.dart test/ui/vas_f_screen_test.dart test/ui/today_screen_test.dart test/visual/participant_visual_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: add researcher-gated lab questionnaires`

### Task 7: Paginate CBI-S two items at a time

**Files:**
- Modify: `lib/ui/common/discrete_response_slider.dart`
- Modify: `lib/ui/participant/cbi_s_screen.dart`
- Modify: `test/ui/cbi_s_screen_test.dart`
- Modify: `test/visual/participant_visual_test.dart`

**Interfaces:**
- Consumes: existing `CbiSInstrument`, draft and submit controller methods.
- Produces: reusable truly-unselected discrete slider state and 13-page CBI-S flow.

- [ ] **Step 1: Write failing unselected-slider and pagination tests**

Assert no thumb/value implies Never before interaction, two questions per normal page, item 25 alone, same-domain boundaries where possible, both responses required for Next, range progress, autosave, Back, and page restoration to first incomplete item.

- [ ] **Step 2: Run the focused test and verify RED**

Run: `flutter test test/ui/cbi_s_screen_test.dart`

Expected: FAIL against the current one-item pages and minimum-positioned slider.

- [ ] **Step 3: Implement the custom unselected state and page model**

Keep the validated five anchors; render an empty track/no selected thumb until first interaction; group indices as domain-preserving pairs and a final singleton.

- [ ] **Step 4: Write failing review-screen tests and implement review navigation**

Assert all 25 answers appear as answered, selecting an item returns to its page, and Submit is available only when complete.

- [ ] **Step 5: Run focused, visual, full tests and commit**

Run: `flutter test test/ui/cbi_s_screen_test.dart test/visual/participant_visual_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: streamline CBI-S questionnaire flow`

### Task 8: Make app usage periodic and preserve minimized intervals

**Files:**
- Modify: `lib/sensing/cams_sensing_service.dart`
- Modify: `lib/sensing/sensing_service.dart`
- Modify: `test/sensing/cams_measurement_mapper_test.dart`
- Create: `test/sensing/cams_protocol_test.dart`
- Modify: `lib/ui/setup/permission_setup_screen.dart`
- Modify: `lib/ui/participant/about_data_screen.dart`

**Interfaces:**
- Produces: 15-minute historic app-usage interval events with category, duration, interval start/end, and stable interval key; minimized step/screen/battery/connectivity/coverage events consumed by Task 9.
- Consumes: CARP `PeriodicTrigger`, `HistoricSamplingConfiguration.lastTime`, Android category lookup, and existing repository append.

- [ ] **Step 1: Write failing protocol tests**

Assert APP_USAGE is controlled by one `PeriodicTrigger(period: 15 minutes)` that fires immediately on sensing resume, not by `AppLifecycleTrigger`; retain the foreground health task for screen, steps, battery, connectivity, and collection heartbeat.

- [ ] **Step 2: Run the focused protocol test and verify RED**

Run: `flutter test test/sensing/cams_protocol_test.dart`

Expected: FAIL because current usage sampling is lifecycle-resume only.

- [ ] **Step 3: Expose a testable protocol builder and implement periodic usage**

Extract `SmartphoneStudyProtocol buildDwieProtocol(Enrollment)` and use one 15-minute periodic historic app-usage measure. Document that CARP fires the periodic trigger immediately on resume and advances its persistent `lastTime` checkpoint.

- [ ] **Step 4: Write failing minimized interval-mapping tests**

Assert category duration plus interval start/end/stable key are retained; package/name/last-foreground fields are absent from payload and serialized event JSON; malformed or negative intervals are ignored.

- [ ] **Step 5: Implement mapping, copy, and full-test updates**

Parse the app-usage start/end fields, generate a deterministic interval/category key, preserve broad categories only, and update consent/setup copy without mentioning Digital Wellbeing or sleep.

- [ ] **Step 6: Run focused and full tests and commit**

Run: `flutter test test/sensing/cams_protocol_test.dart test/sensing/cams_measurement_mapper_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: collect periodic minimized app usage`

### Task 9: Derive sensing features and coverage at export

**Files:**
- Create: `lib/sensing/sensing_feature_deriver.dart`
- Create: `test/sensing/sensing_feature_deriver_test.dart`
- Modify: `lib/export/study_export_service.dart`
- Modify: `test/export/study_export_service_test.dart`

**Interfaces:**
- Consumes: minimized raw sensing events from Task 8 and existing source timestamps.
- Produces: `SensingFeatureDeriver.derive(Iterable<StudyEvent>) -> SensingFeatureBundle`, plus daily/hourly feature and coverage CSVs in the encrypted export.

- [ ] **Step 1: Write failing screen-session feature tests**

Assert daily screen-on duration, unlock count, session count, mean/median/max session, short-session count, time-of-day durations, late-night duration, and open/unpaired event coverage flags.

- [ ] **Step 2: Implement screen features and run GREEN**

Run: `flutter test test/sensing/sensing_feature_deriver_test.dart`

Expected: PASS after observing RED first.

- [ ] **Step 3: Write failing app/category feature tests**

Assert local-day/time-block category totals and proportions, switching/session metrics only when event fidelity supports them, no package identity, overlap deduplication by stable interval key, and classification coverage including `other`.

- [ ] **Step 4: Implement app features and run GREEN**

Run the same focused test; expected PASS.

- [ ] **Step 5: Write failing step/reset/walking-proxy tests**

Assert hourly/daily deltas, reset boundaries without negative steps, missing-phone/sensor coverage, and `screen_walking_proxy` overlap without naming it verified walking.

- [ ] **Step 6: Implement step and overlap features and run GREEN**

Run the same focused test; expected PASS.

- [ ] **Step 7: Write failing export tests and add CSVs/data dictionary**

Assert `sensing_daily.csv`, `sensing_hourly.csv`, and `sensing_coverage.csv` contain units, feature-version columns, missingness/coverage markers, and no forbidden identifiers.

- [ ] **Step 8: Run focused and full tests and commit**

Run: `flutter test test/sensing/sensing_feature_deriver_test.dart test/export/study_export_service_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: export analysis-ready sensing features`

### Task 10: Export lab instruments and migrate the release schema

**Files:**
- Modify: `lib/study/study_models.dart`
- Modify: `lib/export/study_export_service.dart`
- Modify: `test/export/study_export_service_test.dart`
- Modify: `test/storage/encrypted_sqlite_repository_test.dart`
- Modify: `README.md`
- Modify: `docs/device-validation.md`

**Interfaces:**
- Consumes: task/session results from Tasks 1-7 and sensing bundle from Task 9.
- Produces: the new export schema, backward-compatible event reader, data dictionary, and operator documentation.

- [ ] **Step 1: Write failing lab/task export tests**

Assert PSS item/score CSV, VAS-F item/pre-post summary CSV, lab timeline, CBI item/domain files, revised PVT/Flanker columns, stable instrument/scoring versions, and no post PSS record.

- [ ] **Step 2: Run the focused export test and verify RED**

Run: `flutter test test/export/study_export_service_test.dart`

Expected: FAIL because the new event families and CSVs do not exist.

- [ ] **Step 3: Implement export grouping and dictionary entries**

Keep raw item/trial files separate from session summaries; include participant/deployment/session/day/period/attempt alignment fields and explicit units/thresholds.

- [ ] **Step 4: Write failing migration tests**

Load current-schema fixtures and new-schema fixtures into the repository, asserting both reconstruct the study and export without deleting or reinterpreting old records.

- [ ] **Step 5: Increment schema/protocol/app versions and implement compatibility**

Use a single new schema version for this release; default missing older fields only where their historical meaning is unambiguous.

- [ ] **Step 6: Update README and device validation checklist**

Document permissions, no-sleep boundary, Samsung/non-Samsung checks, lab flow, same-device cognitive testing, export files, and Firebase release installation/update instructions.

- [ ] **Step 7: Run focused and full tests and commit**

Run: `flutter test test/export/study_export_service_test.dart test/storage/encrypted_sqlite_repository_test.dart`

Run: `flutter test`

Expected: PASS.

Commit: `feat: export and document phase1 protocol update`

### Task 11: Android integration, analysis, and release verification

**Files:**
- Modify if tests require: `android/app/src/main/AndroidManifest.xml`
- Modify if tests require: `android/app/src/main/kotlin/org/dwie/research/dwie_cams_app/MainActivity.kt`
- Create or modify: `integration_test/participant_protocol_test.dart`
- Modify: `pubspec.yaml`
- Modify: `CHANGELOG.md` if present

**Interfaces:**
- Consumes: all prior tasks.
- Produces: verified Android release artifacts and recorded validation evidence.

- [ ] **Step 1: Add an integration test for the complete participant path**

Cover enrollment, permission degradation, a regular morning/evening battery, scheduled CBI/Flanker days, lab-day locked pre/post flow, process-state restoration, and export creation using fakes where Android settings cannot be automated.

- [ ] **Step 2: Run integration and full Dart tests**

Run: `flutter test integration_test/participant_protocol_test.dart`

Run: `flutter test`

Expected: PASS.

- [ ] **Step 3: Run static analysis and formatting checks**

Run: `dart format --output=none --set-exit-if-changed lib test integration_test`

Run: `flutter analyze`

Expected: exit 0 with no diagnostics.

- [ ] **Step 4: Build Android debug and signed release artifacts**

Run: `flutter build apk --debug`

Run the repository's configured signed release command.

Expected: both builds exit 0; release signing is confirmed by `apksigner verify --verbose`.

- [ ] **Step 5: Perform the device matrix checklist**

On one Samsung and one non-Samsung Android device, verify launcher startup, Usage Access, Activity Recognition, visible collection service, battery settings guidance, background/restart recovery, PVT/Flanker touch timing, compact/large-text layouts, lab PIN relock, and decryptable export contents. Record unavailable hardware checks explicitly rather than claiming them.

- [ ] **Step 6: Run the complete verification suite again and commit evidence**

Run: `flutter test && flutter analyze && flutter build apk --debug`

Expected: exit 0 for every command.

Commit: `test: verify phase1 sensing and assessment release`

