# DWIE Assessment Battery and Startup Reliability Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver a signed Android participant app that always opens independently of passive-sensing health and implements the approved 15-day EMA, twice-daily PVT-B, evening Flanker, and CBI-S protocol with encrypted persistence and reproducible exports.

**Architecture:** Split startup into fatal core restoration and recoverable background-service initialization. Add a pure, versioned battery schedule and append-only assessment events to the existing encrypted repository; keep reaction-time engines and scoring pure and testable, with thin Flutter screens driven by injectable clocks/protocol durations. Extend the current verified `.dwie` export with raw trial, response, attempt, and derived session tables.

**Tech Stack:** Flutter/Dart, Material 3, sqflite, cryptography AES-GCM, flutter_secure_storage, CARP Mobile Sensing, flutter_local_notifications, flutter_test.

**Spec:** `docs/superpowers/specs/2026-09-23-assessment-battery-startup-reliability-design.md`

## Global Constraints

- Android-first participant app; Phase 1 participants are students only.
- Study day 8 is the lab day; no EMA or PVT may be scheduled on that day.
- Morning window remains 07:00-11:00 and evening window remains 18:00-22:00 local wall-clock time.
- Timed PVT and Flanker tests use a monotonic clock and portrait orientation.
- Existing schema versions 1 and 2 must remain readable without reenrollment or data deletion.
- Schema version 3 stores both ordinal study day 1-15 and relative study day -7 to +7.
- No production code is written before the owning test is observed failing for the expected reason.
- Do not copy Inquisit or Mobile Toolbox source code, scoring code, or visual assets.
- Preserve unrelated working-tree changes in `.metadata`, `analysis_options.yaml`, `devtools_options.yaml`, `macos/`, `test/widget_test.dart`, and `web/`.

## Review Focus

- Existing enrolled participant with a sensing-start exception: participant home and assessments must still open, while Study Status reports a recoverable collection problem.
- Existing encrypted database with a missing secure key: app must show a fatal recovery code without generating a replacement key or overwriting the database.
- App lifecycle interruption during PVT/Flanker: attempt is aborted and cannot be counted as complete; a fresh attempt starts from practice.
- Calendar day 8 and time-zone-offset changes: no EMA/PVT is exposed on lab day, while CBI-S remains available only in the evening.
- Version 1/2 export compatibility: legacy EMA remains readable and new tables do not alter or omit previous records.

---

### Task 1: Decouple participant startup from passive sensing and restore background prerequisites

**Files:**
- Modify: `lib/main.dart`
- Modify: `lib/app/app_controller.dart`
- Modify: `lib/app/app_bootstrap.dart`
- Modify: `lib/storage/secure_key_store.dart`
- Modify: `lib/sensing/sensing_service.dart`
- Modify: `android/app/src/main/AndroidManifest.xml`
- Create: `test/support/test_fixtures.dart`
- Test: `test/app/app_bootstrap_test.dart`
- Test: `test/app/app_controller_startup_test.dart`
- Test: `test/storage/secure_key_store_test.dart`
- Test: `test/tooling/release_scripts_test.dart`

**Interfaces:**
- Produces: `AppController.initializeCore()`, `AppController.initializeBackgroundServices()`, `AppController.retryCollection()`, `CollectionHealth.code`, `SecureKeyStore.readDatabaseKey()`, `SecureKeyStore.createDatabaseKey()`, and shared `test/support/test_fixtures.dart` fakes/builders.
- Preserves: `AppController.initialize()` as a test/helper convenience that awaits both phases, without using it in production bootstrap.

- [ ] **Step 1: Write failing controller startup tests**

Create `test/support/test_fixtures.dart` with `activeEnrollment`, `seededRepository({required bool setupComplete})`, `clockAt(String)`, `sequentialIds()`, `ThrowingSensingService`, and `CountingSensingService`. Use those real fakes in `test/app/app_controller_startup_test.dart`:

```dart
test('sensing failure does not fail core initialization', () async {
  final controller = AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: ThrowingSensingService(StateError('wake lock missing')),
    now: clockAt('2026-12-01T08:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );

  await controller.initializeCore();
  await controller.initializeBackgroundServices();

  expect(controller.isInitialized, isTrue);
  expect(controller.enrollment, activeEnrollment);
  expect(controller.collectionHealth.state, CollectionHealthState.attentionNeeded);
  expect(controller.collectionHealth.code, 'foreground_service_start_failed');
});

test('concurrent collection retries perform one sensing start', () async {
  final sensing = CountingSensingService();
  final controller = enrolledController(sensing: sensing);
  await controller.initializeCore();
  await Future.wait(<Future<void>>[
    controller.retryCollection(),
    controller.retryCollection(),
  ]);
  expect(sensing.startCalls, 1);
});
```

- [ ] **Step 2: Run startup tests and verify RED**

Run: `flutter test test/app/app_controller_startup_test.dart`

Expected: compile failure because the two-phase methods and `CollectionHealth.code` do not exist.

- [ ] **Step 3: Implement two-phase startup and single-flight sensing**

Split controller restoration from recoverable services:

