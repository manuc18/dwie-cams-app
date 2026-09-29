# DWIE Phase 1 device validation

Validation target: 29 September 2026

Application release: DWIE Study `1.3.3+7`, protocol `1.3`, schema `4`

Sample data only: `DWIE-P001` / emulator fixtures

## Automated and build evidence

| Check | Result | Evidence |
|---|---|---|
| Dart formatting | Pass | `dart format --output=none --set-exit-if-changed` |
| Static analysis | Pass | `flutter analyze` reports no issues |
| Host behavior suite | Pass | 139 tests; includes real slider gestures and accessibility actions, compact layouts, PVT-B/Flanker instruction and scored-task gates, balanced Flanker sequence generation, fixation intervals, nine-page CBI-S navigation, the 15-day matrix, lab flow, encrypted schema-4 export, sensing derivation, migration, startup, and recovery |
| Complete participant protocol scenario | Pass (host) | Enrollment with degraded permissions, interrupted-task recovery, regular/CBI-S/Flanker batteries, laboratory flow, and authenticated export all passed |
| Android-directed participant protocol scenario | Not run | `flutter test integration_test/participant_protocol_test.dart` requires a connected Android device; none was available on 27 September 2026 |
| Compact UI layout | Pass | 360×640 at 1.3× text scaling covers PVT-B instructions/task controls, three-question CBI-S scrolling/fixed navigation, and lab questionnaires without framework/overflow exceptions |
| Android debug build | Pass | `build/app/outputs/flutter-apk/app-debug.apk` built successfully |
| Android recovery integration | Prior emulator evidence | Enrollment, EMA state, and collection intent recovered after restart on the `small_phone` ARM64 emulator; rerun is pending for this release |
| Controller sensing lifecycle integration | Prior emulator evidence | Active collection resumed idempotently and stopped during disposal on the emulator; rerun is pending for this release |
| Participant/preview separation | Pass | `lib/main.dart` has no preview-screen dependency; no preview asset or integration-test plugin is packaged in the release APK |
| Signed universal release build | Pass | Package `org.dwie.research.dwie_cams_app`, version code `7`, version name `1.3.3`; 60,251,775-byte universal APK |
| APK signature | Pass | One 3072-bit RSA signer; APK Signature Scheme v2; certificate SHA-256 `49c12d9c0c565628a44452ff75d478052f5379f9275f4ae8af30fc01a07068ee` |
| APK SHA-256 | Pass | `0d8f73770d2082198a83cba2b3fb15dda5910cc80f4827aea06fb9d98308abb7` |
| Signed upgrade install | Pending physical validation | Install 1.3.3+7 over the prior production-signed build and verify all encrypted records remain |
| Cold and icon launch | Prior emulator evidence | Android 16/API 36 `sdk gphone64 arm64`; rerun is pending for this release |
| Physical Android CAMS lifecycle | Not run | A real study phone was not attached; OEM background behavior and actual sensor output remain device-validation tasks |

The generated visual fixture is stored at `test/visual/goldens/participant_today_360x640.png`. Flutter’s test font renders glyph blocks in the golden; the test is used for layout geometry and overflow detection, not typography approval.

A prior emulator screenshot is stored at `docs/dwie-live-onboarding.png`; it is a visual reference, not device evidence for 1.3.3+7.

## Physical study-device matrix

Run this matrix on every supported manufacturer/model before participant deployment. Do not infer OEM background reliability from the host suite or APK compilation.

