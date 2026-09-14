# DWIE Phase 1 Questionnaire Export and Distribution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the updated Android Phase 1 participant app with period-specific five-item EMAs, schema-compatible readable exports, simpler researcher authorization, responsive startup, permanent signing, Firebase distribution tooling, a verified release APK, and a professor-ready Word guide.

**Architecture:** Stable question definitions and a current event-schema constant keep collection independent from display order and preserve version-1 records. The existing authenticated `.dwie` container remains the secure transfer format, while a Dart reader verifies it before extracting standard CSV and NDJSON files. Startup becomes an injected asynchronous bootstrap, and release/distribution configuration stays separate from secrets.

**Tech Stack:** Flutter 3.47, Dart 3.13, Kotlin/Android, CAMS, encrypted SQLite, `flutter_secure_storage`, AES-256-GCM, PBKDF2-HMAC-SHA256, Firebase App Distribution CLI, python-docx document generation and LibreOffice render QA.

**Spec:** `docs/superpowers/specs/2026-09-14-phase1-questionnaire-export-distribution-design.md`

## Global Constraints

- Android application ID remains exactly `org.dwie.research.dwie_cams_app`.
- Application version becomes exactly `1.1.0+2`.
- Current event schema is version 2; stored version-1 events remain readable and are never rewritten.
- Morning window remains 07:00-11:00 and evening window remains 18:00-22:00.
- All new EMA responses are required integers from 0 through 10.
- The researcher PIN remains six digits with lockout after five failures for five minutes.
- The researcher PIN must never be used as the export-encryption key.
- The study-wide export passphrase must contain at least 12 characters and remain outside Git.
- `.dwie` files remain AES-256-GCM authenticated encrypted containers with checksum verification.
- No plaintext participant export may be written until authentication and all checksums pass.
- Participant-facing collection remains offline-first and does not add a research server.
- Existing unrelated `.metadata`, `analysis_options.yaml`, macOS, web, DevTools, and generated widget-test changes must not be modified or removed.

## File responsibility map

- `lib/study/ema_instrument.dart`: immutable question identifiers, prompt text, endpoint labels, and period-specific instruments.
- `lib/study/study_models.dart`: schema constants and map-based EMA response representation.
- `lib/study/study_engine.dart`: EMA validation and append-only schema-version-2 submission.
- `lib/ui/participant/ema_screen.dart`: five-step dynamic questionnaire and review UI.
- `lib/export/study_export_service.dart`: authenticated package creation, backward-compatible verification, normalized CSV tables, and data dictionary.
- `tool/dwie_export_reader.dart`: safe researcher extraction command.
- `lib/storage/export_passphrase_store.dart`: study-wide passphrase persistence abstraction and secure-storage implementation.
- `lib/ui/researcher/researcher_screen.dart`: one-time passphrase setup, one-tap export, and passphrase replacement.
- `lib/app/app_runtime.dart`: fully initialized runtime dependency bundle.
- `lib/app/app_bootstrap.dart`: immediate loading, asynchronous initialization, retry, and success routing.
- `lib/main.dart`: minimal runtime construction and immediate `runApp` call.
- `android/app/build.gradle.kts`: release-key loading and release signing.
- `scripts/build_android_release.sh`: deterministic signed APK build and preflight checks.
- `scripts/distribute_firebase.sh`: authenticated Firebase App Distribution command wrapper.
- `docs/firebase-app-distribution.md`: account setup, tester workflow, migration, and release procedure.
- `README.md`: concise operator entry points.
- `/Users/manuchaudhary/Desktop/DWIE/DWIE_CAMS_Phase1_Participant_Application_Guide.docx`: editable professor-facing report.

---

### Task 1: Versioned EMA instrument and model

**Files:**
- Create: `lib/study/ema_instrument.dart`
- Modify: `lib/study/study_models.dart`
- Modify: `lib/study/study_engine.dart`
- Test: `test/study/study_engine_test.dart`
- Test: `test/study/ema_instrument_test.dart`
- Modify: `pubspec.yaml`

**Interfaces:**
- Produces: `EmaQuestion`, `EmaInstrument.forPeriod(EmaPeriod)`, `StudySchema.currentVersion`, and `EmaResponse(period:, scores:)`.
- `EmaResponse.scores` is an immutable `Map<String, int>` keyed by question identifier.
- Later tasks consume the instrument for UI and export labels.