```dart
Future<void> initializeCore() async {
  if (isInitialized) return;
  await _repository.initialize();
  enrollment = await _repository.loadEnrollment();
  protocol = await _repository.loadProtocol() ?? const StudyProtocolConfig.phase1();
  final existingEvents = await _repository.events();
  setupComplete = existingEvents.any((event) => event.type == EventType.setupCompleted);
  if (enrollment != null) await _createEngine();
  _healthSubscription ??= _sensingService.health.listen(_onCollectionHealth);
  isInitialized = true;
  notifyListeners();
}

Future<void> initializeBackgroundServices() async {
  await refreshPermissionsSafely();
  await retryCollection();
  await _synchronizeNotificationsSafely();
}

Future<void> retryCollection() => _collectionStart ??=
    _startCollectionSafely().whenComplete(() => _collectionStart = null);
```

Map prerequisite gaps and exceptions to stable `CollectionHealth.code` values. Do not rethrow sensing or notification exceptions into `AppBootstrap`.

- [ ] **Step 4: Write failing secure-key preservation tests**

Add tests proving an existing database with no secure key throws `DatabaseKeyUnavailableException`, while a first install creates exactly one key:

```dart
test('existing database without key is never assigned a replacement key', () async {
  final store = MemorySecureKeyStore.withoutDatabaseKey();
  final database = File('${directory.path}/dwie-study.db')..writeAsBytesSync(<int>[1]);

  await expectLater(
    loadDatabaseKeyFor(database: database, store: store),
    throwsA(isA<DatabaseKeyUnavailableException>()),
  );
  expect(store.databaseKeyCreationCount, 0);
});
```

- [ ] **Step 5: Run secure-key test and verify RED**

Run: `flutter test test/storage/secure_key_store_test.dart`

Expected: compile failure because read/create operations and the exception do not exist.

- [ ] **Step 6: Separate secure-key read and creation**

Replace implicit creation with explicit methods and a path-aware loader:

```dart
abstract interface class SecureKeyStore {
  Future<SecretKey?> readDatabaseKey();
  Future<SecretKey> createDatabaseKey();
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

Future<SecretKey> loadDatabaseKeyFor({
  required File database,
  required SecureKeyStore store,
}) async {
  final existing = await store.readDatabaseKey();
  if (existing != null) return existing;
  if (await database.exists()) throw const DatabaseKeyUnavailableException();
  return store.createDatabaseKey();
}
```

Update `MemorySecureKeyStore` and all callers. Classify fatal bootstrap failures with participant-safe codes without showing raw exception strings.

- [ ] **Step 7: Write failing bootstrap rendering test**

Add a test whose loader returns after core initialization while background sensing remains pending, and assert the participant UI is visible before sensing completes.

Run: `flutter test test/app/app_bootstrap_test.dart`

Expected: FAIL because the current production loader waits for controller initialization as one operation.

- [ ] **Step 8: Return runtime after core restoration**

In `buildAppRuntime`, await `initializeCore()`, create `AppRuntime`, schedule `initializeBackgroundServices()` with `unawaited`, and return. Keep fatal secure-key/database errors in the bootstrap error surface with stable codes and Retry.

- [ ] **Step 9: Write failing manifest assertion**

Extend `test/tooling/release_scripts_test.dart`:

```dart
expect(manifest, contains('<uses-permission android:name="android.permission.WAKE_LOCK" />'));
expect(manifest, isNot(contains('android.permission.WAKE_LOCK" tools:node="remove"')));
expect(manifest, contains('android:foregroundServiceType="health"'));
expect(manifest, isNot(contains('android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />')));
```

- [ ] **Step 10: Run manifest test and verify RED**

Run: `flutter test test/tooling/release_scripts_test.dart`

Expected: FAIL because `WAKE_LOCK` is currently removed.

- [ ] **Step 11: Restore the wake-lock declaration**

Change only the wake-lock line to:

```xml
<uses-permission android:name="android.permission.WAKE_LOCK" />
```

Keep the direct battery-optimization exemption permission removed.

- [ ] **Step 12: Verify Task 1**

Run:

```bash
dart format lib test
flutter test test/app/app_bootstrap_test.dart test/app/app_controller_startup_test.dart test/storage/secure_key_store_test.dart test/tooling/release_scripts_test.dart
flutter analyze
```

Expected: all named tests pass and analysis is clean.

- [ ] **Step 13: Commit Task 1**

```bash
git add lib/main.dart lib/app/app_controller.dart lib/app/app_bootstrap.dart lib/storage/secure_key_store.dart lib/sensing/sensing_service.dart android/app/src/main/AndroidManifest.xml test/support/test_fixtures.dart test/app/app_bootstrap_test.dart test/app/app_controller_startup_test.dart test/storage/secure_key_store_test.dart test/tooling/release_scripts_test.dart
git commit -m "fix: keep assessments available when sensing fails"
```

---

### Task 2: Add schema-v3 task schedule and battery progress

**Files:**
- Create: `lib/study/task_schedule.dart`
- Modify: `lib/study/study_models.dart`
- Modify: `lib/study/study_schedule.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/storage/study_repository.dart`
- Test: `test/study/task_schedule_test.dart`
- Modify: `test/study/study_schedule_test.dart`
- Modify: `test/study/study_engine_test.dart`

**Interfaces:**
- Produces: `TaskKind`, `BatteryTask`, `BatteryPlan`, `BatteryProgress`, `StudySchedule.ordinalDayAt()`, `StudyTaskSchedule.planFor()`, version-3 attempt/draft event types.
- Consumes: existing `Enrollment`, `EmaPeriod`, `StudyEvent`, and append-only `StudyRepository`.

