package org.dwie.research.dwie_cams_app

import android.content.Context

/** Retain only exception class and one code frame, never messages or raw traces. */
object DwieCrashDiagnostics {
    private var installed = false
    @Synchronized fun install(context: Context) {
        if (installed) return
        val previous = Thread.getDefaultUncaughtExceptionHandler() ?: return
        val app = context.applicationContext
        installed = true
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val frame = error.stackTrace.firstOrNull { it.className.startsWith("org.dwie.research.") ||
                    it.className.startsWith("io.flutter.") || it.className.startsWith("com.tekartik.") ||
                    it.className.startsWith("android.database.") }
                val safeFrame = frame?.let { "${it.className}#${it.methodName}:${it.lineNumber}" } ?: "unavailable"
                app.getSharedPreferences("dwie_crash_diagnostic", Context.MODE_PRIVATE).edit()
                    .putLong("at", System.currentTimeMillis())
                    .putString("class", error.javaClass.name.take(160))
                    .putString("frame", safeFrame.take(240)).commit()
            } catch (_: Throwable) { /* The original Android crash handler must run. */ }
            finally { previous.uncaughtException(thread, error) }
        }
    }
    fun read(context: Context, start: Long, now: Long): Map<String, Any> {
        val p = context.getSharedPreferences("dwie_crash_diagnostic", Context.MODE_PRIVATE)
        val at = p.getLong("at", 0L)
        if (at < start || at > now || at == 0L) return emptyMap()
        return mapOf("previous_java_crash_timestamp_ms" to at,
            "previous_java_exception_class" to (p.getString("class", "unavailable") ?: "unavailable"),
            "previous_java_code_frame" to (p.getString("frame", "unavailable") ?: "unavailable"))
    }
}
