package org.dwie.research.dwie_cams_app

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

object DwieRuntimeEngine {
    private var engine: FlutterEngine? = null

    @Synchronized
    fun obtain(context: Context): FlutterEngine {
        engine?.let { return it }
        DwieCrashDiagnostics.install(context)
        // FlutterEngine automatically registers GeneratedPluginRegistrant.
        val created = FlutterEngine(context.applicationContext)
        DwieStudyChannel(context.applicationContext).attach(created)
        created.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine = created
        return created
    }
}
