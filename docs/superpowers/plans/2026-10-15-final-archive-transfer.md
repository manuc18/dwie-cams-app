# DWIE Final Archive Transfer and Viewer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Automatically deliver the unchanged encrypted `.dwie` archive after the 15-day study, and let authorized researchers open its readable tables with a passphrase in a browser.

**Architecture:** Extend the status platform with private ciphertext storage and audited researcher access; add a durable final-export/upload coordinator to the local-first Android app. Browser decryption and ZIP/checksum verification occur entirely on the researcher's computer, with no passphrase or plaintext reaching the service. This plan depends on the remote-status-monitoring plan's identity, pairing, and deployment contracts.

**Tech Stack:** Existing Dart `StudyExportService`/`ExportPassphraseStore`, Flutter WorkManager queue, Fastify/PostgreSQL, S3-compatible private object storage (MinIO only for local synthetic tests), React/Vite, Web Crypto PBKDF2/AES-GCM, ZIP parser, Vitest/Playwright.

**Spec:** `docs/superpowers/specs/2026-10-15-remote-study-monitoring-design.md`

## Global Constraints

- Keep `.dwie` format, CSV names, protocol 1.4, schema 4, and questionnaire/task payloads unchanged; export only after day-15 window closes and `studyCompleted` exists.
- Use a distinct strong passphrase per participant, configured during supervised enrollment and recorded in an institution-approved password manager. Never send it to the backend, store it in GitHub, or ask for another researcher PIN.
- Backend stores ciphertext, digest, size, deployment link, and audit metadata only. Browser never stores passphrase/plaintext or loads third-party scripts/analytics on its viewer page.
- No automatic deletion of local records or prior archive after upload. Manual local export remains a recovery path. A missing/lost passphrase must surface as **needs attention**, not a silently empty archive.
- Keep production disabled until the same hosting/region, consent, retention, IdP/MFA, backup, and owner gate from the monitoring plan is signed. Synthetic data only beforehand.
- Preserve unrelated dirty files, use isolated app worktree, and commit as `manuc18 <manu.vahan21@gmail.com>`; no automatic push or deployment.

## Review Focus

1. Interrupted or duplicate archive upload must not leave a visible partial object or duplicate record (Task 1 test).
2. Wrong passphrase or altered ciphertext must never show partial decrypted tables (Task 3 test).
3. A lost passphrase or full device storage must leave local study data intact and report **needs attention** (Task 2 test).
4. Browser opening CSV with commas, quotes, non-ASCII text, or large files must preserve contents and avoid third-party calls (Task 3 test).
5. ArchiveAndReset or re-enrollment must not erase an unacknowledged final upload; replacement must preserve the previous archive and audit history (Tasks 2 and 4 tests).

---

## File map and contract

In `dwie-research-platform`, `apps/api/src/archive/` owns streaming upload/download, SHA-256 verification, object storage, and audit; `apps/web/src/viewer/` owns local `.dwie` parsing, decryption, integrity checks, and CSV viewing. In `dwie_cams_app`, `lib/sync/final_archive_*` owns export lifecycle and durable upload state; existing `StudyExportService` remains the single archive encoder. Extend the Task 3 monitoring read model with `archiveState: pending|received|needs_attention`, but never with parsed results.

Wire API: `PUT /v1/deployments/:deploymentId/archives/:sha256` accepts `application/octet-stream`, content length, and device bearer token; success returns `{deploymentId, sha256, size, receivedAt}` only after durable commit. `GET /v1/participants/:id/archives` and `GET /v1/participants/:id/archives/:sha256/download` require researcher session. A researcher-authorized replacement gets a new digest/version and audit event rather than overwriting bytes. Use a fixed configured maximum upload size; reject above-limit streams before storing them.

### Task 1: Private archive ingest and audited access

**Files:** Create `dwie-research-platform/apps/api/src/archive/routes.ts`, `apps/api/src/archive/store.ts`, `apps/api/src/archive/object_store.ts`, `apps/api/migrations/003_archives.sql`, `apps/api/test/archive/ingest.test.ts`; modify `docker-compose.yml` for local MinIO only.

**Interfaces:** Produce `putArchive(deployment: DeploymentIdentity, expectedSha256: string, stream: Readable, size: number): Promise<ArchiveReceipt>` and researcher-only `listArchives(participantId)` / `downloadArchive(participantId, sha256)`. `ArchiveReceipt` has `deploymentId`, `sha256`, `size`, `receivedAt`, and `version`.

- [ ] **Step 1: Write failing route tests**: correct bytes return matching receipt; wrong hash/oversize/missing device token/foreign deployment fail; interrupted stream leaves no published object; identical retry returns same receipt; ciphertext download requires researcher role and creates an audit row.
- [ ] **Step 2: Run** `npm --prefix apps/api test -- ingest.test.ts`; expect failure before archive routes exist.
- [ ] **Step 3: Implement** streamed SHA-256 validation into a private temporary object, atomic publish plus metadata transaction, idempotency, object-store IAM boundary, download authorization, and audit. Never parse/decrypt ciphertext server-side.
- [ ] **Step 4: Run** archive tests and API typecheck; expect pass.
- [ ] **Step 5: Commit** archive API and local synthetic object storage.

### Task 2: Local final export, immutable queue, and retry

