# DWIE CAMS participant app

Android-first, offline-first Flutter application for Phase 1 of the 15-day DWIE research protocol. It uses CARP Mobile Sensing (CAMS) to collect only approved study measurements, minimizes them before persistence, and stores them in an encrypted local database.

No server URL or credentials are required for Phase 1.

![DWIE participant onboarding running on Android](docs/dwie-live-onboarding.png)

## Current status

- Android participant application implemented.
- Live Android emulator launch verified.
- Automated tests cover study logic, UI, storage, encryption, readable export, sensing minimization, notifications, startup, and recovery.
- Version 1.3.8+14 requires explicit HTTPS status-only settings for signed release builds and includes the CAMS notification-icon fix. Pairing and minimized status remain available without archive transfer, including after day 15. Local encrypted manual export, schedules, database and assessment formats are unchanged. Production and physical-device qualification remain release gates.
- Permanent Android signing and Firebase App Distribution tooling are included; Firebase publishing still requires the institution's App ID and authorized account.
- Physical-device validation remains required for every Android model used in the study.

See [1.3.4 release validation](docs/device-validation-1.3.4.md) for the latest broader device-validation record, and [cognitive task methods](docs/task-methods-1.3.4.md) for reportable cognitive-task parameters. The [1.3.3 methods](docs/task-methods-1.3.3.md) and [device validation](docs/device-validation.md) remain available for analysis of the previous release. Candidate APKs are built at `build/app/outputs/flutter-apk/app-release.apk` and are not committed to Git. Building does not qualify a candidate for participant distribution.

## Phase 1 capabilities

- Researcher-assisted enrollment with a pseudonymous ID such as `DWIE-P001`.
- Seven baseline days, Day 0 laboratory visit, and seven follow-up days.
- Morning task window from 07:00 to 11:00.
- Evening task window from 18:00 to 22:00.
- Five required morning questions covering current mental fatigue, current stress, emotional drain, previous-night sleep, and capability for today's demands.
- Five required evening questions covering daily mental demand, daily stress, current mental fatigue, emotional drain, and detachment from work or study.
- A three-minute psychomotor vigilance task (PVT) after EMA in every morning and evening non-laboratory battery.
- A three-minute arrow Flanker task in the evening on ordinal study days 2, 5, 9, and 12.
- The 25-item student Copenhagen Burnout Inventory (CBI-S) in the evening on ordinal days 1, 4, 8, and 11.
- A supervised Day 0 flow: pre-experiment PSS-10, pre-experiment VAS-F, experiment markers, and post-experiment VAS-F, gated by the existing researcher PIN.
- Screen state, 15-minute broad app-use category intervals, cumulative steps, battery, charging, connectivity, and collection-health measurements.
- Local reminders and recovery after the app process restarts.
- Researcher PIN gate with five-attempt lockout.
- A distinct per-participant export passphrase bound to the deployment in Android secure storage after researcher-PIN authorization, with recovery recorded in the institution-approved password manager.
- Password-encrypted `.dwie` transfer files with checksum verification and a bundled reader that extracts analysis-ready CSV and NDJSON.
- Archive-before-reset behavior that preserves the encrypted database.

The app does **not** store names, contact details, messages, typed content, contacts, call logs, audio, photos, video, precise location, Wi-Fi identifiers, Bluetooth observations, IP addresses, individual app names/package names, bedtime settings, alarms, or sleep duration/quality inferred from the phone.

## Repository structure

```text
dwie_cams_app/
├── android/                  Android application and native integration
├── docs/                     Validation notes and screenshots
├── integration_test/         Android lifecycle and recovery tests
├── lib/
│   ├── app/                  Application bootstrap, state, and theme
│   ├── export/               Encrypted research export creation
│   ├── notifications/        Local EMA reminders
│   ├── sensing/              CAMS configuration and data minimization
│   ├── storage/              Encrypted SQLite and secure key storage
│   ├── study/                Protocol models, schedule, and study engine
│   ├── ui/                   Participant, setup, and researcher screens
│   ├── main.dart             Participant application entry point
│   └── main_preview.dart     UI-testing-only entry point
├── test/                     Unit, widget, integration-host, and visual tests
├── pubspec.yaml              Flutter dependencies and package metadata
└── README.md                 Project setup and operating guide
```

