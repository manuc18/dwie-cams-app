package org.dwie.research.dwie_cams_app

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import de.julianassmann.flutter_background.IsolateHolderService
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class BackgroundLifecycleTest {
    @Test fun removingTaskKeepsServiceAndWakeLockButExplicitStopReleasesIt() {
        val controller = Robolectric.buildService(IsolateHolderService::class.java).create()
        val service = controller.get()
        val start = Intent(service, IsolateHolderService::class.java).setAction(IsolateHolderService.ACTION_START)
        assertEquals(Service.START_NOT_STICKY, service.onStartCommand(start, 0, 1))
        val lock = ReflectionHelpers.getField<PowerManager.WakeLock>(service, "wakeLock")
        assertTrue(lock.isHeld)
        assertNull(ReflectionHelpers.getField<Any?>(service, "wifiLock"))
        service.onTaskRemoved(Intent())
        assertTrue(lock.isHeld)
        assertTrue(service.getSharedPreferences("dwie_background_lifecycle", Context.MODE_PRIVATE)
            .getLong("last_task_removed_ms", 0L) > 0L)
        // Every normal app resume can re-enable background execution.
        service.onStartCommand(start, 0, 2)
        assertSame(lock, ReflectionHelpers.getField<PowerManager.WakeLock>(service, "wakeLock"))
        controller.destroy()
        assertFalse(lock.isHeld)
    }

    @Test fun repeatedNativeStartKeepsRunAndQueuedEvents() {
        val app = org.robolectric.RuntimeEnvironment.getApplication()
        val monitor = DwieSensingMonitor(app)
        val now = System.currentTimeMillis()
        monitor.start("test-deployment", now - 1000L, now + 3600000L)
        val first = monitor.read()
        monitor.start("test-deployment", now - 1000L, now + 3600000L)
        val second = monitor.read()
        assertEquals(first["run_id"], second["run_id"])
        assertEquals(first["events"], second["events"])
        val heartbeat = (second["events"] as List<*>).map { it as Map<*, *> }
            .first { it["kind"] == "heartbeat" }["payload"] as Map<*, *>
        assertEquals("dwie_background_lifecycle_v1", heartbeat["background_runtime_provenance"])
        assertNotNull(heartbeat["process_instance_id"])
        monitor.stop()
    }

    @Test fun categoryLookupUsesTheForegroundPackageRatherThanTheStudyPackage() {
        val app = org.robolectric.RuntimeEnvironment.getApplication()
        val info = android.content.pm.ApplicationInfo().apply {
            packageName = "org.example.social"
            category = android.content.pm.ApplicationInfo.CATEGORY_SOCIAL
        }
        org.robolectric.Shadows.shadowOf(app.packageManager).installPackage(
            android.content.pm.PackageInfo().apply {
                packageName = info.packageName
                applicationInfo = info
            })
        val bridge = DwieStudyChannel(app)
        val category = ReflectionHelpers.callInstanceMethod<String>(bridge, "applicationCategory",
            ReflectionHelpers.ClassParameter.from(String::class.java, info.packageName))
        assertEquals("social", category)
        val unknown = ReflectionHelpers.callInstanceMethod<String>(bridge, "applicationCategory",
            ReflectionHelpers.ClassParameter.from(String::class.java, "org.example.notinstalled"))
        assertEquals("other", unknown)
    }

    @Test fun serviceDoesNotPromiseAutomaticCollectorRecoveryAfterProcessDeath() {
        val controller = Robolectric.buildService(IsolateHolderService::class.java).create()
        assertEquals(Service.START_NOT_STICKY, controller.get().onStartCommand(null, 0, 1))
        controller.destroy()
    }
}