- [ ] **Step 1: Write the exact matrix as failing tests**

Create table-driven tests:

```dart
final expected = <int, Map<EmaPeriod, List<TaskKind>>>{
  1: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt, TaskKind.cbiS]},
  2: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.flanker, TaskKind.pvt]},
  3: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  4: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt, TaskKind.cbiS]},
  5: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.flanker, TaskKind.pvt]},
  6: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  7: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  8: {EmaPeriod.morning: <TaskKind>[], EmaPeriod.evening: [TaskKind.cbiS]},
  9: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.flanker, TaskKind.pvt]},
  10: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  11: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt, TaskKind.cbiS]},
  12: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.flanker, TaskKind.pvt]},
  13: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  14: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
  15: {EmaPeriod.morning: [TaskKind.ema, TaskKind.pvt], EmaPeriod.evening: [TaskKind.ema, TaskKind.pvt]},
};
```

Assert every generated plan exactly equals this matrix and days outside 1-15 return no tasks.

- [ ] **Step 2: Run schedule tests and verify RED**

Run: `flutter test test/study/task_schedule_test.dart`

Expected: compile failure because task schedule types do not exist.

- [ ] **Step 3: Implement pure schedule types**

Add:

```dart
enum TaskKind { ema, pvt, flanker, cbiS }

final class BatteryPlan {
  const BatteryPlan({required this.ordinalDay, required this.relativeDay, required this.period, required this.tasks});
  final int ordinalDay;
  final int relativeDay;
  final EmaPeriod period;
  final List<TaskKind> tasks;
  String get id => 'day-$ordinalDay-${period.name}';
}

int ordinalDayAt(DateTime day) => relativeDayAt(day) + protocol.baselineDays + 1;
```

Make `StudyTaskSchedule.planFor()` encode the approved sets `{2,5,9,12}` and `{1,4,8,11}` and return immutable lists.

- [ ] **Step 4: Write failing order and recovery tests**

Test `BatteryProgress.fromEvents` rejects starting PVT before EMA, identifies the next task, treats only completed events as completion, and converts an unmatched `taskStarted` event into interrupted state on engine initialization.

Run: `flutter test test/study/study_engine_test.dart`

Expected: FAIL because progress and assessment event types do not exist.

- [ ] **Step 5: Add schema-v3 events and progress derivation**

Set `StudySchema.currentVersion = 3` and add:

```dart
enum EventType {
  setupCompleted,
  emaSubmitted,
  emaMissed,
  taskStarted,
  taskAborted,
  questionnaireDraftSaved,
  pvtCompleted,
  flankerCompleted,
  cbiSSubmitted,
  // existing remaining values stay readable by name
}
```

Implement engine methods that validate the task against the current plan and prior completions before appending start/completion/abortion. Add both ordinal and relative day to new assessment payloads while retaining `StudyEvent.studyDay` as the legacy relative value.

- [ ] **Step 6: Verify Task 2**

Run:

```bash
dart format lib/study test/study
flutter test test/study/task_schedule_test.dart test/study/study_schedule_test.dart test/study/study_engine_test.dart
```

Expected: all named tests pass.

- [ ] **Step 7: Commit Task 2**

```bash
git add lib/study/task_schedule.dart lib/study/study_models.dart lib/study/study_schedule.dart lib/study/study_engine.dart lib/storage/study_repository.dart test/study/task_schedule_test.dart test/study/study_schedule_test.dart test/study/study_engine_test.dart
git commit -m "feat: add versioned assessment battery schedule"
```

---

### Task 3: Replace EMA response chips with the approved 1-7 slider and encrypted drafts

**Files:**
- Create: `lib/ui/common/discrete_response_slider.dart`
- Modify: `lib/study/ema_instrument.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/app/app_controller.dart`
- Modify: `lib/ui/participant/ema_screen.dart`
- Modify: `test/study/ema_instrument_test.dart`
- Modify: `test/study/study_engine_test.dart`
- Modify: `test/ui/ema_screen_test.dart`

**Interfaces:**
- Produces: `ResponseScale`, `ResponseOption`, `DiscreteResponseSlider`, `StudyEngine.saveQuestionnaireDraft()`, `StudyEngine.latestQuestionnaireDraft()`.
- Consumes: schema-v3 draft events and `EmaResponse`.

- [ ] **Step 1: Write failing scale and validation tests**

Assert all EMA scales contain exactly 1-7, no default exists, the sleep/capability anchors match the spec, and 0/8 are rejected:

```dart
expect(EmaInstrument.morning.questions.first.scale.values, <int>[1,2,3,4,5,6,7]);
expect(EmaInstrument.sleepScale.labelFor(4), 'Neither poorly nor well');
expect(EmaInstrument.capabilityScale.labelFor(7), 'Completely capable');
await expectLater(engine.submitEma(responseWith(score: 0)), throwsA(isA<InvalidEmaResponseException>()));
```

- [ ] **Step 2: Run EMA tests and verify RED**

Run: `flutter test test/study/ema_instrument_test.dart test/study/study_engine_test.dart`

Expected: FAIL because scale objects do not exist and current validation accepts 0-10.