Generated directories such as `.dart_tool/` and `build/` are not source code and should not be committed.

## Requirements

- macOS, Linux, or Windows development computer.
- Flutter with Dart 3.10 or newer. Verified locally with Flutter 3.47.2 and Dart 3.13.2.
- Java 17 or newer.
- Android SDK with Android platform 37 available.
- An Android emulator or a physical Android device.
- Full Xcode is **not** required for Android development.

Check the environment:

```bash
flutter --version
flutter doctor -v
flutter emulators
flutter devices
```

The Android toolchain should have a green check in `flutter doctor -v`.

## First-time setup

```bash
cd ~/Desktop/DWIE/dwie_cams_app
flutter pub get
flutter analyze
flutter test
```

If the repository is cloned under a different name or location, use that path instead.

## Run on an Android emulator

List the available emulators:

```bash
flutter emulators
```

Start one using the ID shown in the first column. This computer currently has an emulator named `small_phone`:

```bash
flutter emulators --launch small_phone
```

Wait for it to appear:

```bash
flutter devices
```

Then run the app using the Android device ID reported by Flutter:

```bash
flutter run -d emulator-5554
```

The emulator number can change. Always use the current ID from `flutter devices`.

While `flutter run` is active:

- Press `r` for hot reload.
- Press `R` for a full hot restart.
- Press `d` to detach while leaving the app open.
- Press `q` to stop the app.

### Preview scheduled tasks during UI testing

The normal `lib/main.dart` entry point contains no route to the task-preview
menu. To inspect EMA, PVT-B, Flanker, CBI-S, PSS-10, and VAS-F outside their
scheduled study windows, explicitly run the separate UI-testing entry point:

```bash
flutter run -t lib/main_preview.dart -d <android-device-id>
```

Do not use `lib/main_preview.dart` for a participant build. The release script
builds the default `lib/main.dart` entry point, so preview tools are absent from
the signed participant APK.

## Run on a physical Android phone

1. Open the phone's **Settings → About phone**.
2. Tap **Build number** seven times to enable Developer options.
3. Enable **USB debugging** under Developer options.
4. Connect the phone by USB and approve the computer's debugging prompt.
5. Confirm that Flutter detects it:

```bash
flutter devices
adb devices
```

6. Launch using the device ID shown by Flutter:

```bash
flutter run -d <android-device-id>
```

Keep the phone unlocked during the first installation and permission setup.

## Five-minute demonstration

1. Launch the app and review the study and privacy introduction.
2. Confirm that formal consent was completed outside the app.
3. Continue to enrollment and enter `DWIE-P001`.
4. Keep protocol version `1.3` and choose today's date as the lab date to demonstrate Day 0 controls.
5. Review the calculated 15-day study period and finish enrollment.
6. Work through the Android access cards. A denied permission is recorded as a coverage gap and does not disable unrelated collection.
7. Open **Today** to show the current phase, collection health, ordered task batteries, and the locked Day 0 laboratory flow.
8. Open **Study status**, **My data**, and **Help** from the participant navigation.
9. Open **Help → Researcher access** and create a six-digit researcher PIN.
10. Set the study export passphrase once, then create and share an encrypted export.
11. On the research computer, verify and extract the export into readable CSV files using the bundled reader.

Task batteries are available only inside their configured morning or evening window. The supervised laboratory questionnaires are available only on Day 0 and relock whenever the app leaves the foreground.

## Fifteen-day participant schedule

Ordinal day 1 is seven days before the laboratory visit, day 8 is the laboratory day, and day 15 is seven days after it. Tasks must be completed in the order shown by the app; participants cannot choose the order because a fixed order reduces avoidable protocol variation.

