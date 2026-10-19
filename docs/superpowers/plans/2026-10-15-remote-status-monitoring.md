# DWIE Remote Status Monitoring Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let authorized researchers see pseudonymous, daily task-completion and collection-health status for new Android participants, without uploading answers or raw sensing events.

**Architecture:** Add a separate TypeScript research-platform repository with a small HTTPS API, PostgreSQL metadata, OIDC researcher login, and a two-view dashboard. The existing Flutter app projects a minimized status from its encrypted local repository, pairs once, and sends it through a durable retry queue; the phone remains the source of truth. Final encrypted data transfer is a separate follow-on plan.

**Tech Stack:** Flutter/Dart and Android WorkManager via `workmanager`; Node 22, TypeScript, Fastify, PostgreSQL, React/Vite, Vitest, Playwright, Docker Compose for synthetic local development.

**Spec:** `docs/superpowers/specs/2026-10-15-remote-study-monitoring-design.md`

## Global Constraints

- New participants only; no pilot-record migration. Keep the existing seven baseline days, lab day 8, seven follow-up days, instrument versions, and local export format unchanged.
- Production sync stays disabled until institution-approved host/region, consent, retention/deletion, identity provider, and operational owner are recorded. Synthetic data only before then.
- Status never contains questionnaire answers/scores, PVT-B/Flanker trials/results, raw sensing events, app identities, or network identifiers.
- The participant app contains no researcher credentials and needs only Internet access, not a new sensing or broad-storage permission.
- Preserve unrelated dirty files in `dwie_cams_app`; create an isolated `codex/` worktree for app implementation and a separate `dwie-research-platform` repository for the service.
- Keep the first dashboard to participants list and one participant detail/checklist; no predictive scores, live answers, charts, or messaging.
- Commit app work as `manuc18 <manu.vahan21@gmail.com>`; do not push or deploy until the approved execution/release workflow says to.

## Review Focus

1. A reused or expired pairing code must not bind a second phone (Task 2 test).
2. A different deployment's token or a revoked token must not read or write another participant (Task 2 test).
3. Duplicate, reordered, or future-dated status must not regress the dashboard or be mistaken for server contact time (Task 3 test).
4. Phone offline, process death, or reboot must retain the latest status for retry (Task 5 test).
5. A phone that has not checked in must show **last seen**, not fabricated missed tasks (Task 6 test).

---

## File map and contract

`dwie-research-platform` is created as a sibling of `dwie_cams_app`, not nested inside it. `apps/api/src/contracts/status.ts` owns the only wire schema: `StatusV1` has `schema_version: 1`, `participant_id`, `deployment_id`, `protocol_version`, `app_version`, `revision` (positive integer), `source_at` (ISO timestamp), `phase`, `study_day` (`null` before/after the study, otherwise 1–15), `tasks` (only `{day, period, kind, state}`), `collection_state`, and `permission_health` (only the four existing `PermissionKind` values mapped to their three `PermissionState` values). Task `period` is `morning|evening|lab`; `kind` is `ema|pvt|flanker|cbi_s|pss10_pre|vas_f_pre|vas_f_post|lab_session`; `state` is `not_yet_due|due|completed|missed`. Day 8 permits lab tasks and evening CBI-S but not EMA/PVT. The service adds `received_at`; the phone cannot set it. A matching Dart DTO lives in `lib/sync/status_v1.dart`. Reject extra JSON properties. The phone alone marks a task missed after its local window closes; the server does not infer this from silence.

`apps/api/src/auth/` owns OIDC researcher sessions and allowlisted roles; `apps/api/src/enrollment/` owns records, pairing, device token hashes, and revocation; `apps/api/src/status/` owns ingest and projection; `apps/api/src/dashboard/` owns read-only queries. `apps/web/src/` owns the two dashboard views. In Flutter, `lib/sync/` owns status projection, queue, HTTP client, and worker; existing `lib/app/` wires it into lifecycle, and `lib/ui/` contains enrollment/progress UI. Each module keeps one responsibility.

### Task 1: Contract and synthetic platform harness

**Files:** Create `dwie-research-platform/apps/api/src/contracts/status.ts`, `apps/api/test/contracts/status.test.ts`, `apps/api/src/server.ts`, `apps/api/package.json`, `apps/web/package.json`, `docker-compose.yml`, `README.md`.

**Interfaces:** Produce `StatusV1`, `parseStatusV1(input: unknown): StatusV1`, and `createServer(deps: ApiDependencies): FastifyInstance`; Task 3 consumes the parser. Use exact snake-case wire keys matching the spec's field names; local TypeScript names may be camel case only inside the parser.

