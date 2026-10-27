package org.dwie.research.dwie_cams_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.UserManager

/** Minimal non-sensitive recovery lease. The encrypted DB remains authoritative. */
object DwieRecoveryState {
    private fun prefs(context: Context) = context.getSharedPreferences("dwie_recovery_v1", Context.MODE_PRIVATE)

    fun arm(context: Context, start: Long, end: Long) {
        require(start >= 0 && start <= System.currentTimeMillis() && end > System.currentTimeMillis())
        check(prefs(context).edit().putLong("start_ms", start).putLong("end_ms", end)
            .putBoolean("enabled", true).commit())
    }

    fun disarm(context: Context) {
        check(prefs(context).edit().putBoolean("enabled", false).commit())
    }

    fun end(context: Context): Long = prefs(context).getLong("end_ms", 0)

    fun eligible(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        val p = prefs(context)
        return p.getBoolean("enabled", false) && p.getLong("start_ms", Long.MAX_VALUE) <= now &&
            now < p.getLong("end_ms", 0) &&
            (Build.VERSION.SDK_INT < 24 || context.getSystemService(UserManager::class.java).isUserUnlocked) &&
            (Build.VERSION.SDK_INT < 29 || context.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED)
    }

    fun record(context: Context, reason: String) {
        prefs(context).edit().putString("last_recovery_reason", reason)
            .putLong("last_recovery_ms", System.currentTimeMillis()).apply()
    }
}
