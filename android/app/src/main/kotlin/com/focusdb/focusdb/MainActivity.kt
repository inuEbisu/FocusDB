package io.github.inuebisu.focusdb

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channel = "io.github.inuebisu.focusdb/lifecycle"
    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
    }

    override fun onPause() {
        super.onPause()
        methodChannel?.invokeMethod("focus_lost", null)
    }

    override fun onResume() {
        super.onResume()
        methodChannel?.invokeMethod("focus_gained", null)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            methodChannel?.invokeMethod("focus_gained", null)
        } else {
            methodChannel?.invokeMethod("focus_lost", null)
        }
    }
}