- [ ] **Step 1: Write failing instrument-definition tests**

```dart
test('morning instrument exposes the approved ordered questions', () {
  final questions = EmaInstrument.forPeriod(EmaPeriod.morning).questions;
  expect(questions.map((q) => q.id), <String>[
    'mental_fatigue_now',
    'stress_now',
    'emotional_drain_now',
    'sleep_quality_last_night',
    'capability_for_demands_today',
  ]);
  expect(questions[3].lowLabel, 'Very poorly');
  expect(questions[3].highLabel, 'Very well');
});

test('evening instrument exposes the approved ordered questions', () {
  final questions = EmaInstrument.forPeriod(EmaPeriod.evening).questions;
  expect(questions.map((q) => q.id), <String>[
    'mental_demand_day',
    'stress_day',
    'mental_fatigue_now',
    'emotional_drain_after_activities',
    'detachment_from_work_study',
  ]);
});
```

- [ ] **Step 2: Run the new test and confirm it fails because the instrument does not exist**

Run: `flutter test test/study/ema_instrument_test.dart`

Expected: FAIL with unresolved `EmaInstrument` and `EmaQuestion` references.

- [ ] **Step 3: Implement immutable question definitions**

```dart
final class EmaQuestion {
  const EmaQuestion({
    required this.id,
    required this.prompt,
    required this.lowLabel,
    required this.highLabel,
  });

  final String id;
  final String prompt;
  final String lowLabel;
  final String highLabel;
}

final class EmaInstrument {
  const EmaInstrument._(this.questions);
  final List<EmaQuestion> questions;

  static EmaInstrument forPeriod(EmaPeriod period) => switch (period) {
    EmaPeriod.morning => const EmaInstrument._(morningQuestions),
    EmaPeriod.evening => const EmaInstrument._(eveningQuestions),
  };
}
```

Populate `morningQuestions` and `eveningQuestions` with the exact approved wording and endpoint labels from the specification.

- [ ] **Step 4: Replace positional EMA fields with schema-aware scores and write engine tests**

```dart
abstract final class StudySchema {
  static const currentVersion = 2;
}

final class EmaResponse {
  EmaResponse({required this.period, required Map<String, int> scores})
    : scores = Map<String, int>.unmodifiable(scores);

  final EmaPeriod period;
  final Map<String, int> scores;

  Map<String, Object?> toJson() => <String, Object?>{
    'period': period.name,
    'responses': scores,
  };
}
```

Add a test that rejects a missing key, an unexpected key, and scores `-1` and `11`; add a passing test with exactly the five identifiers for the selected period. Assert that the stored event has `schemaVersion == 2` and its response map round-trips.

- [ ] **Step 5: Implement engine validation against the selected instrument**

```dart
final expected = EmaInstrument.forPeriod(response.period)
    .questions
    .map((question) => question.id)
    .toSet();
if (response.scores.keys.toSet().difference(expected).isNotEmpty ||
    expected.difference(response.scores.keys.toSet()).isNotEmpty ||
    response.scores.values.any((score) => score < 0 || score > 10)) {
  throw const InvalidEmaResponseException();
}
```

Make `StudyEvent.create` default to `StudySchema.currentVersion`, while preserving the version parsed from existing JSON. Make `StudyProtocolConfig.phase1()` use schema version 2 for new deployments.

- [ ] **Step 6: Update fixtures and run study tests**

Run: `flutter test test/study/ema_instrument_test.dart test/study/study_engine_test.dart test/study/study_schedule_test.dart`

Expected: PASS.

- [ ] **Step 7: Update the application version and commit**

Change `pubspec.yaml` to `version: 1.1.0+2`.

```bash
git add pubspec.yaml lib/study/ema_instrument.dart lib/study/study_models.dart lib/study/study_engine.dart test/study/ema_instrument_test.dart test/study/study_engine_test.dart test/study/study_schedule_test.dart
git commit -m "feat: add versioned five-item EMA instruments"
```

### Task 2: Five-step EMA participant interface

**Files:**
- Modify: `lib/ui/participant/ema_screen.dart`
- Test: `test/ui/ema_screen_test.dart`
- Test: `test/ui/today_screen_test.dart`
- Test: `test/visual/participant_visual_test.dart`
- Modify: `test/visual/goldens/participant_today_360x640.png` only if intentional rendering changes affect it.

