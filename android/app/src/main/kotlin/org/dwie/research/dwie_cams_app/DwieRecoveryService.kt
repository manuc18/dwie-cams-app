package org.dwie.research.dwie_cams_app

import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import de.julianassmann.flutter_background.IsolateHolderService

/** Foreground notification first, then one process-owned Dart collector. */
open class DwieRecoveryService : IsolateHolderService() {
    private val handler = Handler(Looper.getMainLooper())
    private var startupAt: Long? = null
    private var leaseAccepted = false
    private val guard = object : Runnable {
        override fun run() {
            if (!DwieRecoveryState.eligible(this@DwieRecoveryService, nowMs())) {
                // A normal first start gets time to persist the recovery lease.
                if (!leaseAccepted && SystemClock.elapsedRealtime() - (startupAt ?: SystemClock.elapsedRealtime()) < 90000L) {
                    handler.postDelayed(this, 1000L)
                    return
                }
                stopSelf()
                return
            }
            leaseAccepted = true
            if (!collectorHealthy() && SystemClock.elapsedRealtime() - (startupAt ?: SystemClock.elapsedRealtime()) >= 90000L) {
                DwieRecoveryState.record(this@DwieRecoveryService, "runtime_start_failed")
                stopSelf()
                return
            }
            handler.postDelayed(this, minOf(30000L, maxOf(1L,
                DwieRecoveryState.end(this@DwieRecoveryService) - nowMs())))
        }
    }

    protected open fun nowMs() = System.currentTimeMillis()
    protected open fun restoreRuntime() { DwieRuntimeEngine.obtain(applicationContext) }
    protected open fun collectorHealthy() = DwieStudyChannel.collectorIsActive()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SHUTDOWN) {
            DwieRecoveryState.disarm(this)
            super.onStartCommand(intent, flags, startId)
            return START_NOT_STICKY
        }
        val recovery = intent == null || intent.action == ACTION_RECOVER
        if (recovery && !DwieRecoveryState.eligible(this, nowMs())) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!recovery && intent?.action != ACTION_START) {
            stopSelf()
            return START_NOT_STICKY
        }
        // Satisfy Android's foreground deadline before Flutter/DB initialization.
        super.onStartCommand(Intent(this, DwieRecoveryService::class.java).setAction(ACTION_START), flags, startId)
        if (startupAt == null) startupAt = SystemClock.elapsedRealtime()
        if (recovery) DwieRecoveryState.record(this, intent?.getStringExtra("reason") ?: "sticky_process_restart")
        try {
            restoreRuntime()
        } catch (_: RuntimeException) {
            DwieRecoveryState.record(this, "engine_start_failed")
            stopSelf()
            return START_NOT_STICKY
        }
        handler.removeCallbacks(guard)
        handler.post(guard)
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        const val ACTION_RECOVER = "org.dwie.research.RECOVER_SENSING"
    }
}