- [ ] **Step 1: Write failing contract tests** in `status.test.ts`: `parseStatusV1(validStatus)` accepts only allowed fields; `parseStatusV1({...validStatus, ema_score: 5})` and `study_day: 16` fail; day 8 accepts lab assessments/evening CBI-S but rejects EMA/PVT.
- [ ] **Step 2: Run** `npm --prefix apps/api test -- status.test.ts`; expect failure because the parser is absent.
- [ ] **Step 3: Implement** `parseStatusV1(input: unknown): StatusV1` and the minimal Fastify/PostgreSQL/React workspace with a synthetic-only local configuration; pin Node 22 and document one-command local startup.
- [ ] **Step 4: Run** the contract test and `npm --prefix apps/api run typecheck`; expect both to pass.
- [ ] **Step 5: Commit** this self-contained platform baseline.

### Task 2: Researcher identity and supervised pairing

**Files:** Create `dwie-research-platform/apps/api/src/auth/oidc.ts`, `apps/api/src/enrollment/routes.ts`, `apps/api/src/enrollment/store.ts`, `apps/api/migrations/001_enrollment.sql`, `apps/api/test/enrollment/pairing.test.ts`, `apps/web/src/pages/EnrollmentPage.tsx`.

**Interfaces:** Produce `POST /v1/enrollments` and `POST /v1/enrollments/:id/pairing-codes` for authenticated researchers, `POST /v1/pairings` for a phone, and `requireDeploymentToken(request, deploymentId): Promise<DeploymentIdentity>` for later write routes. Pairing returns a 256-bit random bearer token once; store its hash, not plaintext. Use a single-use 10-minute code, a researcher allowlist, OIDC authorization-code+PKCE, HttpOnly/Secure/SameSite cookies, and server-side authorization. Require MFA at the institution IdP; fail production startup if this is not configured.

- [ ] **Step 1: Write failing integration tests**: unnamed/unauthorized researcher cannot create an enrollment; a valid code binds exactly one matching deployment; reuse after first bind, expiry after 10 minutes, foreign deployment, and a revoked token all fail.
- [ ] **Step 2: Run** `npm --prefix apps/api test -- pairing.test.ts`; expect failure because routes/storage do not exist.
- [ ] **Step 3: Implement** the named routes, token-hash storage, revocation, audit entries, and the minimal enrollment/pairing UI; never put names or contact details in the record.
- [ ] **Step 4: Run** pairing tests and API typecheck; expect pass.
- [ ] **Step 5: Commit** identity and pairing.

### Task 3: Idempotent status ingest and read model

**Files:** Create `dwie-research-platform/apps/api/src/status/routes.ts`, `apps/api/src/status/store.ts`, `apps/api/src/dashboard/routes.ts`, `apps/api/migrations/002_status.sql`, `apps/api/test/status/ingest.test.ts`.

**Interfaces:** Produce `PUT /v1/deployments/:deploymentId/status` accepting `StatusV1` under the deployment token, returning `{acknowledged_revision, received_at}`; `GET /v1/participants` and `GET /v1/participants/:id` require researcher role. Higher revisions replace lower; an identical retry at the same revision gets the same acknowledgment, a conflicting payload gets `409`; server stamps `received_at` independently of `source_at` and rejects source times over 24 hours in the future.

- [ ] **Step 1: Write failing route tests**: status with answers/unknown fields or another deployment ID is rejected; duplicate is idempotent; lower revision is ignored; same revision/different bytes is `409`; `source_at` over 24 hours ahead is rejected and smaller skew cannot alter `received_at`.
- [ ] **Step 2: Run** `npm --prefix apps/api test -- ingest.test.ts`; expect failure before routes exist.
- [ ] **Step 3: Implement** the two write/read stores and routes with transactions, strict request-size limits, indexes, and researcher-only read authorization; return a server-derived `lastSeenAt`.
- [ ] **Step 4: Run** ingest tests and API typecheck; expect pass.
- [ ] **Step 5: Commit** status API.

### Task 4: Flutter status projection and pairing state

**Files:** Create `dwie_cams_app/lib/sync/status_v1.dart`, `lib/sync/status_projector.dart`, `lib/sync/pairing_store.dart`, `test/sync/status_projector_test.dart`, `test/sync/pairing_store_test.dart`; modify `lib/app/app_runtime.dart` and `lib/ui/researcher/researcher_screen.dart` only for supervised pairing setup.

**Interfaces:** Produce `StatusV1 projectStatus(RepositorySnapshot snapshot, DateTime now, CollectionHealth health, Map<PermissionKind, PermissionState> permissions, int revision)` and `Future<PairingState?> PairingStore.load()` / `save(PairingState state)` / `clear()`. Pairing state stores endpoint, deployment ID, and opaque token in Android secure storage, never in study events or exports. `StatusV1.toJson()` emits the exact snake-case wire contract from Task 1.

