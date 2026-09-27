# DWIE UI-Fix Release Implementation Plan

**Goal:** Ship Android release `1.3.1+5` with reliable questionnaire gestures, responsive cognitive-task UI, instruction gates, Flanker fixation cues, and a compact CBI-S flow while preserving protocol `1.3`, schema `4`, schedules, timing, scoring, and export formats.

## Task 1: Questionnaire slider interaction

**Files:**
- Modify: `lib/ui/common/discrete_response_slider.dart`
- Modify: `lib/ui/common/continuous_vas_slider.dart`
- Modify: `test/ui/ema_screen_test.dart`
- Modify: `test/ui/cbi_s_screen_test.dart`
- Modify: `test/ui/vas_f_screen_test.dart`
- Modify: `test/ui/visual_layout_test.dart`

1. Add failing gesture tests for tap, drag, drag-from-unselected, edge values, scrolling coexistence, compact screens, and 1.3x text scaling.
2. Run the focused tests and confirm failures reflect the current narrow/default slider behavior.
3. Implement a 64 px touch region, 8 px track, ticks, 28 px selected thumb, smooth drag preview, and discrete settling without a default response.
4. Apply equivalent 64 px touch and smooth edge-to-edge interaction to VAS-F while keeping the marker absent before interaction.
5. Run focused tests and commit.

## Task 2: PVT-B instruction gate and responsive layout

**Files:**
- Modify: `lib/ui/pvt_screen.dart`
- Modify: `test/ui/pvt_screen_test.dart`
- Modify: `test/ui/visual_layout_test.dart`

1. Add failing tests that no attempt/timer/orientation work starts before `Start practice`, and that the task uses the approved responsive visual treatment.
2. Implement the instruction gate and start initialization only after confirmation.
3. Center the task group, use a black stimulus panel with 4 px dark-red border and yellow digits, and size the teal square press control from 96–120 logical pixels.
4. Run focused tests and commit.

## Task 3: Flanker instruction gate and fixation cue

**Files:**
- Modify: `lib/ui/flanker_screen.dart`
- Modify: `test/ui/flanker_screen_test.dart`
- Modify: `test/ui/visual_layout_test.dart`

1. Add failing tests that no attempt begins before `Start practice` and a centered `+` appears initially and during existing inter-trial intervals.
2. Implement the gate and fixation display without changing any duration, trial count, scoring, or payload.
3. Run focused and protocol tests and commit.

## Task 4: CBI-S three-question paging

**Files:**
- Modify: `lib/ui/cbi_s_screen.dart`
- Modify: `test/ui/cbi_s_screen_test.dart`
- Modify: `test/ui/visual_layout_test.dart`

1. Add failing tests for all nine page ranges, question numbering, page category headings, the combined `Studies · Colleagues` heading, fixed bottom navigation, draft restoration, review routing, and the single-item final page.
2. Implement three items per page with persistent Back/Continue controls and `Review answers` on page nine.
3. Run focused tests and commit.

## Task 5: Release metadata, documentation, verification, and delivery

**Files:**
- Modify: `pubspec.yaml`
- Modify: `README.md`
- Modify: device validation evidence as appropriate

1. Update the app version to `1.3.1+5` and document the participant-facing UI changes and device validation requirement.
2. Run formatting checks, static analysis, all tracked Flutter tests, and an Android debug build.
3. Build the signed release APK, verify its signature and package/version metadata, and generate SHA-256.
4. Commit as `manuc18`, merge into `main` without touching unrelated local files, push GitHub, and copy the verified artifact to `Desktop/DWIE/releases/DWIE-Study-1.3.1+5.apk`.
