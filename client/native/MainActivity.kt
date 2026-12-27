package com.nightshift.gaming

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Development shell only. Published Android builds use the embedded engine. */
class MainActivity : FlutterActivity() {
    private var controllerNavigation: EchoControllerNavigation? = null

    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean =
        controllerNavigation?.key(event) == true || super.dispatchKeyEvent(event)

    override fun dispatchGenericMotionEvent(event: android.view.MotionEvent): Boolean =
        controllerNavigation?.motion(event) == true || super.dispatchGenericMotionEvent(event)

    override fun onPause() {
        controllerNavigation?.reset()
        super.onPause()
    }

    override fun onDestroy() {
        controllerNavigation?.close()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        controllerNavigation = EchoControllerNavigation(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nightshift/stream")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEmbedded" -> result.success(false)
                    "openClient", "launch" -> result.error(
                        "stream_client", "Install the standalone Echostream APK to use streaming.", null)
                    else -> result.notImplemented()
                }
            }
    }
}
