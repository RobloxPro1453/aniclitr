package com.aniclitr.aniclitr

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

// Keeps the process (and the Go engine's downloads) alive while episodes are
// downloading, with a quiet ongoing notification showing progress.
class DownloadService : Service() {
    companion object {
        private const val CHANNEL = "downloads"
        private const val ID = 41

        @Volatile
        var running = false

        // A Live Update (Android 16+): OEM islands such as vivo Origin Island,
        // and the status bar chip, show it with its short text ("%45").
        private fun build(ctx: Context, text: String, pct: Int): Notification {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
                nm.createNotificationChannel(NotificationChannel(CHANNEL, "İndirmeler", NotificationManager.IMPORTANCE_LOW))
            }
            val open = PendingIntent.getActivity(
                ctx,
                0,
                Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val b = if (Build.VERSION.SDK_INT >= 26) {
                Notification.Builder(ctx, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(ctx)
            }
            b.setContentTitle("aniclitr indiriyor")
                .setContentText(text)
                .setSmallIcon(R.drawable.ic_stat_download)
                .setColor(0xFFB792FF.toInt())
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(open)
                .setCategory(Notification.CATEGORY_PROGRESS)
            if (Build.VERSION.SDK_INT >= 36) {
                // Live Update style: islands draw it as a ring around the icon
                val ps = Notification.ProgressStyle().setProgressIndeterminate(pct < 0)
                if (pct >= 0) ps.setProgress(pct)
                b.setStyle(ps)
            } else if (pct >= 0) {
                b.setProgress(100, pct, false)
            } else {
                b.setProgress(0, 0, true)
            }
            val extras = android.os.Bundle()
            extras.putBoolean("android.requestPromotedOngoing", true)
            extras.putString("android.shortCriticalText", if (pct >= 0) "%$pct" else "↓")
            b.addExtras(extras)
            return b.build()
        }

        fun update(ctx: Context, text: String, pct: Int) {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(ID, build(ctx, text, pct))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = build(this, intent?.getStringExtra("text") ?: "", intent?.getIntExtra("pct", -1) ?: -1)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ID, n)
        }
        running = true
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
