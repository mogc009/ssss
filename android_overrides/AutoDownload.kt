package com.vidora.vidora

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Auto-download: a channel or playlist is watched, and its new uploads are queued by themselves.
 * Checks run from a chain of alarms (about every 6 hours) and once when the app opens.
 */
object AutoDownload {
    private const val PREFS = "autodl"
    private const val CH = "autodl"
    private const val EVERY_MS = 6L * 3600 * 1000
    private const val SEEN_MAX = 400
    private const val PEEK = 15

    private fun prefs(ctx: Context) = ctx.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun all(ctx: Context): MutableList<JSONObject> {
        val arr = runCatching { JSONArray(prefs(ctx).getString("list", "[]")) }.getOrDefault(JSONArray())
        return (0 until arr.length()).map { arr.getJSONObject(it) }.toMutableList()
    }

    @Synchronized private fun save(ctx: Context, list: List<JSONObject>) {
        prefs(ctx).edit().putString("list", JSONArray(list).toString()).apply()
    }

    fun list(ctx: Context): List<Map<String, Any?>> = all(ctx).map {
        mapOf(
            "sid" to it.getString("sid"), "url" to it.getString("url"), "title" to it.optString("title"),
            "thumbnail" to it.optString("thumbnail"), "label" to it.optString("label"), "audio" to it.optBoolean("audio"),
            "wifiOnly" to it.optBoolean("wifiOnly", true), "paused" to it.optBoolean("paused"),
            "lastCheck" to it.optLong("lastCheck"), "lastNew" to it.optInt("lastNew"), "total" to it.optInt("total"),
            "error" to it.optString("error"),
        )
    }

    // ---- very small adult filter for the background path (the full guard lives in the Dart layer and re-checks on open)
    private val blockedWords = Regex(
        "(porn|xxx|\\bsex\\b|nsfw|hentai|onlyfans|nude|naked|erotic|سكس|نيك|بورن|اباح|إباح|عاري|شرموط)",
        RegexOption.IGNORE_CASE,
    )
    private fun looksAdult(vararg parts: String?) = parts.any { !it.isNullOrBlank() && blockedWords.containsMatchIn(it) }

    private fun entryUrl(e: JSONObject): String {
        val u = e.optString("webpage_url", e.optString("url"))
        if (u.startsWith("http")) return u
        val id = e.optString("id")
        return if (id.isNotEmpty()) "https://www.youtube.com/watch?v=$id" else ""
    }

    private fun entries(raw: String): List<JSONObject> {
        val j = JSONObject(raw)
        val arr = j.optJSONArray("entries") ?: return emptyList()
        return (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }.filter {
            val t = it.optString("title")
            t != "[Private video]" && t != "[Deleted video]" && entryUrl(it).isNotEmpty()
        }
    }

    private fun thumb(e: JSONObject): String {
        val t = e.optString("thumbnail")
        if (t.isNotEmpty()) return t
        val ths = e.optJSONArray("thumbnails")
        if (ths != null && ths.length() > 0) return ths.optJSONObject(ths.length() - 1)?.optString("url") ?: ""
        val id = e.optString("id")
        return if (id.isNotEmpty() && entryUrl(e).contains("youtube.com")) "https://i.ytimg.com/vi/$id/mqdefault.jpg" else ""
    }

    private fun idOf(e: JSONObject) = e.optString("id").ifEmpty { entryUrl(e) }

    /**
     * Starts watching [url]. Everything already there counts as seen, except the newest [latest] items
     * which are queued straight away. Runs on a background thread.
     */
    fun add(ctx: Context, url: String, selector: String, label: String, audio: Boolean, afmt: String, abr: Int,
            wifiOnly: Boolean, latest: Int): String {
        val rt = DownloadRuntime.get(ctx)
        rt.ensureInit()
        val raw = rt.dumpJson(url, true, false, 60)
        val title = JSONObject(raw).optString("title", "قائمة")
        val items = entries(raw)
        val ids = items.map { idOf(it) }
        val sid = System.currentTimeMillis().toString() + "-" + (System.nanoTime() % 1000)
        val sub = JSONObject()
            .put("sid", sid).put("url", url).put("title", title).put("selector", selector).put("label", label)
            .put("audio", audio).put("afmt", afmt).put("abr", abr).put("wifiOnly", wifiOnly).put("paused", false)
            .put("thumbnail", items.firstOrNull()?.let { thumb(it) } ?: "")
            .put("seen", JSONArray(ids.take(SEEN_MAX))).put("lastCheck", System.currentTimeMillis())
            .put("total", items.size)
        val list = all(ctx)
        list.removeAll { it.getString("url") == url }
        list.add(sub)
        save(ctx, list)
        if (latest > 0) {
            val first = items.filter { !looksAdult(it.optString("title"), it.optString("uploader")) }.take(latest)
            enqueue(ctx, sub, first)
        }
        armNext(ctx)
        return sid
    }

    fun remove(ctx: Context, sid: String) {
        val list = all(ctx)
        list.removeAll { it.getString("sid") == sid }
        save(ctx, list)
        if (list.isEmpty()) cancelAlarm(ctx)
    }

    fun setPaused(ctx: Context, sid: String, paused: Boolean) {
        val list = all(ctx)
        list.firstOrNull { it.getString("sid") == sid }?.put("paused", paused)
        save(ctx, list)
    }

