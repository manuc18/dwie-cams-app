# DWIE Study 1.3.4+8 — release validation

Validation date: 29 September 2026. Study protocol 1.4; data schema 4; Flanker instrument `dwie-arrow-matching-v3` and generator `flanker-sequence-v4`.

## Completed checks

| Check | Result |
|---|---|
| Formatting and static analysis | Pass; no analyzer issues |
| Full tracked host test suite | Pass; 142 tests |
| Flanker balance and reproducibility | Pass across 100 seeds and 225-trial sequences; each complete four-trial group contains all four congruency-by-target-direction combinations, with no run longer than three |
| Flanker UI/timing tests | Pass; static simultaneous arrows, 800 ms fixation and 1,500 ms response deadline, late-tap omission, three-minute stop during fixation/in-flight row, and continuation beyond 80 trials if time remains |
| Android debug APK | Pass |
| Signed universal release APK | Pass; `build/app/outputs/flutter-apk/DWIE-Study-1.3.4+8.apk` |
| Package/version | `org.dwie.research.dwie_cams_app`, version name `1.3.4`, version code `8` |
| APK signature | Pass; APK Signature Scheme v2, one 3072-bit RSA signer; certificate SHA-256 `49c12d9c0c565628a44452ff75d478052f5379f9275f4ae8af30fc01a07068ee`, matching the previous signed release |
| APK SHA-256 | `dc6111f780515318c19046d99ba1440165b7a0547a42e0bf2af5382825dc8898` |

The named APK is a local, ignored build artifact, not a Git-tracked download. Firebase App Distribution still requires the study's Firebase App ID and an authorized research account; building the APK does not publish it.

## Before participant deployment

- Install version 1.3.4+8 **over** the previous signed release on a test phone. Confirm the app opens from its icon and retained encrypted study records still appear; do not uninstall or clear storage for this check.
- On a Samsung and a non-Samsung study phone, verify the landscape Flanker instruction/practice/readiness gates, static equal-sized arrows, centred `+`, LEFT/RIGHT controls, and smooth progress through the full scored block.
- Measure actual display-onset and touch-response timing on representative devices. Flutter timer and monotonic timestamps are software measurements, not photodiode-validated display times. Record model, OS, refresh rate, display scale, and test conditions.
- Export a completed session and confirm the instrument/generator versions, seed, actual trial and condition counts, onset timestamps, response latencies, omissions, and scored elapsed duration. A timed stop may leave a partial four-trial group, so completed counts need not be exactly 50:50.
- Complete the [broader physical-device validation matrix](device-validation.md) for sensing, background behavior, recovery, EMA, PVT-B, CBI-S, lab flow, and export; its Flanker timing row describes the **previous** 1.3.3 release and must be replaced by the parameters in [1.3.4 task methods](task-methods-1.3.4.md).

These physical checks are pending; the host tests and APK build alone do not establish phone-level timing accuracy or suitability for participant deployment.