**Files:** Create `dwie_cams_app/lib/sync/final_archive_coordinator.dart`, `lib/sync/final_archive_outbox.dart`, `lib/sync/final_archive_client.dart`, `test/sync/final_archive_coordinator_test.dart`; modify `lib/app/app_runtime.dart`, `lib/app/app_controller.dart`, `lib/main.dart`, `lib/ui/researcher/researcher_screen.dart`, and the status plan's `lib/sync/status_worker.dart`.

**Interfaces:** Produce `Future<FinalArchiveState> FinalArchiveCoordinator.prepareIfComplete()` and `Future<FinalArchiveState> uploadPending()`. `prepareIfComplete()` requires `EventType.studyCompleted`, a saved passphrase, and a matching paired deployment; it calls the existing `StudyExporter.createExport(snapshot, password: passphrase)` exactly once per archive version, verifies the result, then queues an immutable ciphertext copy and its SHA-256 digest. `uploadPending()` clears pending only on matching server receipt.

- [ ] **Step 1: Write failing Dart tests**: no export before completion; completed study creates one verified archive; missing passphrase/export failure/full storage keep records and queue recoverably; offline/restart/reboot retry same bytes and digest; acknowledgment does not delete local copy; `archiveAndReset()` refuses while upload unacknowledged.
- [ ] **Step 2: Run** `flutter test test/sync/final_archive_coordinator_test.dart`; expect failure before coordinator exists.
- [ ] **Step 3: Implement** lifecycle trigger after `completeIfDue()`, atomic immutable queue, HTTPS upload/retry with WorkManager and foreground resume, receipt verification, and reset guard. Do not alter manual-export format or clear the saved passphrase automatically.
- [ ] **Step 4: Run** coordinator tests, existing export tests, `flutter analyze`, and Android debug build; expect pass.
- [ ] **Step 5: Commit** local automatic archive transfer.

### Task 3: Browser-local passphrase viewer

**Files:** Create `dwie-research-platform/apps/web/src/viewer/dwie_reader.ts`, `apps/web/src/viewer/CsvTable.tsx`, `apps/web/src/pages/ArchivePage.tsx`, `apps/web/test/viewer.spec.ts`, `apps/web/test/fixtures/` with synthetic golden `.dwie`; modify `apps/api/src/server.ts` for strict viewer CSP.

**Interfaces:** Produce `openDwie(bytes: ArrayBuffer, passphrase: string): Promise<VerifiedArchive>` where `VerifiedArchive` contains validated manifest and named files. Match `DWIE1` magic, 4-byte big-endian header length, PBKDF2-HMAC-SHA256 with 310000 iterations, the header's SHA-256 `key_check`, AES-256-GCM nonce/MAC, ZIP, and manifest per-file SHA-256 checksums used by the Dart exporter. Show readable CSV tables and per-file downloads only after all integrity checks succeed.

- [ ] **Step 1: Write failing viewer tests** from an actual synthetic Dart-generated archive: correct passphrase lists all manifest files and renders CSV; wrong passphrase, malformed header, altered ciphertext, missing ZIP file, and checksum mismatch reveal no table; quoted/non-ASCII CSV parses correctly; large-file test uses bounded client memory policy and no network call carrying plaintext/passphrase.
- [ ] **Step 2: Run** `npm --prefix apps/web run test:e2e -- viewer.spec.ts`; expect failure before reader/page exist.
- [ ] **Step 3: Implement** local Web Crypto parser, ZIP/manifest validation, file-size guards, CSV view/download, passphrase prompt, non-persistent memory cleanup, strict CSP with no third-party scripts, and authenticated ciphertext fetch. Do not emit passphrase or plaintext to logs/telemetry.
- [ ] **Step 4: Run** viewer tests and typecheck; manually open the same fixture in current macOS and Windows browsers and record versions/results.
- [ ] **Step 5: Commit** local-decryption viewer.

### Task 4: Archive states, replacement, and end-to-end recovery

**Files:** Modify `dwie-research-platform/apps/api/src/archive/routes.ts`, `apps/api/src/dashboard/routes.ts`, `apps/web/src/pages/ParticipantPage.tsx`, `dwie_cams_app/lib/ui/participant/study_status_screen.dart`, `dwie_cams_app/README.md`; create `dwie-research-platform/apps/api/test/e2e/final_archive.test.ts` and `dwie-research-platform/docs/archive-operations.md`.

**Interfaces:** Add researcher-authorized `POST /v1/participants/:id/archives/replacement-authorizations` (one-use, short-lived) and versioned replacement upload; keep all prior ciphertext immutable. Dashboard shows **pending**, **received**, or **needs attention** (24 hours after phone reports completion without receipt); participant sees neutral upload state, not score summaries.

- [ ] **Step 1: Write failing end-to-end tests**: synthetic study completion leads to one received archive; no receipt shows pending then attention after 24 hours; replacement requires researcher authorization and retains original artifact/audit; status and archive from different deployments cannot be mixed.
- [ ] **Step 2: Run** `npm --prefix apps/api test -- final_archive.test.ts` and relevant Flutter widget tests; expect failure before state/replacement UI exists.
- [ ] **Step 3: Implement** versioned replacement flow, states, download/open actions, participant copy, operator recovery instructions, and retention-policy hooks without deleting data.
- [ ] **Step 4: Run** full API/web/Flutter tests, static analysis, signed Android build/signature/digest checks, synthetic complete-study rehearsal, and manual Samsung/non-Samsung checks; record actual evidence and do not claim unperformed checks.
- [ ] **Step 5: Commit** the final-transfer milestone; keep real-participant upload disabled until the governance gate is explicitly signed.