    fun setWifiOnly(ctx: Context, sid: String, wifiOnly: Boolean) {
        val list = all(ctx)
        list.firstOrNull { it.getString("sid") == sid }?.put("wifiOnly", wifiOnly)
        save(ctx, list)
    }

    private fun metered(ctx: Context): Boolean {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return true
        return !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun online(ctx: Context): Boolean {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    private fun enqueue(ctx: Context, sub: JSONObject, items: List<JSONObject>): Int {
        if (items.isEmpty()) return 0
        val base = System.currentTimeMillis() * 1000
        val rows = items.mapIndexed { i, e ->
            JSONObject()
                .put("id", (base + i).toString()).put("createdAt", base + i)
                .put("title", e.optString("title", "فيديو")).put("url", entryUrl(e))
                .put("thumbnail", thumb(e)).put("audio", sub.optBoolean("audio"))
                .put("selector", sub.optString("selector", "bv*+ba/b")).put("label", sub.optString("label"))
                .put("afmt", sub.optString("afmt", "mp3")).put("abr", sub.optInt("abr"))
                .put("item", 0).put("status", "queued").put("progress", 0.0)
                .put("group", sub.optString("title")).toString()
        }
        // Starting the foreground service can be refused when the phone is idle; rows are already saved by then.
        return runCatching { DownloadRuntime.get(ctx).insert(rows, false) }.getOrDefault(rows.size)
    }

    /** One pass over every watched channel. Returns how many new downloads were queued. */
    fun checkAll(ctx: Context): Int {
        val app = ctx.applicationContext
        val list = all(app)
        if (list.isEmpty() || !online(app)) return 0
        var total = 0
        val rt = DownloadRuntime.get(app)
        for (sub in list) {
            if (sub.optBoolean("paused")) continue
            if (sub.optBoolean("wifiOnly", true) && metered(app)) continue
            try {
                rt.ensureInit()
                val items = entries(rt.dumpJson(sub.getString("url"), true, false, PEEK))
                val seen = sub.optJSONArray("seen") ?: JSONArray()
                val seenSet = (0 until seen.length()).map { seen.getString(it) }.toHashSet()
                val fresh = items.filter { idOf(it) !in seenSet }
                val ok = fresh.filter { !looksAdult(it.optString("title"), it.optString("uploader")) }.take(20)
                val queued = enqueue(app, sub, ok)
                val newSeen = JSONArray()
                (fresh.map { idOf(it) } + (0 until seen.length()).map { seen.getString(it) }).take(SEEN_MAX).forEach { newSeen.put(it) }
                sub.put("seen", newSeen).put("lastCheck", System.currentTimeMillis()).put("lastNew", queued).put("error", "")
                if (items.isNotEmpty()) sub.put("total", items.size)
                if (queued > 0) {
                    total += queued
                    notify(app, "تم تنزيل $queued جديد من ${sub.optString("title")}", ok.firstOrNull()?.optString("title") ?: "")
                }
            } catch (e: Throwable) {
                sub.put("lastCheck", System.currentTimeMillis()).put("error", (e.message ?: "تعذّر الفحص").take(140))
            }
        }
        // The list may have changed while this pass ran: merge only our updates
        val current = all(app)
        for (c in current) list.firstOrNull { it.getString("sid") == c.getString("sid") }?.let { u ->
            c.put("seen", u.opt("seen")).put("lastCheck", u.optLong("lastCheck")).put("lastNew", u.optInt("lastNew"))
                .put("error", u.optString("error")).put("total", u.optInt("total"))
        }
        save(app, current)
        return total
    }

    private fun notify(ctx: Context, title: String, text: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
            nm.createNotificationChannel(NotificationChannel(CH, "التحميل التلقائي", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = PendingIntent.getActivity(
            ctx, 77, ctx.packageManager.getLaunchIntentForPackage(ctx.packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, CH) else Notification.Builder(ctx)
        b.setSmallIcon(R.drawable.ic_stat_ibetoo).setContentTitle(title).setAutoCancel(true).setContentIntent(open)
        if (text.isNotEmpty()) b.setContentText(text)
        runCatching { nm.notify((System.currentTimeMillis() % 100000).toInt() + 5000, b.build()) }
    }

    // ---- alarms: each run arms the next one, so the exact-alarm exemption lets the download service start
    private fun pending(ctx: Context): PendingIntent {
        val i = Intent(ctx, AutoDownloadReceiver::class.java).setAction("com.vidora.vidora.AUTODL")
        return PendingIntent.getBroadcast(ctx, 4242, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun armNext(ctx: Context, delay: Long = EVERY_MS) {
        val app = ctx.applicationContext
        val am = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val at = System.currentTimeMillis() + delay
        val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
        try {
            if (exact) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(app))
            else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(app))
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(app))
        }
    }

    private fun cancelAlarm(ctx: Context) {
        (ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending(ctx))
    }

    /** After a reboot, or when the app opens. */
    fun rearm(ctx: Context) {
        if (all(ctx).isNotEmpty()) armNext(ctx)
    }
}

class AutoDownloadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val result = goAsync()
        Thread {
            try {
                if (intent.action == Intent.ACTION_BOOT_COMPLETED) AutoDownload.rearm(app)
                else {
                    AutoDownload.checkAll(app)
                    AutoDownload.rearm(app)
                }
            } catch (_: Throwable) {
            } finally {
                result.finish()
            }
        }.start()
    }
}