- [ ] **Step 3: Implement scales and 1-7 validation**

Define immutable options and attach the correct scale to every question. Update validation to `value < 1 || value > 7`. Add `instrument_version: 'ema-v3'` and displayed anchor text to the completed payload.

- [ ] **Step 4: Write failing slider widget tests**

Test that Next is disabled before interaction, the slider snaps to seven divisions, selected number/label appear, Back preserves values, and reopening from a draft starts at the first unanswered item.

Run: `flutter test test/ui/ema_screen_test.dart`

Expected: FAIL because the screen still renders 0-10 `ChoiceChip` widgets and has no draft restoration.

- [ ] **Step 5: Implement the reusable slider and EMA drafts**

Build `DiscreteResponseSlider` using a nullable selected value and a Material `Slider` only after the participant touches or taps the scale surface. Do not initialize to the midpoint. On every answer, append a versioned encrypted draft event; derive the latest draft by battery ID and task kind. Mark prior drafts superseded logically after immutable submission.

- [ ] **Step 6: Verify Task 3**

Run:

```bash
dart format lib test
flutter test test/study/ema_instrument_test.dart test/study/study_engine_test.dart test/ui/ema_screen_test.dart
```

Expected: all named tests pass.

- [ ] **Step 7: Commit Task 3**

```bash
git add lib/ui/common/discrete_response_slider.dart lib/study/ema_instrument.dart lib/study/study_engine.dart lib/app/app_controller.dart lib/ui/participant/ema_screen.dart test/study/ema_instrument_test.dart test/study/study_engine_test.dart test/ui/ema_screen_test.dart
git commit -m "feat: add seven-point EMA slider and drafts"
```

---

### Task 4: Add CBI-S instrument, primary/exploratory scoring, and resumable UI

**Files:**
- Create: `lib/study/cbi_s_instrument.dart`
- Create: `lib/study/cbi_s_scoring.dart`
- Create: `lib/ui/participant/cbi_s_screen.dart`
- Modify: `lib/study/study_models.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/app/app_controller.dart`
- Test: `test/study/cbi_s_instrument_test.dart`
- Test: `test/study/cbi_s_scoring_test.dart`
- Test: `test/ui/cbi_s_screen_test.dart`

**Interfaces:**
- Produces: `CbiSQuestion`, `CbiSDomain`, `CbiSResponse`, `CbiSScores`, `CbiSScorer.score()`, `CbiSScreen`.
- Consumes: `DiscreteResponseSlider` and questionnaire draft events.

- [ ] **Step 1: Write failing instrument tests with all item IDs**

Assert the ordered IDs are `cbi_s_01` through `cbi_s_25`, domains are `1-6`, `7-13`, `14-19`, `20-25`, item 10 is reverse-keyed only for full scoring, and all options are Never/Rarely/Sometimes/Frequently/Always.

- [ ] **Step 2: Run instrument test and verify RED**

Run: `flutter test test/study/cbi_s_instrument_test.dart`

Expected: compile failure because the instrument does not exist.

- [ ] **Step 3: Implement the exact supplied English prompts**

Use this fixed ordered content:

```dart
const prompts = <String>[
  'How often do you feel tired?',
  'How often are you physically exhausted?',
  'How often are you emotionally exhausted?',
  'How often do you think: “I can’t take it anymore”?',
  'How often do you feel worn out?',
  'How often do you feel weak and susceptible to illness?',
  'Do you feel worn out at the end of the working day?',
  'Are you exhausted in the morning at the thought of another day at work?',
  'Do you feel that every working hour is tiring for you?',
  'Do you have enough energy for family and friends during leisure time?',
  'Is your studies emotionally exhausting?',
  'Does your studies frustrate you?',
  'Do you feel burn out because of your studies?',
  'Do you find it hard to work with colleagues?',
  'Does it drain your energy to work with colleagues?',
  'Do you find it frustrating to work with colleagues?',
  'Do you feel that you give more than you get back when you work with colleagues?',
  'Are you tired of working with colleagues?',
  'Do you sometimes wonder how long you will be able to continue working with colleagues?',
  'Do you find it hard to work with teachers?',
  'Does it drain your energy to work with teachers?',
  'Do you find it frustrating to work with teachers?',
  'Do you feel that you give more than you get back when you work with teachers?',
  'Are you tired of working with teachers?',
  'Do you sometimes wonder how long you will be able to continue working with teachers?',
];
```

Preserve this wording as instrument version `cbi-s-supplied-en-25-v1`; do not silently grammar-edit responses after data collection begins.

- [ ] **Step 4: Write failing scoring tests**

Test mapping `1,2,3,4,5` to `0,25,50,75,100`, reverse mapping for item 10 in the full score, exclusion of 10/22 from the primary score, exact subscale membership, rejection of incomplete/out-of-range responses, and arithmetic means without imputation.

```dart
expect(CbiSScorer.mappedValue(item: 1, response: 5), 100);
expect(CbiSScorer.mappedValue(item: 10, response: 5, reverse: true), 0);
expect(CbiSScorer.primaryItemNumbers, isNot(containsAll(<int>[10, 22])));
```

- [ ] **Step 5: Run scoring tests and verify RED**

Run: `flutter test test/study/cbi_s_scoring_test.dart`

Expected: compile failure because scorer types do not exist.

- [ ] **Step 6: Implement scorer and immutable submission**

