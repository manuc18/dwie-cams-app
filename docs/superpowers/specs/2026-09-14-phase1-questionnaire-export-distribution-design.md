# DWIE Phase 1 Questionnaire Export and Distribution Design

## Purpose

This design updates the Android participant application for Phase 1 of the DWIE study. It replaces the EMA instrument, makes encrypted exports easier for authorized researchers to use, improves cold-start feedback, establishes permanent Android release signing, prepares private Firebase App Distribution, and defines the accompanying professor-facing application report.

The application remains Android-first, offline-first, pseudonymous, and limited to the approved 15-day protocol. This change does not add a research server or remote sensing upload.

## Study protocol and EMA instrument

The study continues to run for 15 days: seven baseline days, Day 0, and seven follow-up days. The morning response window remains 07:00 to 11:00 and the evening response window remains 18:00 to 22:00. Each questionnaire can be submitted once per study day during its window, and a submitted response remains immutable.

Every item uses a required integer scale from 0 to 10. The interface shows question-specific endpoint labels so the direction of each score is unambiguous. Mental fatigue, stress, emotional drain, mental demand, and detachment use `0 = Not at all` and `10 = Extremely`. Sleep quality uses `0 = Very poorly` and `10 = Very well`. Capability uses `0 = Not at all capable` and `10 = Completely capable`.

### Morning questions

1. `mental_fatigue_now`: How mentally fatigued do you feel right now?
2. `stress_now`: How stressed do you feel right now?
3. `emotional_drain_now`: How emotionally drained do you feel right now?
4. `sleep_quality_last_night`: How well did you sleep last night?
5. `capability_for_demands_today`: How capable do you feel of handling today’s demands?

### Evening questions

1. `mental_demand_day`: How mentally demanding was your day today?
2. `stress_day`: How stressed did you feel today?
3. `mental_fatigue_now`: How mentally fatigued do you feel right now?
4. `emotional_drain_after_activities`: How emotionally drained do you feel after today’s activities?
5. `detachment_from_work_study`: How detached or disconnected did you feel from your work or study today?

The EMA screen presents one question at a time, shows progress from question 1 through question 5, and provides a review screen before submission. There is no not-applicable response in schema version 2.

## Schema and compatibility

New events use schema version 2. The stored EMA payload contains the response period and a versioned `responses` object keyed by the stable identifiers above. It does not rely on question order for interpretation.

Existing schema-version-1 events remain readable and exportable. They are not rewritten or assigned new meanings. The export reader and data dictionary describe version-1 and version-2 fields separately. A deployment may therefore contain both versions after an application update without corrupting earlier records.

The app version is increased to `1.1.0+2`. The protocol version remains researcher-entered study metadata and is not silently changed for an enrolled participant.

## Researcher authentication and export secret

The six-digit researcher PIN continues to protect the researcher area and retains the five-failure, five-minute lockout behavior. The PIN is an authorization control and is not used as an encryption key.

A strong study-wide export passphrase is configured once from the researcher area. It must contain at least 12 characters and is stored through Android secure storage. The research team must keep a separate backup in an approved institutional password manager. The participant-facing interface never displays the passphrase.

After configuration, a researcher enters only the six-digit PIN to access researcher tools and can create an export with one action. The app retrieves the passphrase from secure storage for encryption. A PIN-protected control allows an authorized researcher to replace the stored study passphrase for future exports, but changing it does not re-encrypt files already created.

## Encrypted export format

The `.dwie` container remains the transfer and archival format. It uses AES-256-GCM authenticated encryption and a password-derived key. The existing `DWIE1` format remains supported. New exports retain explicit KDF parameters, random salt and nonce values, an authenticated payload, a manifest, and SHA-256 file checksums.

Export is available after enrollment at any time during or after the study. It is non-destructive. The recommended operating procedure is to use interim exports only for approved backup or quality checks and to create a final verified export after Day +7 before archive and reset.

Export filenames use the form `DWIE_P001_<short-deployment-id>.dwie`, avoiding the previous duplicated `DWIE_DWIE-P001` prefix.

The encrypted payload contains:

- `manifest.json` with format, participant, deployment, protocol, schema, record count, and checksums.
- Grouped NDJSON event files preserving complete event records.
- `tables/ema.csv` with schema-aware question identifiers and readable question text.
- `tables/lab_markers.csv`.
- `tables/coverage.csv`.
- `tables/permissions.csv`.
- `tables/sensing.csv` with normalized sensing records.
- `data_dictionary.csv` describing columns, units, allowed values, and score direction.

## Export reader