| Days | Morning | Evening | Expected active time |
|---|---|---|---|
| 1, 4, 11 | EMA → PVT | EMA → PVT → CBI-S | about 5 min morning; 9–12 min evening |
| 2, 5, 9, 12 | EMA → PVT | EMA → Flanker → PVT | about 5 min morning; 8–10 min evening |
| 3, 6, 7, 10, 13, 14, 15 | EMA → PVT | EMA → PVT | about 5 min per window |
| 8 (laboratory day) | Supervised pre PSS-10 → pre VAS-F → experiment → post VAS-F | CBI-S only | lab protocol time plus about 4–7 min evening |

EMA and CBI-S save encrypted drafts and resume at the first unanswered item. PVT and Flanker use reaction-time timing, so leaving, closing, or interrupting either task records the attempt as aborted; the participant starts that task again from the beginning. A completed task cannot be submitted twice.

EMA uses a seven-point anchored scale and begins with no response selected. Its resting handle is shown at the left edge only as a visual affordance; it does not store value 1 until the participant taps or drags. EMA, CBI-S, and VAS-F provide a 64-pixel touch region: participants can tap anywhere or drag smoothly, and discrete responses settle on an allowed value. PVT-B uses a separate stimulus panel and response button, a 10-second practice, a three-minute scored block, 0–3 second randomized delays, a 30-second omission timeout, and a 355 ms lapse threshold. Flanker uses 10 practice trials followed by a three-minute scored block: an 800 ms fixation cross precedes simultaneous, static five-arrow stimuli, with a 1,500 ms response deadline. Its five equal 48×48 logical-pixel arrow cells use a dark navy `#102A43` stroke. The completed scored-trial count varies with response speed. CBI-S presents three numbered items per page on a five-point Never-to-Always scale, with persistent Back/Continue controls and the final item alone on page nine. The primary CBI-S score uses the refined 23-item definition (items 10 and 22 excluded); an explicitly labelled exploratory 25-item score reverse-scores item 10. Scores are research outcomes, not diagnoses.

PVT-B and Flanker show brief instructions before practice. No task attempt or orientation lock begins until the participant presses **Start practice**. Flanker then shows a short landscape orientation screen; **Begin practice** starts its attempt and practice trials. Both tasks pause after practice until **Start task** is pressed, so reading time is excluded from scored timing. For PVT-B, the fixed stimulus panel is up to 240 logical pixels wide and 140 high, with a black background, 4-pixel dark-red `#8B0000` outline, and a 48-pixel yellow `#FFEB3B` counter. The physically separate teal PRESS button is a responsive 96–120-pixel square. The entire control group sits 24 logical pixels above the screen centre. These display dimensions are the DWIE mobile adaptation, not standard PVT-B dimensions; they are versioned in the encrypted export. Cognitive testing must be completed on the same validated phone model/configuration for within-study comparability.

The Flanker generator version `flanker-sequence-v4` shuffles groups of four containing one congruent-left, congruent-right, incongruent-left, and incongruent-right trial. It prevents runs longer than three of the same condition or centre direction. Complete groups are exactly balanced; a timed stop may leave the final partial group slightly imbalanced. The session seed, actual condition counts, trial timing, and instrument version are exported. Earlier `v2` and `v3` sessions used different stimuli/timing and must be distinguished during analysis.

### Day 0 supervised laboratory flow

1. The researcher unlocks the lab card with the existing six-digit researcher PIN; no second lab password exists.
2. The participant completes PSS-10 once, before the experiment. It refers to the previous month and is not repeated afterward.
3. The participant completes all 18 VAS-F items before the experiment.
4. The app records the experiment start, relocks, and waits while the external experiment runs.
5. The researcher unlocks the end step, records experiment end, and hands the phone back.
6. The participant completes the same 18 VAS-F items after the experiment; the app then closes the lab session.

PSS-10 and VAS-F show two items per page, start with no selected response, save encrypted drafts after each response, and restore the first incomplete page after interruption.