| Area | Procedure | Expected | Status |
|---|---|---|---|
| Install/start | Install signed APK and open it | DWIE Study onboarding appears | Pending device |
| Enrollment | Use `DWIE-P001` and a lab date seven days ahead | Correct 15-day dates are shown | Pending device |
| Notification denial | Deny notification access | Setup continues and records a gap | Pending device |
| Activity access | Grant physical activity | Step events appear in encrypted repository/export | Pending device |
| Usage access | Grant special usage access | Export contains category/duration only; no package or label | Pending device |
| Periodic app use | Keep the app foregrounded, then backgrounded, for at least 45 minutes | Multiple approximately 15-minute historic intervals are present without duplicate interval keys | Pending device |
| Battery optimization | Open OEM settings and exempt the app | Setup card reports allowed after resume | Pending device |
| Screen state | Lock, unlock, and turn screen off/on | Only normalized screen state events appear | Pending device |
| Battery | Connect/disconnect charger | Level and charging state appear | Pending device |
| Connectivity | Switch between mobile, Wi-Fi, and offline | Transport names only; no SSID/BSSID/IP | Pending device |
| Background heartbeat | Background app for at least 30 minutes | Persistent study notification and recent heartbeat | Pending device |
| Process restart | Force-stop/reopen during baseline | Enrollment and submitted EMA recover without duplicates | Pending device |
| Device reboot | Reboot, then open app once | State recovers and reminders are rebuilt | Pending device |
| EMA windows | Exercise morning/evening and an elapsed window | Open/closed/completed behavior matches protocol | Pending device |
| PVT interruption | Leave during practice and scored blocks | Attempt is marked aborted; task restarts from practice | Pending device |
| Flanker schedule/interruption | Test evenings on days 2, 5, 9, and 12 and leave mid-task | Fixed EMA → Flanker → PVT order; interrupted Flanker restarts | Pending device |
| CBI-S schedule/draft | Test evenings on days 1, 4, 8, and 11 and leave mid-questionnaire | Day 8 contains only CBI-S; three numbered items appear per page with fixed navigation; draft and review edits resume on the correct page | Pending device |
| Sensing failure isolation | Disable required access and reopen app | Assessments remain available; Status shows safe setup/retry guidance | Pending device |
| Lab gate | On Day 0 try wrong/correct researcher PIN and background the questionnaire | Correct PIN opens only the current lab stage; backgrounding relocks without losing the draft | Pending device |
| Lab questionnaires | Complete pre PSS-10, pre VAS-F, experiment, and post VAS-F | No post PSS appears; all 10/18/18 items and pre/post scores export with one lab session ID | Pending device |
| PVT-B display/timing | Run on the intended study phone | Instructions precede attempt creation; separate black panel with 4 px dark-red outline/yellow counter and 96–120 px square teal button; task group 24 dp above centre; practice-complete gate before scored timer; 0–3 s delay, 30 s timeout, 355 ms lapse rule | Pending device |
| Flanker display/timing | Run landscape on the intended study phone | Landscape-ready and practice-complete gates before scored timer; centred `+` during 500 ms fixation/ITIs; five equal 48×48 navy arrow cells, 100 ms lead, 2,000 ms deadline, 25 congruent/25 incongruent scored trials | Pending device |
| Accessibility | TalkBack plus 1.5× font size | Logical labels/order; no clipped actions | Pending device |
| PIN lockout | Enter five incorrect PINs | Five-minute lockout | Pending device |
| Export | Export, share, verify correct/wrong passwords | Checksums pass; wrong password rejected; EMA/task/lab/raw sensing/derived sensing CSV files open in a spreadsheet tool | Pending device |
| No-sleep boundary | Inspect permissions, raw events, and export | No bedtime, alarm, Digital Wellbeing, inferred sleep, or sleep-quality sensing data exists | Pending device |
| Archive/reset | Confirm ID and PIN | Encrypted archive preserved; onboarding returns | Pending device |
| Storage pressure | Test with low disk space | Error is visible; existing encrypted data remains intact | Pending device |

Device-only command once an emulator/device is available:

```bash
flutter test integration_test/cams_lifecycle_test.dart -d <android-device-id>
flutter test integration_test/participant_protocol_test.dart -d <android-device-id>
```

Record Android version, device manufacturer/model, app build hash, each granted/denied permission, background duration, and any OEM-specific battery settings alongside the result.

Run the full matrix on at least one Samsung device and one non-Samsung Android device. Record manufacturer-specific background/battery menu paths; do not generalize a passing emulator or Pixel result to Samsung firmware.
