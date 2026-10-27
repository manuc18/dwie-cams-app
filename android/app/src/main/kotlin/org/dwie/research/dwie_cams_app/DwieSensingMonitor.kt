package org.dwie.research.dwie_cams_app

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import java.util.TimeZone
import java.util.UUID

/** Application-context listeners survive Activity backgrounding/recreation.
 * No participant readings are written to plaintext files or preferences.
 * The foreground wake-lock service remains owned by the Flutter lifecycle.
 */
class DwieSensingMonitor(context: Context, private val wallClock: () -> Long = { System.currentTimeMillis() }) : SensorEventListener {
    companion object {
        private val processInstance = UUID.randomUUID().toString()
        private var runsStarted = 0
    }
    private val app = context.applicationContext
    private var runStartReason = "initial_process_monitor"
    private var consentStartMs = 0L
    private val handler = Handler(Looper.getMainLooper())
    private val sensors = app.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
    private var buffer: NativeSensingBuffer? = null
    private var deployment: String? = null
    private var endMs = 0L
    private var active = false
    private var screenRegistered = false
    private var stepRegistered = false
    private var counter: Long? = null
    private var counterEventMs: Long? = null
    private var listenerEpoch = 0L
    private var stepGate = StepCheckpointGate()
    private var counterSensorTimestamp = 0L
    private val counterFlush = Runnable { flushCounter() }
    private var lastScreen: String? = null
    private var lastPulse = 0L
    private val counterSensor get() = sensors.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    private fun activityAllowed() = Build.VERSION.SDK_INT < 29 ||
        app.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (!withinWindow()) return
            val state = ScreenBroadcastPolicy.stateFor(intent?.action) ?: return
            emit("screen", mapOf("state" to state, "sample_kind" to "transition",
                "screen_broadcast_provenance" to ScreenBroadcastPolicy.PROVENANCE))
            lastScreen = if (state == "unlocked") "on" else state
        }
    }
    private val pulse = object : Runnable {
        override fun run() {
            if (!withinWindow()) { stop(); return }
            val period = 5L * 60 * 1000
            if (lastPulse == 0L || wallClock() - lastPulse >= period) sample()
            handler.postDelayed(this, maxOf(1000L, period - (wallClock() - lastPulse)))
        }
    }
    private val expiry = Runnable { stop() }

    fun start(id: String, start: Long, end: Long) {
        val clock = wallClock()
        require(id.isNotBlank() && start >= 0 && start <= clock && clock < end)
        if (active && deployment == id) {
            registerListeners()
            if (clock - lastPulse >= 5L * 60 * 1000) sample()
            return
        }
        require(buffer == null || buffer!!.size() == 0) { "Drain the previous sensing run first" }
        stop()
        buffer = NativeSensingBuffer(UUID.randomUUID().toString(), start, end, 4096)
        runStartReason = if (runsStarted++ == 0) "initial_process_monitor" else "explicit_restart_same_process"
        consentStartMs = start
        deployment = id; endMs = end; active = true
        counter = null; counterEventMs = null; lastScreen = null; lastPulse = 0
        stepGate = StepCheckpointGate()
        registerListeners()
        pulse.run()
        handler.postDelayed(expiry, end - clock)
    }
    fun isCollecting() = withinWindow()
    private fun withinWindow() = active && wallClock() < endMs

    private fun registerListeners() {
        if (!screenRegistered) {
            val filter = IntentFilter().apply {
                ScreenBroadcastPolicy.actions().forEach { addAction(it) }
            }
            try {
                if (Build.VERSION.SDK_INT >= 33) app.registerReceiver(receiver, filter, ScreenBroadcastPolicy.receiverFlags(Build.VERSION.SDK_INT))
                else @Suppress("DEPRECATION") app.registerReceiver(receiver, filter)
                screenRegistered = true
            } catch (_: RuntimeException) { screenRegistered = false }
        }
        if (!activityAllowed()) {
            if (stepRegistered) sensors.unregisterListener(this)
            stepRegistered = false; counter = null; counterEventMs = null
            stepGate = StepCheckpointGate()
            handler.removeCallbacks(counterFlush)
        }
        if (!stepRegistered && activityAllowed()) {
            val sensor = counterSensor
            if (sensor != null) {
                try {
                    stepRegistered = sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL, 0, handler)
                    if (stepRegistered) listenerEpoch++
                } catch (_: RuntimeException) { stepRegistered = false }
            }
        }
    }
    private fun emit(kind: String, payload: Map<String, Any>, at: Long = wallClock()) {
        if (!withinWindow()) return
        buffer?.append(kind, at, TimeZone.getDefault().getOffset(at) / 60000, payload)
    }
    private fun sample() {
        if (!withinWindow()) return
        registerListeners()
        val clock = wallClock()
        flushCounter()
        val state = if (power.isInteractive) "on" else "off"
        val gap = lastPulse == 0L || clock - lastPulse > 10L * 60 * 1000 ||
            (lastScreen != null && lastScreen != state)
        emit("screen", mapOf("state" to state, "sample_kind" to "state_snapshot", "continuity_gap" to gap))
        // A repeated counter is a snapshot of the latest received cumulative
        // value under an active listener, not fabricated historical step events.
        if (stepRegistered && counter != null) {
            emit("steps", mapOf(
                "steps_since_reboot" to counter!!, "sample_kind" to "counter_snapshot",
                "last_counter_event_ms" to counterEventMs!!, "step_listener_epoch" to listenerEpoch,
                "counter_event_age_ms" to maxOf(0L, clock - counterEventMs!!),
            ))
        }
        val lifecycle = mutableMapOf<String, Any>(
            "background_runtime_provenance" to "dwie_background_lifecycle_v1",
            "step_collection_strategy" to "step-counter-checkpoints-v1",
            "recovery_provenance" to "dwie_recovery_v1",
            "process_instance_id" to processInstance,
            "monitor_start_reason" to runStartReason,
        )
        val removed = app.getSharedPreferences("dwie_background_lifecycle", Context.MODE_PRIVATE)
            .getLong("last_task_removed_ms", 0L)
        if (removed >= consentStartMs && removed <= clock) lifecycle["last_task_removed_ms"] = removed
        if (lastPulse == 0L) {
            lifecycle.putAll(DwieCrashDiagnostics.read(app, consentStartMs, clock))
            val recovery = app.getSharedPreferences("dwie_recovery_v1", Context.MODE_PRIVATE)
            val recoveredAt = recovery.getLong("last_recovery_ms", 0L)
            if (recoveredAt >= consentStartMs && recoveredAt <= clock) {
                lifecycle["last_recovery_ms"] = recoveredAt
                lifecycle["last_recovery_reason"] = recovery.getString("last_recovery_reason", "unknown") ?: "unknown"
            }
        }
        if (Build.VERSION.SDK_INT >= 30 && lastPulse == 0L) {
            try {
                val manager = app.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                val previous = manager.getHistoricalProcessExitReasons(app.packageName, 0, 1).firstOrNull()
                if (previous != null && previous.timestamp >= consentStartMs && previous.timestamp <= clock) {
                    lifecycle["previous_process_exit_reason"] = previous.reason
                    lifecycle["previous_process_exit_timestamp_ms"] = previous.timestamp
                }
            } catch (_: RuntimeException) { /* Optional OS diagnostics; collection continues. */ }
        }
        emit("heartbeat", lifecycle + mapOf(
            "screen_listener_registered" to screenRegistered,
            "step_sensor_available" to (counterSensor != null),
            "step_listener_registered" to stepRegistered,
            "step_reading_observed" to (counter != null),
            "gap_since_previous_pulse_ms" to if (lastPulse == 0L) 0L else maxOf(0L, clock - lastPulse),
        ))
        lastScreen = state; lastPulse = clock
    }
    override fun onSensorChanged(event: SensorEvent) {
        if (!withinWindow() || !stepRegistered || event.sensor.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
        val value = event.values[0].toDouble()
        if (!value.isFinite() || value < 0) return
        // Preserve a pending pre-reset increment before replacing the counter.
        if (counter != null && value.toLong() < counter!!) flushCounter()
        val changed = counter != value.toLong()
        counter = value.toLong()
        counterEventMs = wallClock()
        counterSensorTimestamp = event.timestamp
        if (changed) {
            val elapsed = android.os.SystemClock.elapsedRealtime()
            if (stepGate.take(counter!!, elapsed, false)) emitCounter()
            else {
                handler.removeCallbacks(counterFlush)
                handler.postDelayed(counterFlush, stepGate.remaining(elapsed))
            }
        }
    }
    private fun emitCounter(at: Long = wallClock()) {
        handler.removeCallbacks(counterFlush)
        val payload = mapOf(
            "steps_since_reboot" to counter!!, "sample_kind" to "counter_checkpoint",
            "step_collection_strategy" to "step-counter-checkpoints-v1",
            "step_checkpoint_interval_ms" to StepCheckpointGate.INTERVAL_MS,
            "step_listener_epoch" to listenerEpoch, "sensor_elapsed_timestamp_ns" to counterSensorTimestamp,
            "last_counter_event_ms" to counterEventMs!!,
            "counter_event_age_ms" to maxOf(0L, at - counterEventMs!!),
        )
        // On expiry only persist an already captured, consent-bounded reading.
        // No new sensor observation or timestamp is invented after consent ends.
        if (active && at >= consentStartMs && at < endMs) {
            buffer?.append("steps", at, TimeZone.getDefault().getOffset(at) / 60000, payload)
        }
    }
    private fun flushCounter() {
        if (!active || !stepRegistered || counter == null) return
        val clock = wallClock()
        val capturedAt = if (clock < endMs) clock else counterEventMs ?: return
        if (capturedAt >= consentStartMs && capturedAt < endMs &&
            stepGate.take(counter!!, android.os.SystemClock.elapsedRealtime(), true)) emitCounter(capturedAt)
    }
    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    fun read(): Map<String, Any?> {
        if (active && !withinWindow()) stop()
        if (active) flushCounter()
        if (active && wallClock() - lastPulse >= 5L * 60 * 1000) sample()
        val queue = buffer ?: throw IllegalStateException("Monitor not started")
        return mapOf(
            "run_id" to queue.runId, "events" to queue.peek(512), "pending_count" to queue.size(),
            "dropped_events" to queue.dropped, "active" to active,
            "screen_listener_registered" to screenRegistered,
            "step_sensor_available" to (counterSensor != null),
            "step_listener_registered" to stepRegistered,
            "step_reading_observed" to (counter != null),
        )
    }
    fun acknowledge(run: String, sequence: Long) { buffer?.acknowledge(run, sequence) }
    fun stop() {
        if (withinWindow()) sample() else flushCounter()
        active = false
        handler.removeCallbacks(pulse); handler.removeCallbacks(expiry); handler.removeCallbacks(counterFlush)
        if (screenRegistered) {
            try { app.unregisterReceiver(receiver) } catch (_: IllegalArgumentException) {}
        }
        sensors.unregisterListener(this)
        screenRegistered = false; stepRegistered = false
    }
}
