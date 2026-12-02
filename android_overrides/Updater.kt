package com.vidora.vidora

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import java.io.File
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * In-app update: downloads the release APK in the background (resumable), checks it, and installs it
 * through PackageInstaller. No browser pages are involved.
 */
object Updater {
    @Volatile var state = "idle" // idle | downloading | ready | installing | success | failed
    @Volatile var done = 0L
    @Volatile var total = 0L
    @Volatile var error: String? = null
    @Volatile private var cancelled = false
    private var worker: Thread? = null

    private const val CH = "app_update"
    private const val NOTE_ID = 7301

    private fun dir(ctx: Context) = File(ctx.cacheDir, "updates").apply { mkdirs() }
    private fun apkFile(ctx: Context) = File(dir(ctx), "ibetoo.apk")
    private fun partFile(ctx: Context) = File(dir(ctx), "incoming.apk")

    fun status(ctx: Context): Map<String, Any?> {
        // After a successful update the old copy is no longer needed.
        if (state == "idle") runCatching {
            val f = apkFile(ctx)
            if (f.isFile) {
                val pm = ctx.packageManager
                val info = pm.getPackageArchiveInfo(f.path, 0)
                val cur = pm.getPackageInfo(ctx.packageName, 0)
                if (info == null || info.longVersionCode <= cur.longVersionCode) f.delete()
            }
        }
        return mapOf("state" to state, "done" to done, "total" to total, "error" to error)
    }

