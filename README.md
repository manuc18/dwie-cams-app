# DWIE Study participant app — Phase 1

Android-first, offline-first Flutter application for the 15-day DWIE participant protocol. The app uses CARP Mobile Sensing (CAMS), but deliberately configures no CAMS data endpoint: approved measurements are minimized in memory and stored in an encrypted local SQLite repository. No server URL or credentials are required for Phase 1.

## What is implemented

- Researcher-assisted enrollment using a pseudonymous ID in the form `DWIE-P001`, laboratory date, and protocol version.
- A seven-day baseline, Day 0 laboratory visit, and seven-day follow-up.
- Morning (07:00–11:00) and evening (18:00–22:00) EMA check-ins for fatigue, stress, workload, and sleep quality.
- Day 0 start/end laboratory markers and append-only event history.
- Screen state, broad app-use category/duration, steps/activity, battery/charging, connectivity status, and collection-health sensing.
- Per-record AES-256-GCM encryption at rest with the database key held by Android secure storage.
- Researcher PIN gate, five-attempt lockout, password-encrypted `.dwie` export, checksum verification, share sheet, and archive-before-reset behavior.
- Local check-in reminders and reconstruction of study state after process restart.

The app does **not** collect names, contact details, message or typed content, contacts, call logs, audio, photos, video, precise location, Wi-Fi identifiers, Bluetooth observations, IP addresses, or individual app names/packages in the stored dataset.

## Prerequisites

- Flutter compatible with Dart 3.13 (this workspace was verified with Flutter `3.48.0-1.0.pre-70`).
- Java 17 or newer.
- Android SDK platform 37, Android build tools, and NDK `28.2.13676358`.
- An Android device with developer mode/USB debugging, or an Android emulator.

From the Flutter repository root used by this workspace:

```bash
cd dwie_cams_app
../bin/flutter pub get
../bin/flutter analyze
../bin/flutter test
../bin/flutter build apk --debug --target-platform android-arm64
../bin/flutter run -d <device-id>
```

The debug APK is produced at `build/app/outputs/flutter-apk/app-debug.apk`. Use a properly protected release signing key before distributing study builds.

## Participant and researcher workflow

1. Complete formal consent outside the app.
2. On the enrollment screen, enter the assigned pseudonymous ID, confirm the laboratory date and protocol, and review the derived study dates.
3. Follow the guided Android access cards. A denied or unavailable permission becomes a visible coverage gap; it does not block all other collection.
4. The participant uses Today for check-ins and can review Study status, My data, and Help at any time.
5. Study staff open **Help → Researcher access**. On first use, create a six-digit local PIN. Five failed attempts lock researcher access for five minutes.
6. Create an encrypted export with a strong password of at least 12 characters. Transfer the `.dwie` file and its password through separate channels. The app decrypts and verifies every file checksum before opening the Android share sheet.
7. Archive and reset only after confirming the participant ID and re-entering the researcher PIN. Reset renames and preserves the encrypted database; it has no deletion path.

## Android access notes

- **Usage access:** Android Settings grants access to aggregate foreground usage. The native bridge maps packages to broad categories; package names and application labels are discarded before persistence.
- **Physical activity:** used for step/activity context. Location is not requested.
- **Battery optimization:** the setup card opens Android’s system settings. Manufacturer behavior varies, so background reliability must be verified on each study device model.
- **Notifications:** reminders are reconstructed from encrypted study state whenever the app starts or resumes. Because the intentionally narrow manifest omits boot-completed access, participants should open the app once after a reboot.
- **`QUERY_ALL_PACKAGES`:** needed to map installed packages to Android’s broad application category. This permission is highly restricted by Google Play policy; Phase 1 is intended for controlled sideload/internal research distribution unless a separate Play policy review approves it.

The final manifest explicitly removes unused Bluetooth, Wi-Fi identifier, coarse-location, beacon, package-deletion, and location-foreground-service entries brought in transitively by sensing dependencies.

## Export format and recovery

`.dwie` files begin with `DWIE1`, followed by a length-prefixed JSON cryptographic header and AES-256-GCM ciphertext. PBKDF2-HMAC-SHA256 derives a distinct key from the export password using a random salt and 310,000 iterations. The encrypted ZIP contains a manifest, SHA-256 checksums, grouped NDJSON event files, and analysis-friendly CSV tables.

Export is non-destructive. A failed export removes only its incomplete `.partial` file. If the application is interrupted, reopening it reconstructs enrollment, check-in completion, lab markers, notification intent, and sensing intent from the encrypted metadata and append-only events.

## Future CAWS/server integration

Keep Phase 1 local-first. When CAWS credentials become available, add an `UploadService` beside `StudyExportService`; upload only a successfully verified `.dwie` artifact, retain retry/audit state as append-only events, and do not give CAMS a raw measurement endpoint. This preserves the tested minimization boundary and avoids embedding long-lived server credentials in the application.

See [device-validation.md](docs/device-validation.md) for the completed checks and the physical-device validation matrix.
