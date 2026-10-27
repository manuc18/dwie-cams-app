package org.dwie.research.dwie_cams_app

import android.Manifest
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Looper
import android.os.UserManager
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.time.Duration

class TestRecoveryService : DwieRecoveryService() {
    var restores = 0
    var clock = System.currentTimeMillis()
    override fun nowMs() = clock
    var healthy = true
    var failRestore = false
    override fun restoreRuntime() { if (failRestore) throw IllegalStateException(); restores++ }
    override fun collectorHealthy() = healthy
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33, 34])
class RecoveryTest {
    private val app get() = RuntimeEnvironment.getApplication()
    @Before fun reset() {
        app.getSharedPreferences("dwie_recovery_v1", Context.MODE_PRIVATE).edit().clear().commit()
        shadowOf(app).grantPermissions(Manifest.permission.ACTIVITY_RECOGNITION)
        shadowOf(app.getSystemService(UserManager::class.java)).setUserUnlocked(true)
        while (shadowOf(app).nextStartedService != null) { }
    }
    private fun arm(duration: Long = 3600000) {
        val now = System.currentTimeMillis()
        DwieRecoveryState.arm(app, now - 1000, now + duration)
    }
    @Test fun leaseIsDurableBoundedAndExplicitlyDisarmed() {
        assertFalse(DwieRecoveryState.eligible(app))
        arm()
        val end = DwieRecoveryState.end(app)
        assertTrue(DwieRecoveryState.eligible(app))
        assertFalse(DwieRecoveryState.eligible(app, end))
        assertFalse(DwieRecoveryState.eligible(app, 0))
        DwieRecoveryState.disarm(app)
        assertFalse(DwieRecoveryState.eligible(app))
    }
    @Test fun noRecoveryWhileLockedOrPermissionRevoked() {
        arm()
        shadowOf(app.getSystemService(UserManager::class.java)).setUserUnlocked(false)
        assertFalse(DwieRecoveryState.eligible(app))
        shadowOf(app.getSystemService(UserManager::class.java)).setUserUnlocked(true)
        shadowOf(app).denyPermissions(Manifest.permission.ACTIVITY_RECOGNITION)
        assertFalse(DwieRecoveryState.eligible(app))
    }
    @Test fun bootAndUpdateStartOnlyThePrivateForegroundRecoveryService() {
        arm()
        for (action in listOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED)) {
            DwieRecoveryReceiver().onReceive(app, Intent(action))
            val started = shadowOf(app).nextStartedService
            assertEquals(DwieRecoveryService::class.java.name, started.component!!.className)
            assertEquals(DwieRecoveryService.ACTION_RECOVER, started.action)
        }
        DwieRecoveryState.disarm(app)
        DwieRecoveryReceiver().onReceive(app, Intent(Intent.ACTION_BOOT_COMPLETED))
        assertNull(shadowOf(app).nextStartedService)
    }
    @Test fun unrelatedBroadcastDoesNothing() {
        arm()
        DwieRecoveryReceiver().onReceive(app, Intent("untrusted"))
        assertNull(shadowOf(app).nextStartedService)
    }
    @Test fun stickyRestartRestoresRuntimeWithoutAnActivityAndRetainsLeaseOnDestroy() {
        arm()
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        val service = controller.get()
        assertEquals(Service.START_STICKY, service.onStartCommand(null, 0, 1))
        assertEquals(1, service.restores)
        assertEquals("sticky_process_restart", app.getSharedPreferences("dwie_recovery_v1", Context.MODE_PRIVATE).getString("last_recovery_reason", null))
        controller.destroy()
        assertTrue(DwieRecoveryState.eligible(app))
        val next = Robolectric.buildService(TestRecoveryService::class.java).create()
        assertEquals(Service.START_STICKY, next.get().onStartCommand(null, 0, 1))
        assertEquals(1, next.get().restores)
        next.destroy()
    }
    @Test fun inactiveStickyRestartDoesNotCreateRuntime() {
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        assertEquals(Service.START_NOT_STICKY, controller.get().onStartCommand(null, 0, 1))
        assertEquals(0, controller.get().restores)
        controller.destroy()
    }
    @Test fun explicitShutdownClearsLease() {
        arm()
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        val service = controller.get()
        service.onStartCommand(null, 0, 1)
        assertEquals(Service.START_NOT_STICKY, service.onStartCommand(Intent().setAction("SHUTDOWN"), 0, 2))
        assertFalse(DwieRecoveryState.eligible(app))
        controller.destroy()
    }
    @Test fun failedHeadlessStartupStopsInsteadOfLeavingFalseCollectingNotification() {
        arm()
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        val service = controller.get()
        service.healthy = false
        service.onStartCommand(null, 0, 1)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(91))
        assertTrue(shadowOf(service).isStoppedBySelf)
        assertEquals("runtime_start_failed", app.getSharedPreferences("dwie_recovery_v1", Context.MODE_PRIVATE).getString("last_recovery_reason", null))
        controller.destroy()
    }
    @Test fun revokedPermissionPreventsStickyBootstrap() {
        arm()
        shadowOf(app).denyPermissions(Manifest.permission.ACTIVITY_RECOGNITION)
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        assertEquals(Service.START_NOT_STICKY, controller.get().onStartCommand(null, 0, 1))
        assertEquals(0, controller.get().restores)
        controller.destroy()
    }
    @Test fun failedEngineDoesNotCreateAStickyCrashLoop() {
        arm()
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        controller.get().failRestore = true
        assertEquals(Service.START_NOT_STICKY, controller.get().onStartCommand(null, 0, 1))
        assertTrue(shadowOf(controller.get()).isStoppedBySelf)
        controller.destroy()
    }
    @Test fun firstStartWithoutEnrollmentTimesOut() {
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        val service = controller.get()
        service.onStartCommand(Intent().setAction("START"), 0, 1)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(91))
        assertTrue(shadowOf(service).isStoppedBySelf)
        assertFalse(DwieRecoveryState.eligible(app))
        controller.destroy()
    }
    @Test fun expiredStudyStopsEvenWithHealthyRuntime() {
        arm(2000)
        val controller = Robolectric.buildService(TestRecoveryService::class.java).create()
        val service = controller.get()
        service.onStartCommand(null, 0, 1)
        shadowOf(Looper.getMainLooper()).idle()
        service.clock += 3000
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3))
        assertTrue(shadowOf(service).isStoppedBySelf)
        assertFalse(DwieRecoveryState.eligible(app, service.clock))
        controller.destroy()
    }
}