**Interfaces:**
- Consumes: `EmaInstrument.forPeriod` and `EmaResponse(period:, scores:)` from Task 1.
- Produces: period-specific five-question collection with endpoint labels and review.

- [ ] **Step 1: Write failing widget tests for exact morning and evening copy**

```dart
expect(find.text('Question 1 of 5'), findsOneWidget);
expect(find.text('How mentally fatigued do you feel right now?'), findsOneWidget);
expect(find.text('0  Not at all'), findsOneWidget);
expect(find.text('10  Extremely'), findsOneWidget);
```

Add a second pump for evening and assert its first prompt is `How mentally demanding was your day today?`. Complete all five items, verify the review uses the approved labels, submit, and assert the controller receives the five keyed scores.

- [ ] **Step 2: Run the widget test and confirm the old four-question UI fails**

Run: `flutter test test/ui/ema_screen_test.dart`

Expected: FAIL because the UI reports four questions and uses the old prompts.

- [ ] **Step 3: Drive the UI from the immutable instrument**

Replace `_answers` with `Map<String, int>` and obtain the current question from:

```dart
final instrument = EmaInstrument.forPeriod(widget.period);
final question = instrument.questions[_step];
```

Render `question.prompt`, `question.lowLabel`, and `question.highLabel`; remove the old evening sleep not-applicable branch. Construct `EmaResponse(period: widget.period, scores: _answers)` at submission.

- [ ] **Step 4: Run UI and visual tests**

Run: `flutter test test/ui/ema_screen_test.dart test/ui/today_screen_test.dart test/visual/participant_visual_test.dart`

Expected: PASS. Update a golden only after visually inspecting and confirming the change is intentional.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/participant/ema_screen.dart test/ui/ema_screen_test.dart test/ui/today_screen_test.dart test/visual
git commit -m "feat: update morning and evening EMA flows"
```

### Task 3: Readable schema-compatible export and reader

**Files:**
- Modify: `lib/export/study_export_service.dart`
- Create: `tool/dwie_export_reader.dart`
- Test: `test/export/study_export_service_test.dart`
- Create: `test/export/dwie_export_reader_test.dart`

**Interfaces:**
- Produces: `VerifiedStudyExport`, normalized `tables/ema.csv`, `tables/sensing.csv`, `data_dictionary.csv`, and `extractVerifiedExport(inputPath:, outputDirectory:, password:)`.
- The command consumes the public verification/extraction interface and writes no files on verification failure.

- [ ] **Step 1: Write failing export-shape and compatibility tests**

Create one schema-version-1 EMA event and one schema-version-2 event. After verification, assert the EMA CSV header is:

```text
event_id,study_day,period,schema_version,question_id,question_text,score,source_timestamp
```

Assert one row is emitted per answer, legacy fields retain their legacy identifiers, the version-2 question text matches the instrument, `tables/sensing.csv` exists, `data_dictionary.csv` exists, and the filename starts with `DWIE_P001_` rather than `DWIE_DWIE-P001_`.

- [ ] **Step 2: Run the export test and confirm missing files and old filename fail**

Run: `flutter test test/export/study_export_service_test.dart`

Expected: FAIL on the new CSV/header/file assertions.

- [ ] **Step 3: Implement normalized export tables**

Generate long-form EMA rows using schema-specific mappings. Use `EmaInstrument` for version-2 text and a fixed legacy map for version 1. Add sensing rows with this header:

```text
event_id,study_day,event_type,source_timestamp,metric,value,unit
```

Flatten each minimized sensing payload into one or more metric rows without reintroducing package names. Add a data dictionary with:

```text
file,column,description,allowed_values_or_unit
```

Add `schema_versions` to the manifest as the sorted distinct event versions and retain `schema_version` as the current version for existing consumers.

- [ ] **Step 4: Add atomic verified extraction tests**

Test correct password, wrong password, modified ciphertext, checksum mismatch, pre-existing non-empty destination, and successful extraction. For every failure, assert that no destination files were created.

- [ ] **Step 5: Implement extraction using a temporary sibling directory**

```dart
Future<Directory> extractVerifiedExport({
  required String inputPath,
  required Directory outputDirectory,
  required String password,
}) async {
  final verified = await verifyExport(inputPath, password: password);
  final temporary = Directory('${outputDirectory.path}.partial');
  // Validate destination, write verified files to temporary, then rename atomically.
  return temporary.rename(outputDirectory.path);
}
```

Reject absolute archive paths and `..` components before writing entries.

- [ ] **Step 6: Write the failing CLI test and implement the reader**

Exercise `runReader(List<String> args, {required PasswordReader readPassword, required IOSink out, required IOSink err})` without spawning a process. Assert `--input`, `--output`, `--help`, exit codes, and errors. In `main`, disable terminal echo while reading the passphrase and restore it in `finally`.

- [ ] **Step 7: Run export and reader tests**

Run: `flutter test test/export/study_export_service_test.dart test/export/dwie_export_reader_test.dart`

Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add lib/export/study_export_service.dart tool/dwie_export_reader.dart test/export
git commit -m "feat: add readable verified DWIE export workflow"
```

