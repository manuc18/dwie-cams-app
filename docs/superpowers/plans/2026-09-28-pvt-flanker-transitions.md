# PVT-B and Flanker Transition Plan

## Goal

Make the DWIE Flanker condition mix exactly balanced, add explicit orientation and post-practice gates, and make the PVT-B scored block start only after participant confirmation while preserving all approved task timings.

## Constraints

- Keep Flanker fixation, lead, response deadline, feedback, trial count, and three-minute cap unchanged.
- Keep PVT-B practice duration, scored duration, random delay, response timeout, feedback, and scoring thresholds unchanged.
- Keep task previews debug-only.
- Preserve historical interpretability by versioning the changed Flanker generator and PVT layout metadata.
- Do not modify unrelated files from the main checkout.

## Task 1: Balance Flanker sequences

- Add failing generator tests for exact 25/25 congruent/incongruent scored trials and 5/5 practice trials.
- Preserve exact left/right balance, interval distribution, deterministic generation, and the maximum run length of three.
- Change the sequence generator and increment its exported generator version.

## Task 2: Add Flanker participant gates

- Add widget tests proving the landscape-orientation message appears before practice trials.
- Add widget tests proving the scored block cannot start automatically after practice.
- Add an explicit **Begin practice** gate after orientation and a **Start task** gate after practice.
- Start scored timing only after the participant presses **Start task**.

## Task 3: Add the PVT-B transition and reproducibility metadata

- Add widget tests proving practice completion shows a gate and scored timing waits for **Start task**.
- Move the complete task group upward by 24 logical pixels while preserving its responsive horizontal centring and internal gaps.
- Export a versioned, non-identifying presentation description with the completed PVT-B payload.
- Document the DWIE mobile adaptation without presenting its pixel geometry as part of the original PVT-B standard.

## Task 4: Release verification

- Bump the app to `1.3.3+7`.
- Run formatting, static analysis, all Flutter tests, debug build, signed release build, APK signature/package/version inspection, and checksum generation.
- Obtain a fresh whole-branch code review and fix important findings through RED→GREEN tests.

## Review focus

- A timer must never cross either transition gate.
- Practice responses must never enter scored results.
- Rotation must not create multiple attempts or duplicate timers.
- The 25/25 condition balance and 25/25 direction balance must both hold.
- Existing task preview controls must remain absent from release builds.
