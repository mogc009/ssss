package com.vidora.vidora

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Looks for a newer release every few hours, even while the app is closed, and shows a system notification
 * once per version. Tapping it opens the app, which then shows its own update sheet.
 */
object UpdateWatch {
    private const val CH = "app_update_available"
    private const val NOTE_ID = 7302
    private const val REPO = "mogc009/ssss"
    private const val PREFS = "update_watch"

    private fun pending(ctx: Context): PendingIntent {
        val i = Intent(ctx, UpdateWatchReceiver::class.java).setAction("com.vidora.vidora.UPDATE_WATCH")
        return PendingIntent.getBroadcast(ctx, 7302, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** Safe to call on every start: the repeating alarm is simply replaced. */
    fun schedule(ctx: Context) {
        runCatching {
            val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val six = 6L * 60 * 60 * 1000
            am.setInexactRepeating(AlarmManager.RTC, System.currentTimeMillis() + 30L * 60 * 1000, six, pending(ctx))
        }
    }

    private fun installedCode(ctx: Context): Long {
        val p = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else @Suppress("DEPRECATION") p.versionCode.toLong()
    }

    /** Runs on a worker thread. */
    fun check(ctx: Context) {
        val c = URL("https://api.github.com/repos/$REPO/releases/latest").openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15000
            c.readTimeout = 20000
            c.setRequestProperty("User-Agent", "ibetoo")
            c.setRequestProperty("Accept", "application/vnd.github+json")
            if (c.responseCode != 200) return
            val rel = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
            val tag = rel.optString("tag_name")
            val n = Regex("^v1\\.1\\.(\\d+)$").find(tag)?.groupValues?.get(1)?.toLongOrNull() ?: return
            val code = 1000 + n
            if (code <= installedCode(ctx)) return
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (prefs.getLong("notified", 0) >= code) return
            prefs.edit().putLong("notified", code).apply()
            notify(ctx, tag, rel.optString("body").trim())
        } finally {
            c.disconnect()
        }
    }

    private fun notify(ctx: Context, tag: String, notes: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
            nm.createNotificationChannel(NotificationChannel(CH, "إصدار جديد", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP }
        val tap = PendingIntent.getActivity(ctx, 7303, open ?: Intent(), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val first = notes.lineSequence().map { it.trim().trimStart('-', '*', '#', ' ') }.firstOrNull { it.isNotEmpty() }
        val b = NotificationCompat.Builder(ctx, CH)
            .setSmallIcon(ctx.resources.getIdentifier("ic_stat_ibetoo", "drawable", ctx.packageName).takeIf { it != 0 } ?: android.R.drawable.stat_sys_download_done)
            .setContentTitle("تحديث جديد لـ ibetoo")
            .setContentText(first ?: "الإصدار $tag جاهز. افتح التطبيق وحدّث.")
            .setStyle(NotificationCompat.BigTextStyle().bigText(first ?: "الإصدار $tag جاهز. افتح التطبيق وحدّث."))
            .setContentIntent(tap)
            .setAutoCancel(true)
        runCatching { nm.notify(NOTE_ID, b.build()) }
    }
}

class UpdateWatchReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) { UpdateWatch.schedule(app); return }
        val pr = goAsync()
        Thread {
            try { UpdateWatch.check(app) } catch (_: Throwable) { } finally { pr.finish() }
        }.start()
    }
}