- [ ] **Step 1: Write failing Dart tests**: day 1/8/15 plans exactly match `StudyTaskSchedule`; task state is derived from completion/missed events, not answer payloads; JSON has no raw score/trial/sensor keys; pre-study and complete have `studyDay == null`; pairing survives store recreation.
- [ ] **Step 2: Run** `flutter test test/sync/status_projector_test.dart test/sync/pairing_store_test.dart`; expect failure before classes exist.
- [ ] **Step 3: Implement** the DTO/projector and secure pairing store; add only a researcher-supervised code entry and clear revocation/error copy, without changing existing enrollment IDs or local PIN behavior.
- [ ] **Step 4: Run** those tests and `flutter analyze`; expect pass.
- [ ] **Step 5: Commit** app projection and pairing UI.

### Task 5: Durable Android transfer and retry

**Files:** Create `dwie_cams_app/lib/sync/status_outbox.dart`, `lib/sync/status_client.dart`, `lib/sync/status_sync_coordinator.dart`, `lib/sync/status_worker.dart`, `test/sync/status_sync_test.dart`; modify `lib/storage/encrypted_sqlite_repository.dart`, `lib/app/app_controller.dart`, `lib/main.dart`, `pubspec.yaml`, and Android manifest/build files only as required by `workmanager`.

**Interfaces:** Produce `Future<void> StatusSyncCoordinator.refreshAndQueue()`, `Future<SyncResult> flushPending()`, and `Future<void> registerDailyStatusWork()`. Use one durable latest-status row per deployment plus monotonically increasing revision in SQLite; acknowledge only after matching server response. WorkManager's top-level callback creates a minimal headless sync runtime, not the sensing service.

- [ ] **Step 1: Write failing tests**: offline request leaves row pending; retry after process recreation sends the same revision; two updates coalesce to the latest status without lowering revision; matching acknowledgment clears it; app reset cannot erase an unacknowledged deployment row.
- [ ] **Step 2: Run** `flutter test test/sync/status_sync_test.dart`; expect failure before queue/coordinator exist.
- [ ] **Step 3: Implement** queue migration, HTTPS client with deployment token, foreground refresh after relevant task/health changes and app resume, network-constrained WorkManager daily retry with backoff, and a reset guard. Do not start sensing from the worker.
- [ ] **Step 4: Run** sync tests, `flutter analyze`, and an Android debug build; then validate offline/reboot retry on one emulator. Expect queued status to survive.
- [ ] **Step 5: Commit** durable status transport.

### Task 6: Minimal dashboard and participant progress

**Files:** Create `dwie-research-platform/apps/web/src/pages/ParticipantsPage.tsx`, `apps/web/src/pages/ParticipantPage.tsx`, `apps/web/test/monitoring.spec.ts`; modify `dwie_cams_app/lib/ui/participant/study_status_screen.dart` and add `test/ui/study_status_sync_test.dart`.

**Interfaces:** Dashboard consumes Task 3's researcher read endpoints. Show participant ID, day, morning/evening checklist, health, `lastSeenAt`, and upload state `not_enabled` until the archive plan lands. Participant view consumes local schedule/status only and shows neutral completion plus sync state.

- [ ] **Step 1: Write failing UI tests**: all 15 days render, overdue-but-unreported stays **last seen** rather than **missed**, 48-hour no-contact and explicit permission failure show **needs attention**, and participant screen never displays instrument scores.
- [ ] **Step 2: Run** `npm --prefix apps/web run test:e2e -- monitoring.spec.ts` and `flutter test test/ui/study_status_sync_test.dart`; expect failure before UI exists.
- [ ] **Step 3: Implement** the two web views and small participant progress/sync treatment; derive attention from server contact/explicit health, never from inferred health scores.
- [ ] **Step 4: Run** both UI suites, API tests, Flutter tests, and typechecks; expect pass.
- [ ] **Step 5: Commit** the monitoring interface.

### Task 7: Synthetic rehearsal and release gate

**Files:** Create `dwie-research-platform/apps/api/test/e2e/synthetic_study.test.ts`, `dwie-research-platform/docs/operations.md`; modify `dwie_cams_app/README.md`, `test/app/app_controller_startup_test.dart` only where required.

**Interfaces:** No new production API. Document approved production variables, consent/retention checklist, token revocation, status interpretation, backups, and synthetic onboarding; leave production endpoint unset in participant builds until gate is signed.

- [ ] **Step 1: Write failing end-to-end test** for synthetic pairing, day-1/8/15 status, duplicate and out-of-order update, revocation, and researcher-only read; add app startup test proving no configured endpoint makes no remote request.
- [ ] **Step 2: Run** the named API/app tests; expect failure on missing gate/startup behavior.
- [ ] **Step 3: Add** production-configuration guard and operator docs; avoid real participant data in fixtures and logs.
- [ ] **Step 4: Run** all API/web/Flutter tests, static analysis, Android debug build, and manual Samsung/non-Samsung status smoke checks; record actual outputs. Do not claim device checks passed unless performed.
- [ ] **Step 5: Commit** the rehearsed monitoring milestone; do not turn on real upload without institutional sign-off.