    private fun notifier(ctx: Context): NotificationManager {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
            nm.createNotificationChannel(NotificationChannel(CH, "تحديث التطبيق", NotificationManager.IMPORTANCE_LOW))
        }
        return nm
    }

    private fun note(ctx: Context, text: String, progress: Int?) {
        runCatching {
            val b = androidx.core.app.NotificationCompat.Builder(ctx, CH)
                .setSmallIcon(R.drawable.ic_stat_ibetoo)
                .setContentTitle("تحديث ibetoo")
                .setContentText(text)
                .setOnlyAlertOnce(true)
                .setOngoing(progress != null)
            if (progress != null) b.setProgress(100, progress, false)
            notifier(ctx).notify(NOTE_ID, b.build())
        }
    }

    private fun fail(ctx: Context, message: String) {
        error = message
        state = "failed"
        note(ctx, message, null)
    }

    fun start(ctx: Context, url: String, size: Long, sha256: String?) {
        if (state == "downloading" || state == "installing") return
        val app = ctx.applicationContext
        val u = URL(url)
        require(u.protocol == "https" && (u.host == "github.com" || u.host.endsWith(".githubusercontent.com"))) { "رابط التحديث غير مسموح" }
        state = "downloading"; done = 0L; total = size; error = null; cancelled = false
        worker = Thread { download(app, u, size, sha256?.lowercase()) }.also { it.start() }
    }

    fun cancel(ctx: Context) {
        cancelled = true
        if (state == "downloading") state = "idle"
        if (state == "failed") state = "idle"
        runCatching { notifier(ctx).cancel(NOTE_ID) }
    }

    private fun download(ctx: Context, url: URL, expected: Long, sha256: String?) {
        val part = partFile(ctx)
        try {
            if (apkFile(ctx).exists()) apkFile(ctx).delete()
            var have = if (part.isFile) part.length() else 0L
            if (expected > 0 && have > expected) { part.delete(); have = 0L }
            var attempts = 0
            while (!cancelled && (expected <= 0 || have < expected)) {
                val conn = url.openConnection() as HttpURLConnection
                try {
                    conn.connectTimeout = 20000
                    conn.readTimeout = 30000
                    conn.instanceFollowRedirects = true
                    if (have > 0) conn.setRequestProperty("Range", "bytes=$have-")
                    val code = conn.responseCode
                    if (code == 200 && have > 0) { part.delete(); have = 0L } // server ignored the range: restart
                    require(code == 200 || code == 206) { "السيرفر رد بـ $code" }
                    if (total <= 0) total = (conn.contentLengthLong.takeIf { it > 0 } ?: 0L) + have
                    done = have
                    var lastPct = -1
                    RandomAccessFile(part, "rw").use { out ->
                        out.seek(have)
                        conn.inputStream.use { input ->
                            val buf = ByteArray(64 * 1024)
                            while (!cancelled) {
                                val n = input.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                have += n
                                done = have
                                val pct = if (total > 0) (have * 100 / total).toInt() else 0
                                if (pct != lastPct) { lastPct = pct; note(ctx, "جارٍ التنزيل… $pct%", pct) }
                            }
                        }
                    }
                } catch (e: java.io.IOException) {
                    if (++attempts > 6) throw e
                    have = if (part.isFile) part.length() else 0L
                    Thread.sleep(1500L * attempts) // network dropped: continue from where it stopped
                    continue
                } finally { conn.disconnect() }
                if (expected <= 0) break
            }
            if (cancelled) return
            if (expected > 0) check(part.length() == expected) { "حجم الملف مش مطابق" }
            if (!sha256.isNullOrEmpty()) {
                val md = MessageDigest.getInstance("SHA-256")
                part.inputStream().use { i ->
                    val buf = ByteArray(64 * 1024)
                    while (true) { val n = i.read(buf); if (n < 0) break; md.update(buf, 0, n) }
                }
                val got = md.digest().joinToString("") { "%02x".format(it) }
                check(got == sha256) { "بصمة الملف مش مطابقة" }
            }
            verify(ctx, part)
            check(part.renameTo(apkFile(ctx))) { "تعذر حفظ ملف التحديث" }
            state = "ready"
            note(ctx, "جاهز للتثبيت", null)
        } catch (e: Throwable) {
            if (!cancelled) fail(ctx, e.message ?: "فشل تنزيل التحديث")
        }
    }

    private fun verify(ctx: Context, f: File) {
        val pm = ctx.packageManager
        val info = requireNotNull(pm.getPackageArchiveInfo(f.path, PackageManager.GET_SIGNING_CERTIFICATES)) { "ملف التحديث تالف" }
        val cur = pm.getPackageInfo(ctx.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        require(info.packageName == ctx.packageName) { "الملف ده مش تحديث ibetoo" }
        require(info.longVersionCode > cur.longVersionCode) { "عندك أحدث إصدار" }
        require(info.signingInfo!!.apkContentsSigners.toSet() == cur.signingInfo!!.apkContentsSigners.toSet()) { "توقيع التحديث مش مطابق" }
    }

    /** Returns "ok", or "PERMISSION" when the person must first allow installing from this app. */
    fun install(ctx: Context): String {
        val app = ctx.applicationContext
        val apk = apkFile(app)
        require(apk.isFile) { "ملف التحديث مش موجود" }
        if (!app.packageManager.canRequestPackageInstalls()) {
            app.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + app.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            return "PERMISSION"
        }
        verify(app, apk)
        val pi = app.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(app.packageName)
            // Android 12+: no confirmation screen when the system allows it (this app updating itself).
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = pi.createSession(params)
        pi.openSession(id).use { session ->
            apk.inputStream().use { input ->
                session.openWrite("ibetoo", 0, apk.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val intent = Intent(app, UpdateReceiver::class.java).setAction("com.vidora.vidora.UPDATE_RESULT")
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pending = PendingIntent.getBroadcast(app, id, intent, flags)
            state = "installing"
            error = null
            session.commit(pending.intentSender)
        }
        return "ok"
    }

    @Suppress("DEPRECATION")
    fun onInstallResult(ctx: Context, intent: Intent) {
        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                else intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (confirm != null) ctx.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            PackageInstaller.STATUS_SUCCESS -> {
                state = "success"
                runCatching { notifier(ctx).cancel(NOTE_ID) }
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                state = "ready"
                error = "اتلغى التثبيت"
            }
            else -> {
                val msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
                fail(ctx, when (status) {
                    PackageInstaller.STATUS_FAILURE_CONFLICT -> "التوقيع مختلف عن النسخة المثبتة"
                    PackageInstaller.STATUS_FAILURE_STORAGE -> "المساحة مش كفاية للتثبيت"
                    PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "التحديث مش متوافق مع جهازك"
                    else -> msg ?: "فشل التثبيت"
                })
            }
        }
    }
}

class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Updater.onInstallResult(context.applicationContext, intent)
    }
}
