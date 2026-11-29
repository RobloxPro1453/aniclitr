package com.aniclitr.aniclitr

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

// Starts the Go engine (gomobile-bound package "core") off the UI thread and
// hands Flutter its loopback port and token.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aniclitr/core").setMethodCallHandler { call, result ->
            if (call.method != "start") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val dir = filesDir.absolutePath
            thread(name = "aniclitr-core") {
                try {
                    val info = core.Core.start(dir)
                    runOnUiThread { result.success(info) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("core", e.message, null) }
                }
            }
        }
    }
}
