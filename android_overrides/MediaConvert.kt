package com.vidora.vidora

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Converting and compressing downloaded media with the bundled ffmpeg.
 * A job runs in the background; the sheet polls [progress] and can [cancel].
 * The result is saved as a NEW library item, the original is never touched.
 */
object MediaConvert {
    private val procs = ConcurrentHashMap<String, Process>()
    private val progress = ConcurrentHashMap<String, Double>()
    private val cancelled = ConcurrentHashMap.newKeySet<String>()

    fun handle(ctx: Context, runtime: DownloadRuntime, call: MethodCall, result: MethodChannel.Result) {
        when (call.argument<String>("op")) {
            "info" -> runtime.background(result) { info(ctx, call.argument<String>("uri")!!) }
            "progress" -> result.success(progress[call.argument<String>("job") ?: ""] ?: 0.0)
            "cancel" -> {
                val job = call.argument<String>("job") ?: ""
                cancelled.add(job)
                procs[job]?.destroy()
                result.success(true)
            }
            "start" -> runtime.background(result) {
                val job = call.argument<String>("job")!!
                try {
                    start(ctx, runtime, call, job)
                } finally {
                    procs.remove(job); progress.remove(job); cancelled.remove(job)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun info(ctx: Context, uri: String): Map<String, Any?> {
        val r = MediaMetadataRetriever()
        try {
            val content = uri.startsWith("content://") || uri.startsWith("file://")
            if (content) r.setDataSource(ctx, Uri.parse(uri)) else r.setDataSource(uri)
            fun n(k: Int) = r.extractMetadata(k)?.toLongOrNull() ?: 0L
            var size = 0L
            if (content) {
                runCatching { ctx.contentResolver.openAssetFileDescriptor(Uri.parse(uri), "r")?.use { size = it.length } }
            } else size = File(uri).length()
            return mapOf(
                "durationMs" to n(MediaMetadataRetriever.METADATA_KEY_DURATION),
                "width" to n(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH),
                "height" to n(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT),
                "hasVideo" to (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) == "yes"),
                "size" to size
            )
        } finally { runCatching { r.release() } }
    }

    private fun safeName(raw: String): String =
        raw.replace(Regex("[\\\\/:*?\"<>|%\\p{Cntrl}]"), " ").replace(Regex("\\s+"), " ").trim().trim('.').take(70).ifEmpty { "converted" }

    private class Attempt(val ext: String, val args: List<String>)

    private fun start(ctx: Context, runtime: DownloadRuntime, call: MethodCall, job: String): Map<String, Any?> {
        val uri = call.argument<String>("uri")!!
        val mode = call.argument<String>("mode") ?: "audio"
        val fmt = (call.argument<String>("fmt") ?: "mp3").lowercase()
        val kbps = (call.argument<Number>("kbps") ?: 192).toInt()
        val crf = (call.argument<Number>("crf") ?: 26).toInt()
        val maxH = (call.argument<Number>("maxHeight") ?: 0).toInt()
        val name = safeName(call.argument<String>("name") ?: "converted")
        val title = call.argument<String>("title") ?: name
        val durationMs = (call.argument<Number>("durationMs") ?: 0).toLong()
        Ffmpeg.tool(ctx) // fails early with a clear message when the tool is missing

        val dir = File(ctx.cacheDir, "converts").apply { mkdirs() }
        dir.listFiles()?.forEach { if (System.currentTimeMillis() - it.lastModified() > 3600_000) it.delete() }
        // ffmpeg reads a plain file: copy a document/content source into the cache once
        val (input, temp) = Ffmpeg.localInput(ctx, uri, dir)
        require(input.exists()) { "الملف الأصلي مش موجود" }

        val scale = if (maxH > 0) listOf("-vf", "scale=-2:min(ih\\,$maxH)") else emptyList()
        val attempts = ArrayList<Attempt>()
        when (mode) {
            "audio" -> when (fmt) {
                "m4a" -> attempts.add(Attempt("m4a", listOf("-vn", "-c:a", "aac", "-b:a", "${kbps}k")))
                "opus" -> attempts.add(Attempt("opus", listOf("-vn", "-c:a", "libopus", "-b:a", "${kbps}k")))
                else -> attempts.add(Attempt("mp3", listOf("-vn", "-c:a", "libmp3lame", "-b:a", "${kbps}k")))
            }
            "container" -> when (fmt) {
                "mkv" -> {
                    attempts.add(Attempt("mkv", listOf("-map", "0:v?", "-map", "0:a?", "-c", "copy")))
                    attempts.add(Attempt("mkv", listOf("-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-c:a", "aac", "-b:a", "160k")))
                }
                "webm" -> {
                    attempts.add(Attempt("webm", listOf("-map", "0:v:0", "-map", "0:a:0?", "-c", "copy")))
                    attempts.add(Attempt("webm", listOf("-c:v", "libvpx-vp9", "-b:v", "0", "-crf", "32", "-row-mt", "1", "-deadline", "realtime", "-cpu-used", "8", "-c:a", "libopus", "-b:a", "128k")))
                }
                else -> {
                    attempts.add(Attempt("mp4", listOf("-c", "copy", "-movflags", "+faststart")))
                    attempts.add(Attempt("mp4", listOf("-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart")))
                    attempts.add(Attempt("mp4", listOf("-c:v", "mpeg4", "-q:v", "4", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart")))
                }
            }
            else -> { // compress
                attempts.add(Attempt("mp4", scale + listOf("-c:v", "libx264", "-preset", "veryfast", "-crf", "$crf", "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart")))
                val q = when { crf >= 29 -> "9"; crf >= 25 -> "6"; else -> "4" }
                attempts.add(Attempt("mp4", scale + listOf("-c:v", "mpeg4", "-q:v", q, "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart")))
            }
        }

        try {
            var lastLog = ""
            for (a in attempts) {
                if (cancelled.contains(job)) error("تم الإلغاء")
                val out = File(dir, "$name.${a.ext}")
                if (out.exists()) out.delete()
                progress[job] = 0.0
                val args = mutableListOf("-y", "-nostdin", "-progress", "pipe:1", "-nostats", "-i", input.path)
                args.addAll(a.args)
                args.add(out.path)
                val r = Ffmpeg.run(ctx, args, onStart = { procs[job] = it }, onLine = { line ->
                    if (line.startsWith("out_time_us=") || line.startsWith("out_time_ms=")) {
                        val us = line.substringAfter('=').trim().toLongOrNull()
                        if (us != null && durationMs > 0) progress[job] = (us / 1000.0 / durationMs).coerceIn(0.0, 0.99)
                    }
                })
                if (cancelled.contains(job)) { out.delete(); error("تم الإلغاء") }
                if (r.ok && out.exists() && out.length() > 0) {
                    progress[job] = 1.0
                    val audio = mode == "audio"
                    val thumb = call.argument<String>("thumbnail")
                    return MediaTools.saveToLibrary(runtime, out, title, audio, thumb, if (audio) "تحويل" else if (mode == "compress") "ضغط" else "تحويل")
                }
                lastLog = r.log
                out.delete()
                if (r.log.contains("CANNOT LINK", true)) break
            }
            error("تعذر التحويل: " + Ffmpeg.explain(lastLog))
        } finally {
            if (temp) input.delete()
        }
    }
}
