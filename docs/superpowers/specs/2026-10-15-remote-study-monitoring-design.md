# DWIE remote study monitoring and final archive transfer

Date: 2026-10-15

Status: approved by the study owner on 2026-10-15; implementation planning only

## Purpose and scope

The pilot is complete. The next DWIE cohort will enroll as new participants using an updated Android participant app. Researchers need to see whether the 15-day protocol is progressing without visiting each phone, and to receive the complete research dataset automatically after the study. Participants should see their own task and study-day progress, not fatigue, stress, burnout, or cognitive-performance scores during collection.

This is the first release of a larger research platform. It includes pseudonymous enrollment pairing, minimized status sync, an authenticated researcher web dashboard, automatic encrypted final-archive transfer, and a simple cross-platform archive viewer. It does **not** include live questionnaire answers or task results, predictive scores, participant feedback charts, researcher messaging, or a full analytics dashboard. Later result visualization is a separate design and release.

## Current system and design choice

`dwie_cams_app` is currently local-first. Its encrypted on-device event repository is the source of truth. Researchers can create a password-encrypted `.dwie` archive containing a manifest, versioned events, readable CSV tables, and a data dictionary, then use the bundled desktop reader. There is no remote data-upload service. Firebase App Distribution only distributes the APK; it is not the research-data backend.

The chosen approach is a small HTTPS service with a stable, provider-neutral contract. The service and web dashboard belong in a separate `dwie-research-platform` repository; the Flutter participant app remains in `dwie_cams_app`. Local development uses synthetic records. Production hosting and identity must be approved by the institution before real participant upload is enabled. This preserves the option of an institution-hosted deployment or an approved managed cloud without coupling the participant app to one vendor's database SDK.

## Boundaries and data flow

1. A named researcher signs into the web dashboard and creates a record containing a pseudonymous participant ID and expected lab/study dates. The existing protocol has seven baseline days, one lab day, and seven follow-up days; this design does not change that schedule. Names and contact details are not entered in the platform. Any mapping from study ID to a person remains in a separately controlled researcher register.
2. The dashboard issues a short-lived, single-use pairing code. During supervised enrollment the researcher enters it on the participant phone. The service binds that deployment to the record and issues a revocable, deployment-scoped upload credential stored in Android secure storage. The phone never holds a researcher credential. No camera permission is added.
3. The phone continues recording complete events in its encrypted local repository. A status projector uses the study schedule and local events to create a small status document. It contains participant/deployment identifiers, protocol/app versions, study day, due/completed/missed/not-yet-due flags for each scheduled task, collection-running and permission-health summaries, source timestamp, and a monotonic local revision. It contains no EMA answers, CBI-S/PSS/VAS-F scores, PVT-B/Flanker trials or results, raw screen/app-usage/step events, app identities, or network identifiers.
4. After task completion, when the app opens, and via a daily deferred job, the phone queues the latest status for authenticated HTTPS transfer. The service stores the latest valid revision and its server-received time. A stale phone is shown as **last seen**, not presumed to have missed tasks. Status remains queued until acknowledged.
5. After the final day-15 window closes and the local protocol records study completion, the app creates and verifies a final `.dwie` archive using the existing export implementation and the enrollment-configured passphrase. It queues the ciphertext for upload and keeps the on-device copy. The service stores it in private object storage and returns an acknowledgment identifying the deployment and SHA-256 digest. The service verifies the received bytes and size, not the encrypted contents. Repeated transfers of the same archive are idempotent. No local data is deleted automatically after acknowledgment.
6. If no network is available, an upload is interrupted, or Android delays background work, the queue retries later and also resumes when the app opens. The participant and researcher views distinguish **pending**, **received**, and **needs attention**. The latter means a reported permission/collection problem, no confirmed contact for 48 hours during the active protocol, or a final archive still unacknowledged 24 hours after the phone reports completion. These are operational flags, not inferred health outcomes. A researcher can use the existing local manual export as a recovery path. The dashboard cannot reach into an offline or uninstalled phone and cannot promise an exact upload time.

The Android implementation uses persistent background work with network constraints and backoff for deferred transfer, plus a foreground attempt when the app is active. This is separate from the sensing foreground service. The queue and acknowledgment are durable across app process restarts and device reboot. Sync requires ordinary Internet access but no new sensing or broad storage permissions.

## Archive access and keys

The `.dwie` archive format and instrument/event schemas remain unchanged. For the actual cohort, the researcher configures a distinct strong passphrase on each participant installation during enrollment; the existing secure passphrase store then permits automatic final export without a participant prompt or another researcher PIN. The researcher records each passphrase in an institution-approved password manager under the pseudonymous ID and shares access with the professor through that manager, not in the app, source repository, or backend. Loss of the passphrase means the encrypted archive cannot be opened; the enrollment checklist requires confirming its secure recovery before the device is handed over.

