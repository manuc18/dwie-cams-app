package org.dwie.research.dwie_cams_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class DwieRecoveryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val reason = when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED -> "boot_completed"
            Intent.ACTION_MY_PACKAGE_REPLACED -> "package_replaced"
            else -> return
        }
        if (!DwieRecoveryState.eligible(context)) return
        val service = Intent(context, DwieRecoveryService::class.java)
            .setAction(DwieRecoveryService.ACTION_RECOVER).putExtra("reason", reason)
        try {
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service)
            else context.startService(service)
        } catch (_: RuntimeException) {
            // Revoked permissions or OEM restrictions must not crash at boot.
            DwieRecoveryState.record(context, "background_start_blocked")
        }
    }
}
