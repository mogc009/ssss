package com.vidora.vidora

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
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
import java.util.concurrent.Executors

/** Native download engine: yt-dlp + FFmpeg exposed to Flutter through channels. */
class MainActivity : FlutterActivity() {
    private val pool = Executors.newFixedThreadPool(4)
    private val ui = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var ready = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, "vidora/progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(arguments: Any?) { sink = null }
        })

        MethodChannel(messenger, "vidora/engine").setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> background(result) { ensureInit(); true }
                "info" -> background(result) { ensureInit(); dumpJson(call.argument<String>("url")!!, false) }
                "search" -> background(result) { ensureInit(); dumpJson(call.argument<String>("query")!!, true) }
                "download" -> {
                    startDownload(
                        call.argument<String>("id")!!,
                        call.argument<String>("url")!!,
                        call.argument<String>("selector") ?: "b",
                        call.argument<Boolean>("audio") ?: false
                    )
                    result.success(null)
                }
                "cancel" -> background(result) {
                    YoutubeDL.getInstance().destroyProcessById(call.argument<String>("id")!!)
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
                        result.error("OPEN", e.message, null)
                    }
                }
                "delete" -> background(result) {
                    try { contentResolver.delete(Uri.parse(call.argument<String>("uri")), null, null) > 0 }
                    catch (e: Exception) { false }
                }
                "updateEngine" -> background(result) {
                    ensureInit()
                    YoutubeDL.getInstance().updateYoutubeDL(applicationContext)?.toString() ?: "unchanged"
                }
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
                ui.post { result.error("ENGINE", e.message, null) }
            }
        }
    }

    @Synchronized
    private fun ensureInit() {
        if (ready) return
        YoutubeDL.getInstance().init(applicationContext)
        FFmpeg.getInstance().init(applicationContext)
        ready = true
    }

    private fun emit(m: Map<String, Any?>) { ui.post { sink?.success(m) } }

    private fun dumpJson(target: String, flat: Boolean): String {
        val req = YoutubeDLRequest(target)
        req.addOption("-J")
        req.addOption("--no-warnings")
        if (flat) req.addOption("--flat-playlist") else req.addOption("--no-playlist")
        return YoutubeDL.getInstance().execute(req).out
    }

    private fun startDownload(id: String, url: String, selector: String, audio: Boolean) {
        pool.execute {
            try {
                ensureInit()
                val dir = File(getExternalFilesDir(null), "dl/$id").apply { mkdirs() }
                val req = YoutubeDLRequest(url)
                req.addOption("--no-playlist")
                req.addOption("--no-mtime")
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
                YoutubeDL.getInstance().execute(req, id) { progress, eta, _ ->
                    emit(mapOf(
                        "id" to id, "type" to "progress",
                        "progress" to (progress.coerceIn(0f, 100f) / 100.0),
                        "eta" to eta
                    ))
                }
                val out = dir.listFiles()
                    ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") }
                    ?.maxByOrNull { it.length() }
                    ?: throw IllegalStateException("لم يتم العثور على الملف الناتج")
                emit(mapOf("id" to id, "type" to "done", "path" to publish(out)))
            } catch (e: Throwable) {
                emit(mapOf("id" to id, "type" to "error", "message" to (e.message ?: "خطأ غير معروف")))
            }
        }
    }

    /** Moves the finished file into the public Music/Movies folder (visible in the gallery/music apps). */
    private fun publish(file: File): String {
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
        file.parentFile?.deleteRecursively()
        return uri.toString()
    }
}