Authenticated researchers may download the ciphertext. The first-release dashboard also offers **Open data**: it downloads the archive into the browser, asks for its passphrase, decrypts and checks the manifest and per-file checksums locally, and shows the existing CSV tables with download controls. By design, the browser does not transmit the passphrase or decrypted data to the service, persist them in browser storage, or load third-party analytics/scripts on the viewer page; a strict content-security policy is applied. The browser view is a viewer, not a scoring or statistical-analysis engine. An offline desktop reader remains available as a fallback. The browser implementation must match the existing PBKDF2-HMAC-SHA256/AES-256-GCM `.dwie` format byte-for-byte and be verified against generated golden archives on Mac and Windows browsers.

## Researcher and participant interfaces

The researcher web dashboard has two simple views:

- **Participants:** pseudonymous ID, current study day, morning/evening task completion, collection-health indicator, last server contact, and final archive status. Filters are limited to status and study day.
- **Participant detail:** a 15-day task checklist, status timestamps, permission/collection-health summary, upload history, and the encrypted archive's **Open data** and **Download** actions when received.

The app shows the participant's study-day and task-completion progress and a small sync state. It does not display derived fatigue, stress, burnout, or cognitive-performance metrics. Existing local researcher PIN controls remain for supervised lab and manual-export functions; that PIN is not accepted as a remote-dashboard login. There are no automated participant messages or researcher-to-phone commands in this release.

## Access, governance, and deployment gate

Each researcher uses a separate account through an approved OpenID Connect identity provider with multi-factor authentication, rather than a new custom password database. Server-enforced role checks permit only authorized study researchers to list participants or retrieve archives. Phone credentials can write only their own deployment's status and final archive and cannot read other participants' records. Pairing codes expire after one use. Revocation and researcher archive-open/download activity are audited. API validation rejects unknown fields, impossible study-day values, stale revisions, oversized requests, and unauthorized deployments.

The production system is **not** enabled for actual participants until the study team has confirmed an institution-approved host and storage region, retention/deletion policy, researcher identity provider, participant consent wording for remote status and final-data transfer, and operational ownership/backups. These are release conditions, not choices the app makes for the institution. Development and demonstrations use synthetic data only. Production configuration and credentials stay outside GitHub and the APK; no long-lived server secret is embedded in the participant app.

## Failure and recovery behavior

- Status and archive transfer use stable idempotency keys. Server acknowledgment, not a successful HTTP attempt alone, marks an item delivered. Out-of-order status cannot roll a participant backward.
- Failed export creation, missing passphrase, insufficient storage, authentication failure, bad pairing, checksum mismatch, or repeated network failure leave local study data intact and show an actionable state. The dashboard distinguishes a phone that has not checked in from one that explicitly reported a missed task.
- A new export after a verified final upload is not silently substituted. A researcher-authorized recovery flow can upload an explicitly versioned replacement while preserving the old artifact and audit trail.
- Device loss/uninstall before a successful final upload cannot be recovered by the server. The participant-facing sync state and researcher **last seen** status make this visible early; manual export is possible only while local data remains accessible.

## Validation and release evidence

Use synthetic 15-day deployments for contract and end-to-end tests. Verify status minimization; schedule-derived flags; duplicate/out-of-order sync; offline, restart, reboot, and interrupted-upload retry; final file SHA-256 acknowledgment; no local deletion; pairing expiry/revocation; participant isolation; researcher authorization/audit; wrong-passphrase and tampered-file rejection; and browser opening of all CSV tables on macOS and Windows. Exercise both a Samsung and a non-Samsung Android device before enrolling the actual cohort. Regress the existing questionnaires, PVT-B, Flanker, sensing, and local manual export.

The release checklist explicitly records the institution's hosting/consent/retention sign-off and a successful synthetic end-to-end rehearsal. Without that sign-off, the upload feature is restricted to non-participant test deployments.

## Later release, outside this spec

After final archives are accessible, a separate design can add researcher charts and post-completion result summaries. It must define which scores are computed from which instrument versions, the handling of missing data and clock changes, and whether any participant-facing feedback is scientifically appropriate. Live answers during the 15-day collection period remain out of scope unless the study protocol and consent are deliberately changed.

## Technical references

- Android persistent work and retry: <https://developer.android.com/develop/background-work/background-tasks/persistent>
- Browser PBKDF2 and AES-GCM support: <https://developer.mozilla.org/en-US/docs/Web/API/SubtleCrypto>
- Firebase App Distribution's separate APK-delivery role: <https://firebase.google.com/docs/app-distribution/android/distribute-console>
