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
    private fun counterEvent(value: Float): android.hardware.SensorEvent {
        val event = ReflectionHelpers.callConstructor(android.hardware.SensorEvent::class.java,
            ReflectionHelpers.ClassParameter.from(Int::class.javaPrimitiveType!!, 1))
        event.sensor = org.robolectric.shadows.ShadowSensor.newInstance(android.hardware.Sensor.TYPE_STEP_COUNTER)
        event.values[0] = value
        return event
    }

    @Test fun pendingCounterIsRetainedBeforeResetAndAtConsentExpiry() {
        val app = org.robolectric.RuntimeEnvironment.getApplication()
        var clock = System.currentTimeMillis()
        val monitor = DwieSensingMonitor(app) { clock }
        val now = clock
        monitor.start("test", now - 1000, now + 1000)
        ReflectionHelpers.setField(monitor, "stepRegistered", true)
        monitor.onSensorChanged(counterEvent(100f))
        monitor.onSensorChanged(counterEvent(110f))
        monitor.onSensorChanged(counterEvent(2f))
        monitor.onSensorChanged(counterEvent(8f))
        clock += 2000
        val response = monitor.read()
        val records = (response["events"] as List<*>).map { it as Map<*, *> }
            .filter { it["kind"] == "steps" }
        assertEquals(listOf(100L, 110L, 2L, 8L), records.map { (it["payload"] as Map<*, *>)["steps_since_reboot"] })
        assertTrue(records.all { (it["timestamp_ms"] as Long) < now + 1000 })
        assertEquals(false, response["active"])
    }

    @Test fun stepCheckpointsBoundVolumeRetainLatestValueAndExposeResets() {
        val gate = StepCheckpointGate()
        var saved = 0
        for (i in 0..10000) if (gate.take(i.toLong(), i * 100L, false)) saved++
        assertTrue(saved < 20)
        assertTrue(gate.take(10000L, 1000001L, true)) // pending final value
        assertFalse(gate.take(10000L, 1000002L, true)) // no duplicate zero change
        assertTrue(gate.take(2L, 1000003L, false)) // reset immediately visible
        assertFalse(gate.take(3L, 1000004L, false))
        assertTrue(gate.take(3L, 1060004L, false))
    }

    @Test fun crashMetadataExcludesMessagesAndDelegatesToAndroidHandler() {
        val old = Thread.getDefaultUncaughtExceptionHandler()
        var delegated = false
        val previous = Thread.UncaughtExceptionHandler { _, _ -> delegated = true }
        Thread.setDefaultUncaughtExceptionHandler(previous)
        try {
            val app = org.robolectric.RuntimeEnvironment.getApplication()
            DwieCrashDiagnostics.install(app)
            val error = IllegalStateException("PRIVATE PARTICIPANT MESSAGE")
            error.stackTrace = arrayOf(StackTraceElement("org.dwie.research.Test", "export", "Test.kt", 42))
            Thread.getDefaultUncaughtExceptionHandler()!!.uncaughtException(Thread.currentThread(), error)
            assertTrue(delegated)
            val values = DwieCrashDiagnostics.read(app, 0L, System.currentTimeMillis())
            assertEquals("java.lang.IllegalStateException", values["previous_java_exception_class"])
            assertFalse(values.toString().contains("PRIVATE"))
        } finally { Thread.setDefaultUncaughtExceptionHandler(old) }
    }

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
