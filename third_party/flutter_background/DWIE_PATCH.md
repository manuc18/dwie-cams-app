# DWIE background lifecycle patch

Vendored flutter_background 1.3.1, original MIT license retained.

- Keep the foreground service and wake lock when the UI task is removed.
- Repeated starts reuse the existing wake lock. Disabled Wi-Fi locks are not acquired; cleanup releases an acquired Wi-Fi lock even if configuration changes.
- Keep the application-context permission helper when the Activity detaches.
- Explicit shutdown uses stopService, avoiding a fresh foreground-service start.
- START_NOT_STICKY: process death does not leave a restarted service advertising collection with no Dart collector. Reopen DWIE after force-stop, process death or reboot. No automatic recovery claim.
- Store only the last task-removal timestamp for collection diagnostics, no participant readings.

The application also retains a single process-owned Flutter engine when its Activity is destroyed. Both changes are required for task-removal continuity.