Return named primary subscales, primary refined total, exploratory subscales, and exploratory full total together with `instrumentVersion` and `scoringVersion = 'cbi-s-scoring-v1'`. `StudyEngine.submitCbiS()` requires ordinal day in `{1,4,8,11}`, evening period, all 25 answers, correct order, and no previous completion.

- [ ] **Step 7: Write failing CBI-S UI tests**

Test no default, section heading changes, progress from 1/25 through 25/25, draft persistence, first-unanswered restoration, review, and immutable completion.

Run: `flutter test test/ui/cbi_s_screen_test.dart`

Expected: compile failure because `CbiSScreen` does not exist.

- [ ] **Step 8: Implement CBI-S screen**

Reuse `DiscreteResponseSlider`; save a draft after every answer through `AppController`; show the scores only in researcher export, not to participants.

- [ ] **Step 9: Verify Task 4**

Run:

```bash
dart format lib test
flutter test test/study/cbi_s_instrument_test.dart test/study/cbi_s_scoring_test.dart test/ui/cbi_s_screen_test.dart
```

Expected: all named tests pass.

- [ ] **Step 10: Commit Task 4**

```bash
git add lib/study/cbi_s_instrument.dart lib/study/cbi_s_scoring.dart lib/ui/participant/cbi_s_screen.dart lib/study/study_models.dart lib/study/study_engine.dart lib/app/app_controller.dart test/study/cbi_s_instrument_test.dart test/study/cbi_s_scoring_test.dart test/ui/cbi_s_screen_test.dart
git commit -m "feat: add scheduled CBI-S assessment"
```

---

### Task 5: Implement the PVT-B domain engine and full-screen timed task

**Files:**
- Create: `lib/study/reaction_time.dart`
- Create: `lib/study/pvt.dart`
- Create: `lib/ui/participant/pvt_screen.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/app/app_controller.dart`
- Test: `test/study/pvt_test.dart`
- Test: `test/ui/pvt_screen_test.dart`

**Interfaces:**
- Produces: `MonotonicClock`, `SystemMonotonicClock`, `PvtProtocol.standard`, `PvtTrial`, `PvtClassification`, `PvtClassifier`, `PvtSessionResult`, `PvtSummary`, `PvtScreen`.
- Consumes: task-attempt start/abort/completion engine methods and an injected `MonotonicClock`/delay source.

- [ ] **Step 1: Write failing pure PVT tests**

Cover thresholds and summaries:

```dart
expect(PvtClassifier.classify(responseMs: 100), PvtClassification.valid);
expect(PvtClassifier.classify(responseMs: 355), PvtClassification.valid);
expect(PvtClassifier.classify(responseMs: 356), PvtClassification.lapse);
expect(PvtClassifier.classify(premature: true), PvtClassification.falseStart);
expect(PvtClassifier.classify(omitted: true), PvtClassification.omission);
expect(PvtProtocol.standard.scoredDuration, const Duration(minutes: 3));
expect(PvtProtocol.standard.practiceDuration, const Duration(seconds: 10));
```

Use a known trial fixture to assert median, mean, reciprocal speed, standard deviation, fastest/slowest deciles, counts, and rates.

- [ ] **Step 2: Run PVT domain test and verify RED**

Run: `flutter test test/study/pvt_test.dart`

Expected: compile failure because PVT types do not exist.

- [ ] **Step 3: Implement immutable PVT domain types**

Implement standard constants: inclusive 0-4000 ms delay, 30-second response timeout, 355 ms lapse threshold, 500 ms false-start feedback, 1-second valid-response feedback, 10-second practice, and 180-second scored block. Exclude an unfinished boundary trial from summaries.

- [ ] **Step 4: Write failing timed-screen tests with a fake clock**

Inject a fake monotonic clock and deterministic delays. Test practice results are absent from scored results, a premature tap becomes a false start, a target tap records exact elapsed milliseconds, the scored block ends at 180 seconds, lifecycle pause invokes abort, and restart returns to practice.

Run: `flutter test test/ui/pvt_screen_test.dart`

Expected: compile failure because the screen/controller do not exist.

- [ ] **Step 5: Implement PVT task controller and screen**

Use `Stopwatch` in production and a fake clock in tests. Keep all trial data in memory until completion/abort to prevent database I/O affecting timing. Use a large central tap surface, practice label, elapsed progress, and neutral RT feedback. Lock portrait orientation during the task and restore system orientation on every exit path.

- [ ] **Step 6: Add engine completion tests**

Test PVT can complete only after EMA in the same non-lab battery, cannot complete twice, and stores raw trials plus derived summary with `pvt-b-v1`, `pvt-summary-v1`, and threshold values.

- [ ] **Step 7: Verify Task 5**

Run:

```bash
dart format lib test
flutter test test/study/pvt_test.dart test/ui/pvt_screen_test.dart test/study/study_engine_test.dart
```

Expected: all named tests pass.

- [ ] **Step 8: Commit Task 5**

```bash
git add lib/study/reaction_time.dart lib/study/pvt.dart lib/ui/participant/pvt_screen.dart lib/study/study_engine.dart lib/app/app_controller.dart test/study/pvt_test.dart test/ui/pvt_screen_test.dart test/study/study_engine_test.dart
git commit -m "feat: add twice-daily three-minute PVT"
```

