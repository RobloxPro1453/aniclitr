package com.aniclitr.aniclitr

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread
import kotlin.math.roundToInt

// Starts the Go engine (gomobile-bound package "core") off the UI thread and
// hands Flutter its loopback port and token; also the small phone things
// Flutter has no API for: brightness, volume, keeping downloads alive.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "aniclitr/core").setMethodCallHandler { call, result ->
            if (call.method != "start") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val data = filesDir.absolutePath
            val dl = File(getExternalFilesDir(null) ?: filesDir, "Indirilenler").absolutePath
            thread(name = "aniclitr-core") {
                try {
                    val info = core.Core.start(data, dl)
                    runOnUiThread { result.success(info) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("core", e.message, null) }
                }
            }
        }

        MethodChannel(messenger, "aniclitr/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "keepAlive" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    val text = call.argument<String>("text") ?: ""
                    try {
                        if (on) {
                            if (DownloadService.running) {
                                DownloadService.update(this, text)
                            } else {
                                val i = Intent(this, DownloadService::class.java).putExtra("text", text)
                                if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                            }
                        } else {
                            stopService(Intent(this, DownloadService::class.java))
                        }
                    } catch (e: Exception) {
                        // a background start may be refused: downloads go on while the app is open
                    }
                    result.success(null)
                }
                "askNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                    }
                    result.success(null)
                }
                "getBrightness" -> {
                    val b = window.attributes.screenBrightness
                    val v = if (b >= 0f) {
                        b
                    } else {
                        try {
                            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
                        } catch (e: Exception) {
                            0.5f
                        }
                    }
                    result.success(v.toDouble())
                }
                "setBrightness" -> {
                    val v = (call.argument<Double>("value") ?: -1.0).toFloat()
                    val lp = window.attributes
                    lp.screenBrightness = if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else v.coerceIn(0.01f, 1f)
                    window.attributes = lp
                    result.success(null)
                }
                "getVolume" -> {
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    result.success(am.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
                }
                "setVolume" -> {
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    val v = (call.argument<Double>("value") ?: 0.5).coerceIn(0.0, 1.0)
                    am.setStreamVolume(AudioManager.STREAM_MUSIC, (v * max).roundToInt(), 0)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