## Android permissions and setup

- **Notifications:** used for local EMA reminders.
- **Physical activity:** used for step and movement context; location is not requested.
- **Usage access:** granted from Android Settings. While collection is active, CARP queries historic usage about every 15 minutes; the app immediately retains only broad category, duration, interval bounds, and a stable interval key. Package names and labels are discarded before persistence.
- **Battery optimization:** the setup card opens the manufacturer's Android settings so the participant can allow background activity. The app does not request Android's broad ignore-optimization permission.
- **Foreground service:** supports active study collection and collection-health reporting.

Samsung may label background controls differently from Pixel/stock Android. Use the app's setup link, allow background activity for **DWIE Study**, and validate both a Samsung device and at least one non-Samsung device before deployment. These settings improve collection continuity but do not guarantee uninterrupted samples; gaps remain explicit in `sensing_coverage.csv`.

The app does not read Digital Wellbeing screens, bedtime mode, alarms, wearable heart rate, or sleep. A participant may use those phone features personally, but Phase 1 does not import them or treat bedtime settings as measured sleep.

The manifest deliberately removes transitive Bluetooth, beacon, Wi-Fi identifier, coarse-location, package-deletion, and location-foreground-service components that are outside the Phase 1 protocol.

Participants should open the app once after restarting their phone so state and reminders are reconstructed.

## Tests and analysis

Run the complete host suite:

```bash
flutter test
```

Run static analysis and formatting checks:

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test integration_test tool
```

Run an Android integration test on a connected target:

```bash
flutter test integration_test/cams_lifecycle_test.dart -d <android-device-id>
```

The physical-device matrix in `docs/device-validation.md` must be completed on every supported manufacturer and model before participant deployment.

## Build and install APKs

Build an ARM64 debug APK:

```bash
flutter build apk --debug --target-platform android-arm64
```

Output:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

Install it over USB:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

The debug APK is intended only for development and controlled demonstrations.

For participant distribution, complete the permanent signing setup in
[Firebase App Distribution](docs/firebase-app-distribution.md), then run:

```bash
scripts/build_android_release.sh
```

The signed universal APK is created at:

```text
build/app/outputs/flutter-apk/app-release.apk
```

For controlled manual installation, transfer the APK to the phone, open it from the Files app, and grant the requested “Install unknown apps” permission. Disable that permission again afterward if it is no longer needed.

## Participant workflow

1. Complete formal consent with the study team outside the application.
2. Enroll using the assigned pseudonymous participant ID, approved lab date, and protocol version.
3. Complete the guided Android access setup.
4. Open **Today** during both task windows and complete the tasks in the displayed order.
5. Leave collection enabled during the 15-day protocol.
6. Open the app once after every phone restart.
7. Contact the study team if **Study status** reports a persistent collection gap.

Participants should not access researcher export or reset functions.

## Researcher workflow

1. Open **Help → Researcher access**.
2. On first use, create a six-digit PIN known only to authorized study staff.
3. Review participant ID, protocol version, study phase, and collection status.
4. On first use only, set the strong study export passphrase of at least 12 characters. It is stored in Android secure storage and is separate from the researcher PIN.
5. On later visits, create a `.dwie` export without inventing another password.
6. Transfer the export and its study passphrase through separate approved channels.
7. Verify and extract the file on the research computer:

```bash
dart run tool/dwie_export_reader.dart \
  --input /path/to/DWIE_P001_xxxxxxxxxxxx.dwie \
  --output /path/to/DWIE_P001_export