---

### Task 6: Implement the balanced Flanker engine and full-screen timed task

**Files:**
- Create: `lib/study/flanker.dart`
- Create: `lib/ui/participant/flanker_screen.dart`
- Modify: `lib/study/study_engine.dart`
- Modify: `lib/app/app_controller.dart`
- Test: `test/study/flanker_test.dart`
- Test: `test/ui/flanker_screen_test.dart`

**Interfaces:**
- Produces: `FlankerProtocol.standard`, `FlankerCondition`, `ArrowDirection`, `FlankerTrialSpec`, `FlankerTrial`, `FlankerSequenceGenerator`, `FlankerSummary`, `FlankerScreen`.
- Consumes: task attempt events, `MonotonicClock` from `reaction_time.dart`, and an injected seed.

- [ ] **Step 1: Write failing generator and scoring tests**

For several fixed seeds, assert every complete eight-trial block has two trials per direction/congruency combination and never exceeds three consecutive equal directions or conditions. Assert the generated sequence is identical for the same seed.

Use a fixed result fixture to assert overall and condition accuracy, correct-only median RTs, `incongruentMedian - congruentMedian` interference, accuracy interference, omissions, and excluded boundary trials.

- [ ] **Step 2: Run Flanker domain tests and verify RED**

Run: `flutter test test/study/flanker_test.dart`

Expected: compile failure because Flanker types do not exist.

- [ ] **Step 3: Implement generator, protocol, and summary**

Encode 500 ms fixation, 1500 ms response deadline, 300 ms inter-trial interval, 500 ms practice feedback, 10 practice trials, and a 180-second scored block. Store the non-identifying seed and generator version `flanker-sequence-v1`.

- [ ] **Step 4: Write failing Flanker screen tests**

With fake time and a fixed seed, test the central arrow determines correctness, response time starts at stimulus onset, omission occurs at 1500 ms, practice feedback appears, scored feedback is absent, lifecycle pause aborts, and the hard 180-second boundary excludes the unfinished trial.

Run: `flutter test test/ui/flanker_screen_test.dart`

Expected: compile failure because `FlankerScreen` does not exist.

- [ ] **Step 5: Implement full-screen Flanker UI**

Render five original code-native arrow glyphs, clear left/right touch buttons, instructions emphasizing the centre arrow, practice/scored phases, and time remaining without performance judgement. Buffer trials and restore orientation on all exit paths.

- [ ] **Step 6: Add scheduled-completion engine tests**

Assert Flanker is available only in evening plans on days 2/5/9/12, precedes PVT, rejects duplicate completion, and stores raw/summary versions.

- [ ] **Step 7: Verify Task 6**

Run:

```bash
dart format lib test
flutter test test/study/flanker_test.dart test/ui/flanker_screen_test.dart test/study/study_engine_test.dart
```

Expected: all named tests pass.

- [ ] **Step 8: Commit Task 6**

```bash
git add lib/study/flanker.dart lib/ui/participant/flanker_screen.dart lib/study/study_engine.dart lib/app/app_controller.dart test/study/flanker_test.dart test/ui/flanker_screen_test.dart test/study/study_engine_test.dart
git commit -m "feat: add scheduled three-minute Flanker task"
```

---

### Task 7: Build the fixed guided battery UI and lifecycle recovery

**Files:**
- Create: `lib/ui/participant/battery_screen.dart`
- Modify: `lib/ui/participant/today_screen.dart`
- Modify: `lib/ui/participant/participant_home_screen.dart`
- Modify: `lib/app/app_controller.dart`
- Test: `test/ui/battery_screen_test.dart`
- Modify: `test/ui/today_screen_test.dart`
- Modify: `test/integration/app_recovery_host_test.dart`

**Interfaces:**
- Produces: `BatteryScreen`, `AppController.currentBatteryPlan`, `AppController.currentBatteryProgress`, and task-route dispatch.
- Consumes: EMA, PVT, Flanker, CBI-S screens and battery progress.

- [ ] **Step 1: Write failing Today/Battery UI tests**

Test day 2 evening renders one battery card with `EMA`, `Flanker`, `PVT`, estimated duration, and one Start/Continue action; it must not expose separate start buttons or allow PVT navigation before EMA/Flanker. Test day 8 morning renders no remote battery and day 8 evening renders CBI-S only.

- [ ] **Step 2: Run UI tests and verify RED**

Run: `flutter test test/ui/today_screen_test.dart test/ui/battery_screen_test.dart`

Expected: FAIL because Today still renders independent EMA cards and BatteryScreen does not exist.

- [ ] **Step 3: Implement battery overview and navigation**

Replace independent task cards with an ordered progress card and BatteryScreen. Dispatch only `progress.nextTask`:

```dart
switch (progress.nextTask) {
  case TaskKind.ema:
    return EmaScreen(controller: controller, period: plan.period);
  case TaskKind.pvt:
    return PvtScreen(
      controller: controller,
      plan: plan,
      clock: const SystemMonotonicClock(),
      protocol: PvtProtocol.standard,
    );
  case TaskKind.flanker:
    return FlankerScreen(
      controller: controller,
      plan: plan,
      clock: const SystemMonotonicClock(),
      protocol: FlankerProtocol.standard,
    );
  case TaskKind.cbiS:
    return CbiSScreen(controller: controller, plan: plan);
  case null: return const BatteryCompleteView();
}
```