### Task 4: Study-wide passphrase and simplified researcher export

**Files:**
- Create: `lib/storage/export_passphrase_store.dart`
- Modify: `lib/main.dart`
- Modify: `lib/ui/researcher/researcher_gate_screen.dart`
- Modify: `lib/ui/researcher/researcher_screen.dart`
- Test: `test/storage/export_passphrase_store_test.dart`
- Modify: `test/ui/researcher_flow_test.dart`

**Interfaces:**
- Produces: `ExportPassphraseStore.load()`, `save(String)`, and `clear()`.
- `ResearcherScreen` consumes the store and never receives or displays the stored passphrase outside setup/change dialogs.

- [ ] **Step 1: Write failing secure-store tests**

```dart
test('memory store saves and replaces the study passphrase', () async {
  final store = MemoryExportPassphraseStore();
  expect(await store.load(), isNull);
  await store.save('correct horse battery staple');
  expect(await store.load(), 'correct horse battery staple');
  await store.save('updated study passphrase');
  expect(await store.load(), 'updated study passphrase');
});
```

Also assert values shorter than 12 characters are rejected by the shared validator.

- [ ] **Step 2: Implement the secure-storage abstraction**

Use the key `dwie_export_passphrase_v1` with `FlutterSecureStorage`. Keep a memory implementation for tests. Do not log or expose the loaded value through `toString`.

- [ ] **Step 3: Write failing researcher-flow tests**

Cover first entry with no stored passphrase, confirmation mismatch, minimum length, successful save, export using the stored value without another password dialog, cancelled export, and PIN-protected passphrase replacement.

- [ ] **Step 4: Implement researcher setup and one-tap export**

When no passphrase exists, show a required setup dialog after PIN authentication. Ask for passphrase and confirmation only once. On later exports, load it from secure storage and call:

```dart
final exportPath = await exportService.createExport(
  await controller.repositorySnapshot(),
  password: storedPassphrase,
);
await shareExport(exportPath);
```

Provide `Change study export passphrase` with explicit text that old files keep their original passphrase.

- [ ] **Step 5: Run storage and researcher tests**

Run: `flutter test test/storage/export_passphrase_store_test.dart test/storage/researcher_authenticator_test.dart test/ui/researcher_flow_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/storage/export_passphrase_store.dart lib/main.dart lib/ui/researcher test/storage/export_passphrase_store_test.dart test/ui/researcher_flow_test.dart
git commit -m "feat: simplify researcher export authorization"
```

### Task 5: Immediate asynchronous application bootstrap

**Files:**
- Create: `lib/app/app_runtime.dart`
- Create: `lib/app/app_bootstrap.dart`
- Modify: `lib/main.dart`
- Create: `test/app/app_bootstrap_test.dart`
- Modify: `integration_test/app_recovery_test.dart`
- Modify: `test/integration/app_recovery_host_test.dart`

**Interfaces:**
- Produces: `AppRuntime`, `AppRuntimeLoader`, and `AppBootstrap(loader:)`.
- `main()` calls `runApp` before awaiting runtime initialization.

- [ ] **Step 1: Write failing loading, success, failure, and retry widget tests**

Use a `Completer<AppRuntime>` loader. Assert the loading screen appears before completion, the application appears after success, an error screen appears after failure, and tapping `Retry` invokes a fresh loader attempt exactly once.

- [ ] **Step 2: Run the bootstrap test and confirm the classes are absent**

Run: `flutter test test/app/app_bootstrap_test.dart`

Expected: FAIL with unresolved bootstrap/runtime references.

- [ ] **Step 3: Implement the runtime bundle and state machine**

