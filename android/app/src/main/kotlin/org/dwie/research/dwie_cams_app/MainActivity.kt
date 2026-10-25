package org.dwie.research.dwie_cams_app

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** The study runtime outlives its UI task, but never the Android process. */
class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        DwieRuntimeEngine.obtain(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    // The process-owned engine installs its channel and plugins exactly once.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {}
}