A cross-platform Dart command-line reader is included in the repository. A researcher runs it with an input `.dwie` file and destination directory. It prompts for the passphrase with terminal echo disabled, decrypts in memory, verifies authenticated encryption and every checksum, and writes output only after all verification succeeds.

The output consists of ordinary CSV, NDJSON, JSON, and data-dictionary files. The tool prints the destination and opens or identifies the output folder so the researcher can immediately open CSV files in Excel, R, Python, SPSS, or another approved analysis tool. It does not generate an HTML report by default and never contacts a network service.

An existing `.dwie` file can be opened only with the password used to create it. If that password was lost but the source deployment still exists on the phone, the researcher can create a new export after configuring the study-wide passphrase.

## Application startup

Flutter renders a branded initialization screen immediately. Database access, secure-key loading, study reconstruction, permission checks, CAMS startup, and notification synchronization run asynchronously after `runApp`.

Successful initialization routes to onboarding or the participant home screen. Failure routes to a readable recovery screen with retry and a concise diagnostic message. Retrying creates no duplicate study events and does not reset or delete data.

This change improves perceived startup time. Release-mode cold-start timing must also be measured on each physical validation device because CAMS and manufacturer background policies can affect actual duration.

## Android identity and release signing

The permanent Android application ID is `org.dwie.research.dwie_cams_app`.

A permanent DWIE release keystore is created outside the repository. Its passwords and path are stored outside Git and referenced through ignored local signing properties. The keystore and credentials must be backed up in approved institutional storage. All participant releases use this same signing identity.

The first production-signed APK cannot update the previously installed debug-signed APK. Any required data must be exported before uninstalling the debug build. After installing the first production-signed release, later builds with the same application ID, signing key, and higher version code update in place without deleting application data.

The deliverable is a signed universal release APK to support the widest reasonable set of Android devices. The release signature and package identity are inspected before handoff.

## Firebase App Distribution

Firebase App Distribution is the private Phase 1 distribution channel. Register the Android application using the permanent package ID. The repository includes a repeatable distribution command that accepts the Firebase App ID, tester group, APK path, and release notes through local configuration or environment variables. Firebase credentials and tester addresses are never committed.

Actual Firebase registration and upload require the authorized DWIE Google account. The researcher signs in, creates or selects the DWIE Firebase project, registers the Android app, creates a private participant tester group, and runs the distribution command. Participant contact emails are managed separately from pseudonymous study identifiers and in accordance with the approved study protocol.

Participants receive a private invitation, install the signed build, complete Android access setup, and subsequently receive only intentionally published versions. Direct debug APKs are not distributed.

## Data access and minimization

The implemented phone access remains limited to notifications, physical activity, usage access, battery-optimization settings, network state, foreground-service operation, and package visibility used to derive broad application categories. Individual application names and package identifiers are discarded before persistence.

The application does not collect names, contact details, messages, typed content, contacts, call logs, microphone audio, photos, video, precise location, Wi-Fi identifiers, Bluetooth observations, or IP addresses.

## Validation

Automated tests cover:

- Both five-question EMA instruments and their endpoint labels.
- Required 0-to-10 validation, review, immutable submission, and window restrictions.
- Schema-version-2 persistence and mixed version-1/version-2 reconstruction.
- CSV columns, question text, data dictionary, sensing table, and cleaned filenames.
- Study-wide passphrase setup, secure retrieval, change behavior, and researcher PIN gating.
- Reader success, incorrect password, tampered archive, checksum mismatch, and no partial plaintext output.
- Immediate startup UI, successful initialization, retry, and failure recovery.
- Android signing configuration and distribution-script input validation.

Before participant release, the project must pass formatting, static analysis, all unit and widget tests, Android integration tests, a clean release build, APK signature inspection, and the physical-device validation matrix. A real Firebase upload cannot be claimed complete until the authorized account setup and tester invitation are verified.

## Documentation deliverables

The repository README is updated with release signing, reader usage, Firebase distribution, debug-to-release migration, and participant installation instructions.

An editable Word report titled `DWIE CAMS Phase 1 Participant Application Guide` explains the research purpose, implemented functionality, 15-day participant journey, EMA instrument, collected and excluded data, Android access, storage and encryption, export timing, researcher workflow, distribution, current limitations, and future roadmap. It clearly distinguishes implemented behavior, required physical-device validation, account-dependent Firebase steps, and future work.

## Future work outside this change

- A research server that receives verified encrypted exports.
- Remote collection-health monitoring and support alerts.
- Institution-managed identity and role-based researcher accounts.
- A graphical desktop export viewer if the CSV workflow proves insufficient.
- iOS support after Android Phase 1 validation.
- Configurable protocols and questionnaires delivered from an approved study-management service.