Display completed/current/upcoming states and the window closing time. Keep lab controls independently available on day 8.

- [ ] **Step 4: Write failing lifecycle-recovery tests**

Simulate pause/resume during timed tasks and a cold restoration with unmatched start. Assert the attempt becomes aborted, the next action restarts the same task from practice, and participant navigation remains usable if collection health is `attentionNeeded`.

- [ ] **Step 5: Implement lifecycle forwarding and recovery**

Have the active timed-task controller own its pause observer. On app-level resume, refresh study state and collection asynchronously without blocking the UI. Derive unmatched start events as interrupted once, guarded by a deterministic recovery event ID.

- [ ] **Step 6: Verify Task 7**

Run:

```bash
dart format lib test
flutter test test/ui/battery_screen_test.dart test/ui/today_screen_test.dart test/integration/app_recovery_host_test.dart
```

Expected: all named tests pass.

- [ ] **Step 7: Commit Task 7**

```bash
git add lib/ui/participant/battery_screen.dart lib/ui/participant/today_screen.dart lib/ui/participant/participant_home_screen.dart lib/app/app_controller.dart test/ui/battery_screen_test.dart test/ui/today_screen_test.dart test/integration/app_recovery_host_test.dart
git commit -m "feat: guide participants through fixed task batteries"
```

---

### Task 8: Update notifications for morning/evening batteries

**Files:**
- Modify: `lib/notifications/ema_notification_service.dart`
- Modify: `lib/app/app_controller.dart`
- Modify: `test/notifications/ema_notification_service_test.dart`

**Interfaces:**
- Produces: battery-aware notification title/body/payload generation.
- Consumes: `StudyTaskSchedule` and `BatteryProgress`.

- [ ] **Step 1: Write failing notification matrix tests**

Assert ordinary notifications say `Morning tasks`/`Evening tasks`, Flanker and CBI-S due-day bodies list the extra assessment, completed batteries are cancelled, day 8 morning has no notification, and day 8 evening announces CBI-S only.

- [ ] **Step 2: Run notification tests and verify RED**

Run: `flutter test test/notifications/ema_notification_service_test.dart`

Expected: FAIL because notification synchronization only understands EMA completion.

- [ ] **Step 3: Implement battery-aware scheduling**

Use stable IDs per ordinal day and period. Include payload `battery:day-N-period` for navigation. Preserve Android 13 notification permission behavior and avoid rescheduling completed batteries.

- [ ] **Step 4: Verify Task 8**

Run:

```bash
dart format lib/notifications lib/app test/notifications
flutter test test/notifications/ema_notification_service_test.dart
```

Expected: notification tests pass.

- [ ] **Step 5: Commit Task 8**

```bash
git add lib/notifications/ema_notification_service.dart lib/app/app_controller.dart test/notifications/ema_notification_service_test.dart
git commit -m "feat: schedule assessment battery reminders"
```

---

### Task 9: Extend verified export with assessment trials, scores, attempts, and schema dictionary

**Files:**
- Modify: `lib/export/study_export_service.dart`
- Modify: `test/export/study_export_service_test.dart`
- Modify: `test/export/dwie_export_reader_test.dart`

**Interfaces:**
- Produces: assessment CSV/NDJSON files named in the spec and schema-v3 dictionary entries.
- Consumes: versioned assessment completion, draft, start, and abort events.

- [ ] **Step 1: Write failing complete-export test**

Build a snapshot containing one completed and one aborted PVT, one Flanker, one CBI-S, a version-3 EMA, and legacy version-1/2 EMA. Assert exact files:

```dart
expect(verified.files.keys, containsAll(<String>[
  'tables/ema.csv',
  'tables/pvt_sessions.csv',
  'tables/pvt_trials.csv',
  'tables/flanker_sessions.csv',
  'tables/flanker_trials.csv',
  'tables/cbi_s_responses.csv',
  'tables/cbi_s_scores.csv',
  'tables/task_attempts.csv',
]));
```

Assert every assessment table contains ordinal/relative day, deployment, attempt, source/UTC/offset, schema, instrument, and scoring versions. Assert aborted attempts do not appear as completed session outcomes.

- [ ] **Step 2: Run export tests and verify RED**

Run: `flutter test test/export/study_export_service_test.dart test/export/dwie_export_reader_test.dart`

Expected: FAIL because assessment files and dictionary rows do not exist.

- [ ] **Step 3: Implement assessment domains and CSV builders**

Add raw NDJSON domain groups for tasks and dedicated CSV builders. Use canonical JSON for embedded arrays, stable column ordering, RFC-4180 escaping through the existing `_csv`, explicit units (`milliseconds`, `percent`, `count`, `0-100`), and scoring/threshold descriptions in `data_dictionary.csv`.

- [ ] **Step 4: Add backward-compatibility assertions**

Assert the version-1 and version-2 EMA fixture rows remain present with their historical question text/range, while version-3 rows state range `1-7`. Verify export creation and extraction do not mutate the repository.

- [ ] **Step 5: Verify Task 9**

Run:

```bash
dart format lib/export test/export
flutter test test/export/study_export_service_test.dart test/export/dwie_export_reader_test.dart
```

Expected: all export tests pass.

