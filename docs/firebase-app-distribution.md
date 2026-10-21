# Signed Android releases with Firebase App Distribution

This project distributes private Phase 1 Android builds as a universal,
production-signed APK. The signing identity must remain stable across every
release. Android accepts an update only when its package ID and signing key
match the installed application.

## One-time release signing setup

1. Create the secure folder outside the repository:

   ```bash
   mkdir -p ~/Desktop/DWIE/secure
   chmod 700 ~/Desktop/DWIE/secure
   ```

2. Generate the permanent key interactively. Do not paste its password into
   chat, an issue, a commit, or shell history:

   ```bash
   keytool -genkeypair -v \
     -keystore ~/Desktop/DWIE/secure/dwie-release.jks \
     -storetype PKCS12 \
     -keyalg RSA \
     -keysize 3072 \
     -validity 10000 \
     -alias dwie-release
   ```

3. Back up `dwie-release.jks` and its password in approved institutional
   storage. Losing either prevents future updates to existing installations.
4. Copy the safe template and replace both password placeholders locally:

   ```bash
   cp android/key.properties.example android/key.properties
   chmod 600 android/key.properties
   ```

Both the keystore and `android/key.properties` are excluded from Git. Confirm
before committing:

```bash
git status --ignored --short android/key.properties
```

## Build and inspect a release

```bash
DWIE_SYNC_MODE=status-only \
DWIE_SYNC_ENDPOINT=https://dwie-research-dashboard.vercel.app \
scripts/build_android_release.sh
```

Both variables are mandatory for a signed release; the script rejects missing
or non-HTTPS configuration before building. This is a status-only build: it
does not upload study answers, sensing records, or encrypted archives.

The script checks formatting, analysis, and tests, then removes Flutter's
dev-only `integration_test` reference from its ignored generated Android
registrant before invoking the release build. Flutter 3.48 excludes that
plugin from the release classpath. Do not add the test plugin to production
dependencies or manually edit the generated file; the script handles it.

The universal APK is written to:

```text
build/app/outputs/flutter-apk/app-release.apk
```

The build also writes `app-release.apk.provenance.json`, checking the compiled
sensing v2 markers, production certificate, version, and source hashes captured
before the build. Distribution rejects missing or stale provenance. Keep the
APK and its receipt together.

Before a participant release, verify its signature, package and version with
the Android SDK tools:

```bash
apksigner verify --verbose --print-certs \
  build/app/outputs/flutter-apk/app-release.apk
aapt dump badging build/app/outputs/flutter-apk/app-release.apk
```

For this release, the package must be `org.dwie.research.dwie_cams_app`, the
candidate version must be `1.3.9` (code `15`), and the label must be `DWIE Study`.
This candidate sends minimized status only and requires the current device and
operational release gates before participant distribution.

The locally verified Phase 1 certificate SHA-256 fingerprint is
`49:C1:2D:9C:0C:56:56:28:A4:44:52:FF:75:D4:78:05:2F:53:79:F9:27:5F:4A:E8:AF:30:FC:01:A0:70:68:EE`.
Confirm this fingerprint for every participant build.

## One-time Firebase setup

1. Create or select the institutional Firebase project.
2. Register an Android app with package ID
   `org.dwie.research.dwie_cams_app`.
3. Enable App Distribution and create a private tester group, for example
   **phase1-participants**, noting its group alias.
4. Install the Firebase CLI and sign in with the authorized research account:

   ```bash
   firebase login
   firebase projects:list
   ```

No Firebase SDK or server credential is required inside this offline-first
app merely to distribute an APK.

## Publish a participant build

Write non-sensitive release notes to the ignored `release-notes.txt`, then:

```bash
export FIREBASE_APP_ID='1:1234567890:android:replace-with-real-id'
export FIREBASE_TESTER_GROUP='phase1-participants'
scripts/distribute_firebase.sh
```

The App ID is available under Firebase **Project settings → General → Your
apps**. Use the tester group alias, not its display name. The script validates
all inputs before contacting Firebase and never prints signing secrets.

## Participant installation and updates

1. Add only the participant's approved email address to the tester group.
2. The participant opens Firebase's invitation on the Android phone, signs in
   with the invited Google account, accepts the invitation, and downloads the
   signed build.
3. The participant launches **DWIE Study** from the phone's app icon. They
   should not reopen the downloaded APK file each time.
4. For a new study build, increment the version in `pubspec.yaml`, sign with
   the same permanent keystore, and distribute it to the same group. Android
   then offers an update rather than a separate or incompatible installation.
5. The participant opens the installed app from the **DWIE Study** icon. The
   Firebase download page is used only to install an offered update, not to
   start each daily task session.

If a debug-signed app is already installed, first export any required study
data. The debug copy must then be uninstalled before the first production-
signed installation because Android will not update across signing identities.

Before publishing an update, install it with `adb install -r` on a validation
phone that already contains the previous production-signed version. Confirm
that enrollment, encrypted records, drafts, and completed tasks remain present.
Never lower or reuse a version code for a different APK.

## Release record

For each release, record the version, build date, Git commit, signing
certificate SHA-256 fingerprint, Firebase release link, tester group, and the
physical-device validation results. Do not record signing passwords or
participant data in GitHub.
