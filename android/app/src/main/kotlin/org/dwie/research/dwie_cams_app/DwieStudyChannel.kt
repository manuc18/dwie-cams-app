package org.dwie.research.dwie_cams_app

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

class DwieStudyChannel(context: Context) {
    private val app = context.applicationContext
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    companion object {
        // Holds only app; no Activity/engine reference survives.
        private var sensingMonitor: DwieSensingMonitor? = null
        fun collectorIsActive() = sensingMonitor?.isCollecting() == true
    }
    private val channelName = "org.dwie.research/study"

    fun attach(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSensingMonitor", "readSensingMonitor", "ackSensingMonitor", "stopSensingMonitor" -> {
                        try {
                            val values = call.arguments as? Map<*, *>
                            val monitor = sensingMonitor ?: DwieSensingMonitor(app).also { sensingMonitor = it }
                            when (call.method) {
                                "startSensingMonitor" -> {
                                    val args = requireNotNull(values)
                                    monitor.start(args["deployment_id"] as String,
                                        (args["start_ms"] as Number).toLong(), (args["end_ms"] as Number).toLong())
                                    DwieRecoveryState.arm(app,
                                        (args["start_ms"] as Number).toLong(), (args["end_ms"] as Number).toLong())
                                    result.success(null)
                                }
                                "readSensingMonitor" -> result.success(monitor.read())
                                "ackSensingMonitor" -> {
                                    val args = requireNotNull(values)
                                    monitor.acknowledge(args["run_id"] as String, (args["sequence"] as Number).toLong())
                                    result.success(null)
                                }
                                else -> { DwieRecoveryState.disarm(app); monitor.stop(); result.success(null) }
                            }
                        } catch (_: Exception) {
                            result.error("native_sensing_failed", "Native sensing monitor could not complete the request.", null)
                        }
                    }
                    "hasUsageAccess" -> result.success(hasUsageAccess())
                    "readAppUsage" -> readAppUsage(call.arguments, result)
                    "openUsageAccessSettings" -> {
                        app.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "isIgnoringBatteryOptimizations" ->
                        result.success(isIgnoringBatteryOptimizations())
                    "openBatteryOptimizationSettings" -> {
                        app.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "applicationCategory" -> {
                        val packageName = call.arguments as? String
                        result.success(packageName?.let(::applicationCategory) ?: "other")
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun readAppUsage(arguments: Any?, result: MethodChannel.Result) {
        val values = arguments as? Map<*, *>
        fun millis(key: String): Long? = when (val value = values?.get(key)) {
            is Long -> value
            is Int -> value.toLong()
            else -> null
        }
        val start = millis("start_ms")
        val end = millis("end_ms")
        val consentStart = millis("consent_start_ms")
        val dayMs = 24L * 60 * 60 * 1000
        if (start == null || end == null || consentStart == null ||
            consentStart < 0 || start < consentStart || end <= start ||
            end - start > dayMs || end > System.currentTimeMillis() + 1000) {
            result.error("invalid_usage_window", "Invalid usage interval.", null)
            return
        }
        if (!hasUsageAccess()) {
            result.error("usage_access_required", "Usage access is required.", null)
            return
        }
        // Query and category lookup both run away from the platform/UI thread.
        Thread({
            try {
                val manager = app.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                val queryStart = maxOf(consentStart, start - dayMs)
                val source = manager.queryEvents(queryStart, end)
                val events = ArrayList<UsageEventTimeline.Event>()
                var truncated = false
                var count = 0
                val event = UsageEvents.Event()
                while (source != null && source.hasNextEvent()) {
                    if (count >= 100000) { truncated = true; break }
                    source.getNextEvent(event)
                    count++
                    val kind = UsageAndroidEventAdapter.kind(event.eventType)
                    if (kind == 0) continue
                    // Activity instance IDs are not part of Android's public SDK.
                    // The reducer treats a matching pause as unknown until a
                    // subsequent resume or screen boundary resolves foreground.
                    val activity = UsageAndroidEventAdapter.activityKey(event)
                    events.add(UsageEventTimeline.Event(
                        event.timeStamp, kind, event.packageName, activity,
                    ))
                }
                val categories = HashMap<String, String>()
                val reduced = if (truncated || source == null) {
                    UsageEventTimeline.Result(emptyList(), end - start)
                } else UsageEventTimeline.reduce(events, start, end) { name ->
                    categories.getOrPut(name) { applicationCategory(name) }
                }
                // No package, class, app label, or raw OS event crosses the channel.
                val segments = reduced.segments.map { segment -> mapOf(
                    "start_ms" to segment.startMs,
                    "end_ms" to segment.endMs,
                    "category" to segment.category,
                ) }
                val payload = mapOf(
                    "segments" to segments,
                    "unknown_ms" to reduced.unknownMs,
                    "coverage_state" to if (reduced.unknownMs == 0L) "observed" else "partial",
                )
                main.post { result.success(payload) }
            } catch (_: SecurityException) {
                main.post {
                    result.error("usage_access_required", "Usage access is required.", null)
                }
            } catch (_: Exception) {
                main.post {
                    result.error("usage_query_failed", "Usage events could not be read.", null)
                }
            }
        }, "dwie-usage-events").start()
    }

    private fun hasUsageAccess(): Boolean {
        val manager = app.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = manager.checkOpNoThrow(
            AppOpsManager.OPSTR_GET_USAGE_STATS,
            android.os.Process.myUid(),
            app.packageName,
        )
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val manager = app.getSystemService(Context.POWER_SERVICE) as PowerManager
        return manager.isIgnoringBatteryOptimizations(app.packageName)
    }

    private fun applicationCategory(packageName: String): String {
        val info = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app.packageManager.getApplicationInfo(
                    packageName,
                    android.content.pm.PackageManager.ApplicationInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                app.packageManager.getApplicationInfo(packageName, 0)
            }
        } catch (_: android.content.pm.PackageManager.NameNotFoundException) {
            return "other"
        }
        return when (UsageAndroidEventAdapter.categoryOrUnknown(Build.VERSION.SDK_INT) { info.category }) {
            ApplicationInfo.CATEGORY_GAME -> "game"
            ApplicationInfo.CATEGORY_AUDIO -> "audio"
            ApplicationInfo.CATEGORY_VIDEO -> "video"
            ApplicationInfo.CATEGORY_IMAGE -> "image"
            ApplicationInfo.CATEGORY_SOCIAL -> "social"
            ApplicationInfo.CATEGORY_NEWS -> "news"
            ApplicationInfo.CATEGORY_MAPS -> "maps"
            ApplicationInfo.CATEGORY_PRODUCTIVITY -> "productivity"
            else -> "other"
        }
    }
}
