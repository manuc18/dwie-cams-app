# DWIE background lifecycle patch

Vendored flutter_background 1.3.1, original MIT license retained.

- Keep the foreground service and wake lock when the UI task is removed.
- Repeated starts reuse the existing wake lock. Disabled Wi-Fi locks are not acquired; cleanup releases an acquired Wi-Fi lock even if configuration changes.
- Keep the application-context permission helper when the Activity detaches.
- Explicit shutdown uses stopService, avoiding a fresh foreground-service start.
- The base service stays START_NOT_STICKY. The optional application metadata key `de.julianassmann.flutter_background.serviceClass` selects a host subclass for both start and stop; DWIE uses its consent-gated DwieRecoveryService. This subclass promotes to foreground before restoring the process-owned Flutter engine and returns START_STICKY. BOOT_COMPLETED and MY_PACKAGE_REPLACED restore only a persisted active recovery lease after device unlock. Startup failure/expiry guards stop a misleading notification. Force-stop and OEM restrictions cannot be bypassed.
- Store only the last task-removal timestamp for collection diagnostics, no participant readings.

The application also retains a single process-owned Flutter engine when its Activity is destroyed. Both changes are required for task-removal continuity.