```

8. Open the analysis-ready CSV files in `tables/`. Raw/minimized files include `ema.csv`, `sensing.csv`, task trial/session files, CBI-S item/score files, `pss10_responses.csv`, `pss10_scores.csv`, `vas_f_responses.csv`, `vas_f_scores.csv`, and `lab_timeline.csv`. Derived files are `sensing_daily.csv`, `sensing_hourly.csv`, and `sensing_coverage.csv`.
9. Verify receipt before performing archive and reset.
10. Archive and reset only after confirming the participant ID and re-entering the researcher PIN.

Five failed PIN attempts lock researcher access for five minutes. Reset preserves the previous encrypted database as an archive; the application does not provide a direct deletion path.

## Storage and export security

- Local study records use per-record AES-256-GCM encryption.
- The database key is held by Android secure storage.
- Events are append-only and study state is reconstructed from encrypted metadata and events.
- `.dwie` exports use AES-256-GCM encryption.
- PBKDF2-HMAC-SHA256 derives the export key from a password using a random salt and 310,000 iterations.
- The encrypted archive contains a manifest, SHA-256 checksums, versioned grouped NDJSON events, normalized EMA/sensing/assessment CSV tables, and a data dictionary. Schema 4 exports preserve older schema 1–3 events without rewriting their meaning.
- The reader authenticates and verifies every checksum before writing plaintext. Successful extraction is atomic; failed verification leaves no partial dataset.

Never commit `.dwie` exports, participant data, passwords, signing keys, or credentials to GitHub.

## GitHub setup

Create an empty private repository in the DWIE GitHub organization. Do not initialize it with another README, `.gitignore`, or license. Then connect this local repository:

```bash
git remote add origin git@github.com:manuc18/dwie-cams-app.git
git push -u origin main
```

Use a separate repository for future experiment-control code, analysis code, or research documentation.

## Troubleshooting

### Flutter offers only macOS and Chrome

No Android target is running. Start an emulator first:

```bash
flutter emulators
flutter emulators --launch small_phone
flutter devices
flutter run -d emulator-5554
```

Do not choose macOS or Chrome for this Android-first application.

### `xcrun` cannot find `xcodebuild`

Flutter attempted to build the macOS application because macOS was selected as the target. Start an Android emulator and pass its device ID with `-d`. Installing Xcode is unnecessary unless macOS or iOS development is intentionally added later.

### Emulator does not appear after launch

Wait for Android to finish booting and run `flutter devices` again. On the current Homebrew Android CLI setup, the emulator can also be launched directly:

```bash
android --sdk=/opt/homebrew/share/android-commandlinetools emulator start small_phone
```

### Android licenses are missing

```bash
flutter doctor --android-licenses
flutter doctor -v
```

### First build is slow

The first Android run downloads dependencies and compiles Gradle artifacts. Later builds and hot reloads reuse the cache and are substantially faster.

### The phone asks to install or update every time

Launch **DWIE Study** from the phone's app icon after installation; do not reopen the APK from Downloads. Distribute every participant build with the same permanent signing key and a higher version code. A debug-signed copy cannot be updated by a production-signed APK, so export required data and uninstall the debug copy before the first participant release.

### Beacon service message during debug startup

CAMS brings a beacon plugin transitively, but Bluetooth and beacon sensing are intentionally outside this protocol. The Android manifest removes those components. A debug log may report that the beacon service is not declared; the participant UI still launches and Phase 1 does not depend on that plugin.

### Reminders after a phone restart

The manifest permits boot-completed handling for deferred status WorkManager jobs. That worker does not restart sensing or reconstruct reminders. Ask the participant to open the app once after every reboot so reminders and sensing intent are reconstructed. Actual reboot behavior remains a device release check.

### The app says collection needs attention

Assessments and saved responses remain available. Open **Status** and use **Review setup** for Android permissions/battery settings or **Retry collection** for a stopped foreground service. The app shows stable participant-safe guidance rather than system exception text. If retry fails repeatedly, record the displayed recovery category and phone model for the study team.

## Known deployment constraints

- Minimized status and supervised pairing require explicit status-only HTTPS configuration. Default builds make no remote requests. Archive transfer is disabled in status-only builds; local manual `.dwie` export remains the full-record recovery path. The legacy synthetic flag enables loopback tests only.
- Physical-device CAMS lifecycle and OEM background behavior must be validated before study deployment.
- `QUERY_ALL_PACKAGES` is restricted by Google Play policy. Phase 1 should use controlled sideloading or an approved internal distribution route unless a separate Play policy review authorizes publication.
- Firebase upload requires an authorized Firebase account, the registered Firebase App ID, and a tester-group alias; local release building does not.
- Some transitive CAMS plugins currently emit a Kotlin Gradle compatibility warning with newer Flutter versions and will need dependency upgrades before that warning becomes an error.

## Remote status monitoring: status-only release configuration

The separate `dwie-research-platform` repository provides researcher OIDC/MFA
sign-in, supervised pairing, minimized status and the 15-day dashboard. Its
`docs/operations.md` is the operator runbook and release checklist. Configure the
phone only for the approved deployment origin and record the exact APK hash.
An APK build does not establish that its API is deployed or approved for cohort use.

Do not configure remote upload for real participants until the institution has
recorded host/storage region, consent and protocol wording, retention/deletion
(including backups), approved IdP/MFA/allowlist, operational ownership and a
successful backup restore. A later reviewed production release must explicitly
enable approved use. This status-only release transmits neither `.dwie` archives
nor answers, scores, trials, raw sensing, app identities or passphrases. Full
records stay encrypted on the phone and remain available through researcher
manual export. A later archive-transfer release needs separate approval.

Both build settings are required for status-only sync. This example is a
synthetic staging candidate, not a cohort release:

```sh
flutter build apk --debug \
  --dart-define=DWIE_SYNC_MODE=status-only \
  --dart-define=DWIE_SYNC_ENDPOINT=https://synthetic.example.invalid
