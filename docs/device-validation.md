# DWIE Phase 1 device validation

Validation date: 23 September 2026

Application source commit: `f2b1b72` (DWIE Study `1.2.0+3`)

Sample data only: `DWIE-P001` / emulator fixtures

## Automated and build evidence

| Check | Result | Evidence |
|---|---|---|
| Dart formatting | Pass | `dart format --output=none --set-exit-if-changed` |
| Static analysis | Pass | `flutter analyze` reports no issues |
| Host behavior suite | Pass | 84 tests; includes the exact 15-day battery matrix, 1–7 EMA, PVT, Flanker, CBI-S, encryption, minimization, UI, authentication, readable reproducible export, reminders, prerequisite gating, startup, and restart recovery |
| Compact UI layout | Pass | 360×640 Today golden renders without framework/overflow exceptions |
| Android recovery integration | Pass | Enrollment, EMA state, and collection intent recovered after restart on the `small_phone` ARM64 emulator |
| Controller sensing lifecycle integration | Pass | Active collection resumed idempotently and stopped during disposal on the emulator |
| Signed universal release build | Pass | Package `org.dwie.research.dwie_cams_app`, version code `3`, version name `1.2.0` |
| APK signature | Pass | One 3072-bit RSA signer; APK Signature Scheme v2; certificate SHA-256 `49c12d9c0c565628a44452ff75d478052f5379f9275f4ae8af30fc01a07068ee` |
| APK SHA-256 | Pass | `6851ae2cbc6b02e28e303c04208c2ef02d58d06a4b0094e59c85348421cba7fc` |
| Signed upgrade install | Pass (emulator) | Installed 1.1.0+2, then installed 1.2.0+3 with `adb install -r`; Android retained the original first-install time and reported the newer update time |
| Cold and icon launch | Pass (emulator) | Android 16/API 36 `sdk gphone64 arm64`; force-stop plus launcher intent started `.MainActivity`, made it top-resumed, and left the process alive |
| Physical Android CAMS lifecycle | Not run | A real study phone was not attached; OEM background behavior and actual sensor output remain device-validation tasks |

The generated visual fixture is stored at `test/visual/goldens/participant_today_360x640.png`. Flutter’s test font renders glyph blocks in the golden; the test is used for layout geometry and overflow detection, not typography approval.

A direct screenshot from the signed release running on the Android emulator is stored at `docs/dwie-live-onboarding.png`.

## Physical study-device matrix

Run this matrix on every supported manufacturer/model before participant deployment. Do not infer OEM background reliability from the host suite or APK compilation.

| Area | Procedure | Expected | Status |
|---|---|---|---|
| Install/start | Install signed APK and open it | DWIE Study onboarding appears | Pending device |
| Enrollment | Use `DWIE-P001` and a lab date seven days ahead | Correct 15-day dates are shown | Pending device |
| Notification denial | Deny notification access | Setup continues and records a gap | Pending device |
| Activity access | Grant physical activity | Step events appear in encrypted repository/export | Pending device |
| Usage access | Grant special usage access | Export contains category/duration only; no package or label | Pending device |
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
| CBI-S schedule/draft | Test evenings on days 1, 4, 8, and 11 and leave mid-questionnaire | Day 8 contains only CBI-S; other scheduled batteries retain order; draft resumes | Pending device |
| Sensing failure isolation | Disable required access and reopen app | Assessments remain available; Status shows safe setup/retry guidance | Pending device |
| Lab markers | On Day 0 start, end, and attempt repeats | Ordered single-use markers only | Pending device |
| Accessibility | TalkBack plus 1.5× font size | Logical labels/order; no clipped actions | Pending device |
| PIN lockout | Enter five incorrect PINs | Five-minute lockout | Pending device |
| Export | Export, share, verify correct/wrong passwords | Checksums pass; wrong password rejected; all EMA/PVT/Flanker/CBI-S/attempt CSV files open in a spreadsheet tool | Pending device |
| Archive/reset | Confirm ID and PIN | Encrypted archive preserved; onboarding returns | Pending device |
| Storage pressure | Test with low disk space | Error is visible; existing encrypted data remains intact | Pending device |

Device-only command once an emulator/device is available:

```bash
flutter test integration_test/cams_lifecycle_test.dart -d <android-device-id>
```

Record Android version, device manufacturer/model, app build hash, each granted/denied permission, background duration, and any OEM-specific battery settings alongside the result.
