package com.vidora.vidora

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Scheduled downloads: each schedule is a start time and the downloads that wait for it.
 * An exact alarm wakes the app at that time (even when it is closed) and resumes those downloads.
 */
object Scheduler {
    private const val PREFS = "schedules"

    private fun prefs(ctx: Context) = ctx.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun all(ctx: Context): MutableList<JSONObject> {
        val raw = prefs(ctx).getString("list", "[]") ?: "[]"
        val arr = runCatching { JSONArray(raw) }.getOrDefault(JSONArray())
        return (0 until arr.length()).map { arr.getJSONObject(it) }.toMutableList()
    }

    private fun save(ctx: Context, list: List<JSONObject>) {
        prefs(ctx).edit().putString("list", JSONArray(list).toString()).apply()
    }

    fun list(ctx: Context): List<Map<String, Any?>> =
        all(ctx).sortedBy { it.getLong("at") }.map {
            val ids = it.getJSONArray("ids")
            mapOf("sid" to it.getString("sid"), "at" to it.getLong("at"), "ids" to (0 until ids.length()).map { i -> ids.getString(i) })
        }

    private fun pending(ctx: Context, sid: String): PendingIntent {
        val intent = Intent(ctx, ScheduleReceiver::class.java).setAction("com.vidora.vidora.SCHEDULE").putExtra("sid", sid)
        return PendingIntent.getBroadcast(ctx, sid.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun arm(ctx: Context, sid: String, at: Long) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pending(ctx, sid)
        val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
        try {
            if (exact) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        } catch (e: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        }
    }

    /** Holds the downloads until [at] and returns the schedule id. */
    fun add(ctx: Context, ids: List<String>, at: Long): String {
        val sid = at.toString() + "-" + System.nanoTime()
        DownloadRuntime.get(ctx).bulk(ids, "pause")
        val list = all(ctx)
        list.add(JSONObject().put("sid", sid).put("at", at).put("ids", JSONArray(ids)))
        save(ctx, list)
        arm(ctx, sid, at)
        return sid
    }

    fun cancel(ctx: Context, sid: String, resume: Boolean) {
        val list = all(ctx)
        val entry = list.firstOrNull { it.getString("sid") == sid } ?: return
        list.remove(entry)
        save(ctx, list)
        (ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending(ctx, sid))
        if (resume) {
            val ids = entry.getJSONArray("ids")
            DownloadRuntime.get(ctx).bulk((0 until ids.length()).map { ids.getString(it) }, "resume")
        }
    }

    fun fire(ctx: Context, sid: String) {
        val list = all(ctx)
        val entry = list.firstOrNull { it.getString("sid") == sid } ?: return
        list.remove(entry)
        save(ctx, list)
        val ids = entry.getJSONArray("ids")
        DownloadRuntime.get(ctx).bulk((0 until ids.length()).map { ids.getString(it) }, "resume")
    }

    /** After a reboot the alarms are gone: set them again, and run late ones right away. */
    fun rearm(ctx: Context) {
        val now = System.currentTimeMillis()
        for (entry in all(ctx)) {
            val sid = entry.getString("sid")
            val at = entry.getLong("at")
            if (at <= now) fire(ctx, sid) else arm(ctx, sid, at)
        }
    }
}

class ScheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val pendingResult = goAsync()
        Thread {
            try {
                if (intent.action == Intent.ACTION_BOOT_COMPLETED) { Scheduler.rearm(app); AutoDownload.rearm(app) }
                else intent.getStringExtra("sid")?.let { Scheduler.fire(app, it) }
            } catch (_: Throwable) {
            } finally {
                pendingResult.finish()
            }
        }.start()
    }
}
