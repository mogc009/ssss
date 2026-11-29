package com.vidora.vidora

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.locks.ReentrantReadWriteLock

/** Native download engine: yt-dlp + FFmpeg exposed to Flutter through channels. */
class MainActivity : FlutterActivity() {
    private val pool = Executors.newFixedThreadPool(8)
    private val ui = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    @Volatile private var ready = false

    private val stopped = ConcurrentHashMap.newKeySet<String>()
    private val progressMap = ConcurrentHashMap<String, Int>()
    private val active = AtomicInteger(0)
    @Volatile private var lastNotifPct = -2
    private val engineLock = ReentrantReadWriteLock()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, "vidora/progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(arguments: Any?) { sink = null }
        })

        MethodChannel(messenger, "vidora/engine").setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> background(result) {
                    ensureInit()
                    pool.execute { autoUpdate() }
                    true
                }
                "info" -> background(result) { ensureInit(); dumpJson(call.argument<String>("url")!!, false) }
                "search" -> background(result) { ensureInit(); dumpJson(call.argument<String>("query")!!, true) }
                "download" -> {
                    startDownload(
                        call.argument<String>("id")!!,
                        call.argument<String>("url")!!,
                        call.argument<String>("selector") ?: "b",
                        call.argument<Boolean>("audio") ?: false,
                        call.argument<String>("title") ?: ""
                    )
                    result.success(null)
                }
                "cancel" -> background(result) {
                    val id = call.argument<String>("id")!!
                    stopped.add(id)
                    YoutubeDL.getInstance().destroyProcessById(id)
                    true
                }
                "discard" -> background(result) {
                    val id = call.argument<String>("id")!!
                    File(getExternalFilesDir(null), "dl/$id").deleteRecursively()
                    true
                }
                "open" -> {
                    try {
                        val uri = Uri.parse(call.argument<String>("uri"))
                        val mime = contentResolver.getType(uri) ?: "*/*"
                        startActivity(
                            Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN", describe(e), null)
                    }
                }
                "delete" -> background(result) {
                    try { contentResolver.delete(Uri.parse(call.argument<String>("uri")), null, null) > 0 }
                    catch (e: Exception) { false }
                }
                "vaultAdd" -> background(result) { vaultAdd(call.argument<String>("uri")!!, call.argument<String>("name") ?: "file") }
                "vaultRestore" -> background(result) {
                    val f = File(call.argument<String>("path")!!)
                    val u = publish(f, false)
                    f.delete()
                    u
                }
                "vaultDelete" -> background(result) { File(call.argument<String>("path")!!).delete() }
                "isWifi" -> result.success(isWifi())
                "requestNotif" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1001)
                    }
                    result.success(true)
                }
                "updateEngine" -> background(result) { ensureInit(); updateNow() }
                else -> result.notImplemented()
            }
        }
    }

    private fun <T> background(result: MethodChannel.Result, block: () -> T) {
        pool.execute {
            try {
                val v = block()
                ui.post { result.success(v) }
            } catch (e: Throwable) {
                ui.post { result.error("ENGINE", describe(e), null) }
            }
        }
    }

    private fun describe(e: Throwable): String {
        val sb = StringBuilder()
        var t: Throwable? = e
        var depth = 0
        while (t != null && depth < 4) {
            if (depth > 0) sb.append(" <- ")
            sb.append(t.javaClass.simpleName).append(": ").append((t.message ?: "").takeLast(700))
            t = t.cause
            depth++
        }
        return sb.toString()
    }

    @Synchronized
    private fun ensureInit() {
        if (ready) return
        YoutubeDL.getInstance().init(applicationContext)
        FFmpeg.getInstance().init(applicationContext)
        ready = true
    }

    private fun updateNow(): String {
        engineLock.writeLock().lock()
        try {
            val r = YoutubeDL.getInstance().updateYoutubeDL(applicationContext)
            getSharedPreferences("vidora", Context.MODE_PRIVATE).edit()
                .putLong("last_update", System.currentTimeMillis()).apply()
            return r?.toString() ?: "محدّث"
        } finally {
            engineLock.writeLock().unlock()
        }
    }

    /** Keeps yt-dlp fresh: sites change often, so refresh it in the background every ~12h. */
    private fun autoUpdate() {
        try {
            val prefs = getSharedPreferences("vidora", Context.MODE_PRIVATE)
            val last = prefs.getLong("last_update", 0L)
            if (System.currentTimeMillis() - last > 12L * 3600 * 1000 && active.get() == 0) updateNow()
        } catch (e: Throwable) {
        }
    }

    private fun <T> reading(block: () -> T): T {
        engineLock.readLock().lock()
        try {
            return block()
        } finally {
            engineLock.readLock().unlock()
        }
    }

    private fun emit(m: Map<String, Any?>) { ui.post { sink?.success(m) } }

    private fun isWifi(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun dumpJson(target: String, flat: Boolean): String {
        val req = YoutubeDLRequest(target)
        req.addOption("-J")
        req.addOption("--no-warnings")
        if (flat) req.addOption("--flat-playlist") else req.addOption("--no-playlist")
        return reading { YoutubeDL.getInstance().execute(req).out }
    }

    private fun refreshNotification() {
        if (progressMap.isEmpty()) return
        val avg = progressMap.values.sum() / progressMap.size
        if (avg == lastNotifPct) return
        lastNotifPct = avg
        Notifier.update(this, "جارٍ تحميل ${active.get()} ملف · $avg%", avg)
    }

    private fun startDownload(id: String, url: String, selector: String, audio: Boolean, title: String) {
        stopped.remove(id)
        if (active.incrementAndGet() == 1) {
            lastNotifPct = -2
            DownloadService.start(this, "جارٍ التحميل…", -1)
        }
        pool.execute {
            try {
                ensureInit()
                val dir = File(getExternalFilesDir(null), "dl/$id").apply { mkdirs() }
                val req = YoutubeDLRequest(url)
                req.addOption("--no-playlist")
                req.addOption("--no-mtime")
                req.addOption("--retries", "10")
                req.addOption("--fragment-retries", "10")
                req.addOption("-N", "8")
                req.addOption("-o", File(dir, "%(title).80B.%(ext)s").absolutePath)
                req.addOption("-f", selector)
                if (audio) {
                    req.addOption("-x")
                    req.addOption("--audio-format", "mp3")
                    req.addOption("--audio-quality", "0")
                } else {
                    req.addOption("-S", "res,vcodec:h264,acodec:m4a")
                    req.addOption("--merge-output-format", "mp4")
                }
                reading {
                    YoutubeDL.getInstance().execute(req, id) { progress, eta, _ ->
                        val pct = progress.toInt().coerceIn(0, 100)
                        progressMap[id] = pct
                        emit(mapOf("id" to id, "type" to "progress", "progress" to (pct / 100.0), "eta" to eta))
                        refreshNotification()
                    }
                }
                val out = dir.listFiles()
                    ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") && !it.name.endsWith(".temp") }
                    ?.maxByOrNull { it.length() }
                    ?: throw IllegalStateException("لم يتم العثور على الملف الناتج")
                val published = publish(out, true)
                emit(mapOf("id" to id, "type" to "done", "path" to published))
                Notifier.done(this, title.ifEmpty { out.name })
            } catch (e: Throwable) {
                if (!stopped.contains(id)) {
                    emit(mapOf("id" to id, "type" to "error", "message" to describe(e)))
                }
            } finally {
                progressMap.remove(id)
                if (active.decrementAndGet() <= 0) {
                    active.set(0)
                    DownloadService.stop(this)
                }
            }
        }
    }

    /** Copies a finished file into the public Music/Movies folder (visible in gallery/music apps). */
    private fun publish(file: File, removeParentDir: Boolean): String {
        val ext = file.extension.lowercase()
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "video/mp4"
        val isAudio = mime.startsWith("audio")
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                (if (isAudio) Environment.DIRECTORY_MUSIC else Environment.DIRECTORY_MOVIES) + "/Vidora"
            )
        }
        val collection = if (isAudio)
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        else
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = contentResolver.insert(collection, values) ?: return file.absolutePath
        contentResolver.openOutputStream(uri)?.use { out -> file.inputStream().use { it.copyTo(out) } }
        if (removeParentDir) file.parentFile?.deleteRecursively()
        return uri.toString()
    }

    /** Moves a public file into the app-private vault folder and removes it from the gallery. */
    private fun vaultAdd(uriStr: String, baseName: String): String {
        val uri = Uri.parse(uriStr)
        val mime = contentResolver.getType(uri) ?: "video/mp4"
        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "mp4"
        val safe = baseName.replace(Regex("[^\\p{L}\\p{N}._ -]"), "_").take(60).ifEmpty { "file" }
        val dir = File(filesDir, "vault").apply { mkdirs() }
        val out = File(dir, "${System.currentTimeMillis()}_$safe.$ext")
        contentResolver.openInputStream(uri)?.use { input -> out.outputStream().use { input.copyTo(it) } }
            ?: throw IllegalStateException("تعذر قراءة الملف")
        try { contentResolver.delete(uri, null, null) } catch (e: Exception) {}
        return out.absolutePath
    }
}