```dart
typedef AppRuntimeLoader = Future<AppRuntime> Function();

final class AppRuntime {
  const AppRuntime({
    required this.controller,
    required this.researcherAuthenticator,
    required this.exportPassphraseStore,
    required this.exportService,
  });
  // Typed final fields.
}
```

`AppBootstrap` starts loading in `initState`, renders an immediate `MaterialApp` loading surface, routes to `DwieApp` on success, and shows a retry action on failure. Guard stale completions with an attempt token and dispose partially constructed runtime resources when necessary.

- [ ] **Step 4: Move all awaited setup out of `main`**

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AppBootstrap(loader: buildAppRuntime));
}
```

`buildAppRuntime()` owns secure storage, database, controller initialization, export store, and services.

- [ ] **Step 5: Run bootstrap and recovery tests**

Run: `flutter test test/app/app_bootstrap_test.dart test/integration/app_recovery_host_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/app/app_runtime.dart lib/app/app_bootstrap.dart lib/main.dart test/app/app_bootstrap_test.dart integration_test/app_recovery_test.dart test/integration/app_recovery_host_test.dart
git commit -m "feat: render app while study services initialize"
```

### Task 6: Permanent Android signing and Firebase distribution tooling

**Files:**
- Modify: `.gitignore`
- Modify: `android/app/build.gradle.kts`
- Create: `android/key.properties.example`
- Create: `scripts/build_android_release.sh`
- Create: `scripts/distribute_firebase.sh`
- Create: `docs/firebase-app-distribution.md`
- Modify: `README.md`

**Interfaces:**
- Build script produces `build/app/outputs/flutter-apk/app-release.apk` only when release signing properties resolve.
- Distribution script consumes `FIREBASE_APP_ID`, `FIREBASE_TESTER_GROUP`, release notes, and the signed APK.

- [ ] **Step 1: Add signing-secret exclusions and a safe example**

Ignore `android/key.properties`, `*.jks`, and `*.keystore`. The committed example identifies the permanent key location and alias without containing either password:

```properties
storeFile=/Users/manuchaudhary/Desktop/DWIE/secure/dwie-release.jks
keyAlias=dwie-release
```

The Firebase guide instructs the researcher to add `storePassword` and `keyPassword` only to the ignored local copy created during the interactive signing setup.

- [ ] **Step 2: Configure Gradle to require the release key for release builds**

Load `android/key.properties` with `java.util.Properties`, create `signingConfigs.release`, and set `buildTypes.release.signingConfig` to it. Fail with a clear message for release builds when the file or required keys are absent; keep debug builds unaffected.

- [ ] **Step 3: Add deterministic build and distribution scripts**

The build script runs dependency resolution, formatting verification, analysis, all host tests, and `flutter build apk --release`. The distribution script validates that the APK exists, `firebase` is installed, and both required Firebase variables are non-empty before running:

```bash
firebase appdistribution:distribute "$APK_PATH" \
  --app "$FIREBASE_APP_ID" \
  --groups "$FIREBASE_TESTER_GROUP" \
  --release-notes-file "$RELEASE_NOTES_FILE"