```

The URL above is a placeholder, not a service. Use a separate approved synthetic
HTTPS staging service for fabricated records. A signed production candidate uses
the approved production HTTPS origin with the same `DWIE_SYNC_MODE=status-only`
and no synthetic flag, after platform and device release gates pass. Build flags
contain no secrets. Absent/unknown mode or invalid, credential-bearing, query,
fragment or HTTP endpoints disable all clients without blocking local startup.
Status-only mode never creates an archive network client, even if the synthetic
flag is accidentally supplied. Startup, resume and the headless worker share
these factories. A saved pairing alone cannot activate sync.

For local tests only, omit `DWIE_SYNC_MODE` and set `DWIE_SYNTHETIC_SYNC=true`
with a loopback endpoint (`localhost`, `127.0.0.1` or `::1`). This legacy test
configuration permits HTTP and synthetic archive tests; it cannot enable remote
hosts. An Android phone's localhost refers to that phone, so a controlled
`adb reverse` setup is needed for a host listener. Leave both mode and endpoint
unset and the synthetic flag absent/false for offline default builds.

For supervised testing, create a fabricated unique `DWIE-P###` record and lab
date in the service, enroll a fresh test phone with the same values, then enter
the ten-minute single-use code in the local researcher area. Pairing keeps the
phone's deployment UUID and saves only its scoped upload token in Android secure
storage. Never place researcher credentials, passphrases, names, or contact
details in the APK/service. Keep any real identity register separate. Preserve
the existing local export-passphrase recovery process.

Status contains task completion/due/missed flags, study day, collection and
permission summaries, revision and timestamps, never answers, scores, trials or
raw sensing. `Received` acknowledges only the last minimized status. A daily
worker can resend the last observation without refreshing sensing health.
`source_at` is phone observation, `received_at` is a revision's server receipt,
and `last_seen_at` is accepted server contact. Silence does not mean missed:
the dashboard reports unknown/unreported tasks and a 48-hour contact warning
during the active protocol. Its active date boundaries are disclosed UTC
approximations. Explicit collection/permission trouble also needs attention.

Only the enrollment's creating researcher can revoke the device token and
pending codes; existing remote status and local records remain. An invalid or
revoked token shows `needs attention`, retains queued status and requires
supervised action. Re-pair the same UUID/ID/date after revocation; a replacement
UUID requires a new unique enrollment in this release. Do not erase local data
to solve pairing/sync errors. Pending status blocks archive/reset until receipt.
Use local encrypted manual export if full records need recovery.

