# DWIE Phase 1 device validation

Validation date: 14 September 2026

Application source commit: `ad90427`

Sample data only: `DWIE-P001` / emulator fixtures

## Automated and build evidence

| Check | Result | Evidence |
|---|---|---|
| Dart formatting | Pass | `dart format --output=none --set-exit-if-changed` |
| Static analysis | Pass | `flutter analyze` reports no issues |
| Host behavior suite | Pass | 53 tests; includes schedule, encryption, engine, minimization, UI, auth, readable export, reminders, startup, restart recovery, and visual layout |
| Compact UI layout | Pass | 360×640 Today golden renders without framework/overflow exceptions |
| Android recovery integration | Pass | Enrollment, EMA state, and collection intent recovered after restart on the `small_phone` ARM64 emulator |
| Controller sensing lifecycle integration | Pass | Active collection resumed idempotently and stopped during disposal on the emulator |
| Signed universal release build | Pass | `DWIE-Study-1.1.0-build-2.apk`, package `org.dwie.research.dwie_cams_app`, version code `2`, version name `1.1.0` |
| APK signature | Pass | One 3072-bit RSA signer; APK Signature Scheme v2; certificate SHA-256 `49c12d9c0c565628a44452ff75d478052f5379f9275f4ae8af30fc01a07068ee` |
| APK SHA-256 | Pass | `622d606f74315bf6fe2e4c5500f3f880cd9d6ef624c4eb36532041a1a7bf421e` |
| Release install and launch | Pass | Exact signed artifact installed, process remained alive, `MainActivity` was top-resumed, and onboarding was visually inspected |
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
| Lab markers | On Day 0 start, end, and attempt repeats | Ordered single-use markers only | Pending device |
| Accessibility | TalkBack plus 1.5× font size | Logical labels/order; no clipped actions | Pending device |
| PIN lockout | Enter five incorrect PINs | Five-minute lockout | Pending device |
| Export | Export, share, verify correct/wrong passwords | Checksums pass; wrong password rejected | Pending device |
| Archive/reset | Confirm ID and PIN | Encrypted archive preserved; onboarding returns | Pending device |
| Storage pressure | Test with low disk space | Error is visible; existing encrypted data remains intact | Pending device |

Device-only command once an emulator/device is available:

```bash
flutter test integration_test/cams_lifecycle_test.dart -d <android-device-id>
```

Record Android version, device manufacturer/model, app build hash, each granted/denied permission, background duration, and any OEM-specific battery settings alongside the result.
