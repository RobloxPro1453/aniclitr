package com.aniclitr.aniclitr

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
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
    companion object {
        private const val INSTALL_ACTION = "com.aniclitr.aniclitr.INSTALL_STATUS"
    }

    private val installReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                    confirm?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (confirm != null) startActivity(confirm)
                }
            }
        }
    }

    @SuppressLint("UnspecifiedRegisterReceiverFlag")
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        preferFastestRefresh()
        val filter = IntentFilter(INSTALL_ACTION)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(installReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(installReceiver, filter)
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(installReceiver)
        } catch (e: Exception) {
        }
        super.onDestroy()
    }

    // Many phones run apps at 60 Hz unless asked: ask for the panel's fastest
    // mode at the current resolution (90/120/144 Hz) so motion stays fluid.
    private fun preferFastestRefresh() {
        try {
            @Suppress("DEPRECATION")
            val d = if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay
            val cur = d?.mode ?: return
            val best = d.supportedModes
                .filter { it.physicalWidth == cur.physicalWidth && it.physicalHeight == cur.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            val lp = window.attributes
            lp.preferredDisplayModeId = best.modeId
            window.attributes = lp
        } catch (e: Exception) {
        }
    }

    private fun appVersion(): String = try {
        packageManager.getPackageInfo(packageName, 0).versionName ?: ""
    } catch (e: Exception) {
        ""
    }

    // Hands the downloaded APK to Android's own installer; the system asks
    // the user once to confirm the update.
    private fun installApk(path: String): String {
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return "izin"
        }
        val file = File(path)
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            file.inputStream().use { input ->
                session.openWrite("aniclitr.apk", 0, file.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val sender = PendingIntent.getBroadcast(
                this, id, Intent(INSTALL_ACTION).setPackage(packageName), flags or PendingIntent.FLAG_UPDATE_CURRENT,
            ).intentSender
            session.commit(sender)
        }
        return "ok"
    }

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
                    val info = core.Core.start(data, dl, appVersion())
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
                    val pct = call.argument<Int>("pct") ?: -1
                    try {
                        if (on) {
                            if (DownloadService.running) {
                                DownloadService.update(this, text, pct)
                            } else {
                                val i = Intent(this, DownloadService::class.java).putExtra("text", text).putExtra("pct", pct)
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
                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    try {
                        result.success(installApk(path))
                    } catch (e: Exception) {
                        result.error("install", e.message, null)
                    }
                }
                "version" -> result.success(appVersion())
                "openUrl" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url") ?: "")))
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("url", e.message, null)
                    }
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
