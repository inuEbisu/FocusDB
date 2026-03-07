package io.github.inuebisu.focusdb

import android.app.KeyguardManager
import android.content.Context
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
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (!km.isKeyguardLocked) {
            methodChannel?.invokeMethod("focus_lost", null)
        }
    }

    override fun onResume() {
        super.onResume()
        methodChannel?.invokeMethod("focus_gained", null)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (!hasFocus && !km.isKeyguardLocked) {
            methodChannel?.invokeMethod("focus_lost", null)
        } else if (hasFocus) {
            methodChannel?.invokeMethod("focus_gained", null)
        }
    }
}