Before a real cohort, validate the exact candidate APK on both Samsung and
non-Samsung phones: offline/reconnect, process death/reboot, daily WorkManager,
Keystore persistence, native lock release after Android engine teardown,
foreground sensing while a worker opens/closes storage, permission recovery,
all assessments, and local export. A prior isolated emulator rehearsal hit a
transitive `dchs_flutter_beacon` teardown error (`lateinit channel`); reliable
Android worker/reboot behavior remains unverified. Local automated tests and an
APK build do not replace those device checks. Default builds preserve local
collection while the remote release gate stays closed.

Regression commands:

```sh
flutter test --no-pub test/app/app_controller_startup_test.dart
flutter test --no-pub
flutter analyze
flutter build apk --debug --target-platform android-arm64
flutter devices
```

The startup regression uses an encrypted SQLite repository, saved synthetic
pairing, real local HTTP receiver, foreground startup/resume and headless worker.
It checks zero requests with default/missing endpoint/disabled settings,
strict HTTPS status-only configuration, archive disablement and successful
receipt with an explicitly enabled local synthetic endpoint. Native
Android secure storage, scheduler and physical devices remain separate gates.

## Final archive transfer and recovery: synthetic only

The automatic transfer behavior below is retained only for loopback synthetic
tests. Status-only releases never prepare a transfer outbox or upload an archive,
even after completion. On-phone records and manual encrypted export remain
available; completion status still retries independently through the status outbox.

After the day-15 window closes and the phone records study completion, the app
creates one verified encrypted `.dwie` archive using its deployment-bound
passphrase, queues an immutable copy, and retries the same bytes after connection
loss, app restart or deferred work. A receipt must match deployment, digest and
size before **Final upload received** appears. Status receipt alone never means
the full archive arrived. No acknowledgment deletes local records or ciphertext.

While the sensing runtime remains alive in the background, its periodic schedule
check and measurement-health callbacks detect study closure without a foreground
resume. It stops intake, drains accepted writes and releases sensing ownership
before recording completion and preparing the archive. A headless worker owns
separate reset/sensing leases and never forces a live collector's lock open.
Android suspension can delay execution; physical-device timing remains a gate.

Headless work durably queues and attempts a minimized completion report before
export, even if the passphrase or archive transport is unavailable. It preserves
the original completion event time and any prior health observation timestamp;
it does not claim to have rechecked sensors or permissions. Interrupted runs
recover missing completion reports and reuse pending revisions on retry.

**Final upload pending** means server confirmation is still awaited. Open the app
with a connection to retry; Android background timing is not guaranteed.
**Final upload needs attention** means supervised recovery is needed, for example
a missing key, storage problem, pairing failure or invalid receipt. Keep the app
and records on the phone. Do not reset or uninstall to repair an upload: pending
final transfer blocks reset to preserve recovery. Missing/lost keys never produce
an empty archive. Manual researcher export remains available with the original
deployment-bound passphrase; preserve any legacy recovery key.

The dashboard shows pending until receipt, or needs attention 24 hours after the
server first accepts a completion report. Phone source clocks and repeated stale
status cannot restart this timer. Researchers can download ciphertext or open
verified CSVs locally in the browser. Wrong keys or damaged archives reveal no
partial tables. Recovery replacements require a fresh, short-lived researcher
authorization bound to deployment/digest/size, preserve earlier versions and audit,
and use a supervised researcher-browser upload of a locally verified manual
export; the participant app cannot authorize or
silently regenerate a replacement. See the platform's `docs/archive-operations.md`.

Candidate 1.3.8+14 still requires Samsung/non-Samsung restart/reboot, background
work, low-storage and sensing teardown checks, supervised pairing, status-only
staging receipts, manual export and the approved platform backup/restore and
governance gates. It is not qualified for participant distribution by local tests.