- [ ] **Step 6: Commit Task 9**

```bash
git add lib/export/study_export_service.dart test/export/study_export_service_test.dart test/export/dwie_export_reader_test.dart
git commit -m "feat: export readable cognitive and CBI-S data"
```

---

### Task 10: Participant-facing collection recovery and setup guidance

**Files:**
- Modify: `lib/ui/participant/study_status_screen.dart`
- Modify: `lib/ui/setup/permission_setup_screen.dart`
- Modify: `lib/ui/participant/today_screen.dart`
- Modify: `test/ui/permission_setup_screen_test.dart`
- Create: `test/ui/study_status_screen_test.dart`

**Interfaces:**
- Produces: Review setup and Retry collection actions with stable participant messages.
- Consumes: `CollectionHealth.code`, permission states, and controller retry/setup methods.

- [ ] **Step 1: Write failing recovery UI tests**

Assert `battery_optimization_required` explains the exact Settings action, `activity_permission_required` links to permission setup, a generic foreground-service failure offers Retry collection, raw stack text is absent, and assessments remain enabled.

- [ ] **Step 2: Run recovery UI tests and verify RED**

Run: `flutter test test/ui/study_status_screen_test.dart test/ui/permission_setup_screen_test.dart`

Expected: FAIL because structured codes/actions are not rendered.

- [ ] **Step 3: Implement code-to-guidance mapping**

Create a private exhaustive switch from stable code to title/body/action. Keep collection status visually separate from battery completion. Retry calls the single-flight controller method; setup actions use existing Android bridges.

- [ ] **Step 4: Verify Task 10**

Run:

```bash
dart format lib/ui test/ui
flutter test test/ui/study_status_screen_test.dart test/ui/permission_setup_screen_test.dart test/ui/today_screen_test.dart
```

Expected: all named tests pass.

- [ ] **Step 5: Commit Task 10**

```bash
git add lib/ui/participant/study_status_screen.dart lib/ui/setup/permission_setup_screen.dart lib/ui/participant/today_screen.dart test/ui/permission_setup_screen_test.dart test/ui/study_status_screen_test.dart
git commit -m "feat: add participant collection recovery guidance"
```

---

### Task 11: Full verification, versioned signed APK, documentation, and GitHub push

**Files:**
- Modify: `pubspec.yaml`
- Modify: `README.md`
- Modify: `docs/device-validation.md`
- Modify: `docs/firebase-app-distribution.md`
- Modify: release artifact under `/Users/manuchaudhary/Desktop/DWIE/releases/`

**Interfaces:**
- Produces: version `1.2.0+3`, verified signed APK, updated installation/test instructions, pushed main branch.
- Consumes: all prior tasks.

- [ ] **Step 1: Run formatting, analysis, and the entire test suite**

Run:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

Expected: exit 0 for every command with no omitted failing tests.

- [ ] **Step 2: Run targeted Android release guards**

Run:

```bash
flutter test test/tooling/release_scripts_test.dart
flutter test test/integration/app_recovery_host_test.dart
```

Expected: exit 0.

- [ ] **Step 3: Bump the app version**

Change `pubspec.yaml` to:

```yaml
version: 1.2.0+3
```

Update the existing `const appVersion` in `lib/main.dart` to `1.2.0` and extend the release-script test to assert it matches `versionName` in `pubspec.yaml`.

- [ ] **Step 4: Update researcher and participant documentation**

Document the complete schedule, expected battery durations, CBI-S primary/exploratory scoring, startup recovery, required Android setup, interruption rules, export files, Firebase upgrade path, and real-device acceptance checklist.

- [ ] **Step 5: Build the signed release APK**

Run:

```bash
flutter clean
flutter pub get
flutter build apk --release
```

Expected: `build/app/outputs/flutter-apk/app-release.apk` exists and Gradle reports success.

- [ ] **Step 6: Verify package, version, and signature**

Use the Android SDK build-tools `apkanalyzer`/`aapt` and `apksigner` resolved from the configured SDK. Verify:

```text
package = org.dwie.research.dwie_cams_app
versionName = 1.2.0
versionCode = 3
signature verification = true
signer certificate matches the previous participant APK
```

- [ ] **Step 7: Install as an upgrade and execute the device matrix**

On a connected participant Android device, install with upgrade preservation and verify:

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Perform cold icon launch, force-stop/relaunch, sensing prerequisites missing, battery optimized, questionnaires with sensing unavailable, both timed-task interruptions, app background/screen-off collection, CBI draft recovery, and readable export extraction. Record device model, Android version, result, time, and failure code in `docs/device-validation.md` without participant data.

- [ ] **Step 8: Copy the verified release artifact**

Copy without overwriting prior releases:

```text
/Users/manuchaudhary/Desktop/DWIE/releases/DWIE-Study-1.2.0-build-3.apk
```

Compute and document SHA-256.

- [ ] **Step 9: Commit release changes**

```bash
git add pubspec.yaml README.md docs/device-validation.md docs/firebase-app-distribution.md
git commit -m "release: prepare DWIE Study 1.2.0"
```

- [ ] **Step 10: Push only after final verification**

Run:

```bash
git status --short
git log --oneline --decorate -12
git push origin main
```

Expected: task-owned files are clean, pre-existing unrelated changes remain untouched, and GitHub `main` contains the verified commits.