```

Scripts use `set -euo pipefail`, quote every path, and never echo secrets.

- [ ] **Step 4: Document the one-time signing and Firebase account procedure**

Document generating and backing up the permanent key, copying `key.properties.example`, exporting data before removing a debug-signed installation, registering `org.dwie.research.dwie_cams_app`, signing into Firebase, creating the private tester group, uploading, verifying invitation acceptance, and recording the release version.

- [ ] **Step 5: Validate scripts without publishing**

Run: `bash -n scripts/build_android_release.sh scripts/distribute_firebase.sh`

Run the distribution script without variables and confirm it exits non-zero with a clear missing-configuration message before contacting Firebase.

- [ ] **Step 6: Commit non-secret configuration**

```bash
git add .gitignore android/app/build.gradle.kts android/key.properties.example scripts docs/firebase-app-distribution.md README.md
git commit -m "build: prepare signed Firebase participant releases"
```

### Task 7: Professor-ready Word application guide

**Files:**
- Create: `/Users/manuchaudhary/Desktop/DWIE/DWIE_CAMS_Phase1_Participant_Application_Guide.docx`
- Use as sources: `README.md`, the approved specification, Android manifest, study model, EMA instrument, export service, and Firebase guide.

**Interfaces:**
- Produces: one editable `.docx` suitable for professor and ethics-team review.
- Claims must distinguish implemented, physically unverified, account-dependent, and future functionality.

- [ ] **Step 1: Read the complete document-authoring skill and required creation, template-selection, and render-verification references**

Use the workspace-provided document runtime. Immediately before authoring, run the required artifact-operation marker once for one DOCX output.

- [ ] **Step 2: Generate the report with a restrained academic layout**

Use Letter portrait, black title and headings, 11-point readable body text, generous margins, page numbers, and light-blue or dark-blue table headers with visible light-gray borders. Include:

1. Executive overview and Phase 1 status.
2. Functional architecture and offline data flow.
3. Fifteen-day participant journey.
4. Morning and evening EMA instruments with score directions.
5. Feature inventory.
6. Collected-data matrix and explicitly excluded data.
7. Android-access matrix with purpose and stored result.
8. Encryption, export timing, reader, and researcher workflow.
9. Firebase participant installation and update workflow.
10. Known limitations, validation requirements, and future roadmap.
11. Short demonstration and operating checklist.

- [ ] **Step 3: Render the DOCX to page PNGs and a QA PDF**

Run the packaged `render_docx.py` with `--emit_pdf` into a temporary QA directory. Confirm that every expected page renders.

- [ ] **Step 4: Inspect every page image at 100 percent and iterate**

Check title clarity, table wrapping, page breaks, headers, footers, glyphs, margins, clipping, overlap, and empty gaps. Revise and re-render after every correction until every page is clean.

- [ ] **Step 5: Run document structural checks**

Run the packaged heading audit, accessibility audit, and privacy metadata scrub. Re-render if any corrective edit changes layout. Deliver only the final DOCX, not QA PNGs or the PDF unless separately requested.

### Task 8: Full verification, signed APK, and controlled Firebase handoff

**Files:**
- Modify only if verification exposes a scoped defect.
- Produce: `build/app/outputs/flutter-apk/app-release.apk`
- Update: `docs/device-validation.md` only with tests actually performed.

**Interfaces:**
- Produces the final signed APK and evidence for analysis, tests, signature, package, and version.
- Firebase upload remains account-dependent until the authorized researcher signs in and supplies the Firebase App ID and tester group.

- [ ] **Step 1: Run formatting, analysis, and all host tests**

```bash
dart format --output=none --set-exit-if-changed lib test integration_test tool
flutter analyze
flutter test
```

Expected: all commands exit 0.

- [ ] **Step 2: Run Android integration tests on the connected device or emulator**

```bash
flutter test integration_test/app_recovery_test.dart -d emulator-5554
flutter test integration_test/cams_lifecycle_test.dart -d emulator-5554
```

Expected: PASS. Record the actual device ID, Android version, and results; do not mark untested physical-device rows complete.

- [ ] **Step 3: Create the user-owned permanent keystore and local properties**

Generate the key interactively so its password never appears in shell history or Git. Save it outside the repository, back it up to approved institutional storage, and create ignored `android/key.properties`. Confirm `git status --ignored` classifies the local properties as ignored.

- [ ] **Step 4: Build and inspect the universal release APK**

Run: `scripts/build_android_release.sh`

Inspect with Android build tools:

```bash
apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk
aapt dump badging build/app/outputs/flutter-apk/app-release.apk
```

Expected: signature verification succeeds; package is `org.dwie.research.dwie_cams_app`; version is `1.1.0` with code `2`; application label is `DWIE Study`.

- [ ] **Step 5: Install once and validate the participant journey**

Install the production-signed APK after exporting and removing any debug-signed copy. Launch from the **DWIE Study** icon rather than reopening the APK. Verify startup feedback, enrollment, permissions, both EMA variants using controlled device time, researcher PIN, study passphrase setup, export, reader extraction, and CSV readability.

- [ ] **Step 6: Publish to Firebase with the authorized account**

After the researcher signs in and supplies `FIREBASE_APP_ID` and `FIREBASE_TESTER_GROUP`, run `scripts/distribute_firebase.sh`. Verify the exact release appears in Firebase, the intended tester group is attached, and a test invitation can install the signed build.

- [ ] **Step 7: Commit any verified documentation updates and report completion accurately**

```bash
git add docs/device-validation.md README.md
git commit -m "docs: record Android participant release validation"
```

Do not commit the APK, keystore, signing properties, Firebase credentials, participant addresses, `.dwie` files, or decrypted exports. Report Firebase as pending if account setup or invitation verification was not completed.
