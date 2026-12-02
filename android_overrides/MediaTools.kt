package com.vidora.vidora

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.ContactsContract
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/**
 * Cutting audio/video, saving a cut as a new library item, and turning audio into ringtones.
 * Cutting uses Android's own MediaExtractor/MediaMuxer when the format allows (no re-encode, instant),
 * and the bundled ffmpeg for everything else (mp3, fades, odd containers).
 */
object MediaTools {
    private const val REQ_CONTACT = 5711
    private const val REQ_CONTACT_PERM = 5712
    private var pendingContact: MethodChannel.Result? = null
    private var afterPermission: (() -> Unit)? = null
    private var afterPermissionDenied: (() -> Unit)? = null

    private val MP4_OK = setOf(
        "video/avc", "video/hevc", "video/mp4v-es", "video/3gpp",
        "audio/mp4a-latm", "audio/3gpp", "audio/amr-wb"
    )
    private val WEBM_OK = setOf("video/x-vnd.on2.vp8", "video/x-vnd.on2.vp9", "video/av01", "audio/vorbis", "audio/opus")

    fun handle(activity: Activity, runtime: DownloadRuntime, call: MethodCall, result: MethodChannel.Result) {
        when (call.argument<String>("op")) {
            "duration" -> runtime.background(result) { durationMs(activity, call.argument<String>("uri")!!) }
            "cut" -> runtime.background(result) {
                val file = cut(
                    activity, call.argument<String>("uri")!!, num(call, "startMs"), num(call, "endMs"),
                    call.argument<Boolean>("audioOnly") == true, num(call, "fadeIn"), num(call, "fadeOut"),
                    call.argument<String>("name") ?: "cut"
                )
                saveToLibrary(runtime, file, call.argument<String>("title") ?: file.nameWithoutExtension,
                    call.argument<Boolean>("audioOnly") == true, call.argument<String>("thumbnail"))
            }
            "ringtone" -> runtime.background(result) {
                val file = cut(
                    activity, call.argument<String>("uri")!!, num(call, "startMs"), num(call, "endMs"),
                    true, num(call, "fadeIn"), num(call, "fadeOut"), call.argument<String>("name") ?: "ringtone"
                )
                val kind = call.argument<String>("kind") ?: "ringtone"
                val uri = exportRingtone(activity, file, call.argument<String>("name") ?: file.nameWithoutExtension, kind)
                file.delete()
                val canWrite = Settings.System.canWrite(activity)
                var applied = false
                if (canWrite && call.argument<Boolean>("setDefault") != false) { applied = setDefault(activity, uri, kind) }
                mapOf("uri" to uri.toString(), "canWrite" to canWrite, "applied" to applied)
            }
            "setDefault" -> runtime.background(result) {
                setDefault(activity, Uri.parse(call.argument<String>("uri")!!), call.argument<String>("kind") ?: "ringtone")
            }
            "canWriteSettings" -> result.success(Settings.System.canWrite(activity))
            "openWriteSettings" -> {
                runCatching {
                    activity.startActivity(
                        Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:" + activity.packageName))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }
                result.success(true)
            }
            "pickContact" -> {
                pendingContact?.success(null)
                pendingContact = result
                try {
                    activity.startActivityForResult(Intent(Intent.ACTION_PICK, ContactsContract.Contacts.CONTENT_URI), REQ_CONTACT)
                } catch (e: Exception) {
                    pendingContact = null
                    result.error("CONTACT", "مفيش تطبيق جهات اتصال متاح", null)
                }
            }
            "contactRingtone" -> {
                val contact = Uri.parse(call.argument<String>("contact")!!)
                val ringtone = call.argument<String>("uri")!!
                val work = {
                    runtime.background(result) {
                        val values = ContentValues().apply { put(ContactsContract.Contacts.CUSTOM_RINGTONE, ringtone) }
                        check(activity.contentResolver.update(contact, values, null, null) > 0) { "تعذر ضبط النغمة لجهة الاتصال" }
                        true
                    }
                }
                if (activity.checkSelfPermission("android.permission.WRITE_CONTACTS") == PackageManager.PERMISSION_GRANTED) work()
                else {
                    afterPermission = work
                    afterPermissionDenied = { result.error("CONTACT", "محتاج إذن تعديل جهات الاتصال", null) }
                    activity.requestPermissions(arrayOf("android.permission.WRITE_CONTACTS"), REQ_CONTACT_PERM)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** Called first from MainActivity.onActivityResult; true when the result was ours. */
    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_CONTACT) return false
        val result = pendingContact ?: return true
        pendingContact = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { result.success(null); return true }
        var name = ""
        runCatching {
            activity.contentResolver.query(uri, arrayOf(ContactsContract.Contacts.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) name = c.getString(0) ?: ""
            }
        }
        result.success(mapOf("contact" to uri.toString(), "name" to name))
        return true
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_CONTACT_PERM) return false
        val ok = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val go = afterPermission
        val no = afterPermissionDenied
        afterPermission = null
        afterPermissionDenied = null
        if (ok) go?.invoke() else no?.invoke()
        return true
    }

    private fun num(call: MethodCall, key: String): Long = (call.argument<Number>(key) ?: 0).toLong()

    private fun safeName(raw: String): String =
        raw.replace(Regex("[\\\\/:*?\"<>|%\\p{Cntrl}]"), " ").replace(Regex("\\s+"), " ").trim().trim('.').take(70).ifEmpty { "cut" }

    private fun setSource(ctx: Context, ex: MediaExtractor, uri: String) {
        if (uri.startsWith("content://") || uri.startsWith("file://")) ex.setDataSource(ctx, Uri.parse(uri), null)
        else ex.setDataSource(uri)
    }

    fun durationMs(ctx: Context, uri: String): Long {
        val r = android.media.MediaMetadataRetriever()
        try {
            if (uri.startsWith("content://") || uri.startsWith("file://")) r.setDataSource(ctx, Uri.parse(uri)) else r.setDataSource(uri)
            return r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
        } finally { runCatching { r.release() } }
    }

    // ---------------------------------------------------------------- cutting

    private fun cut(ctx: Context, uri: String, startMs: Long, endMs: Long, audioOnly: Boolean, fadeIn: Long, fadeOut: Long, name: String): File {
        require(endMs > startMs + 200) { "اختار مدى أطول من ٢٠٠ مللي ثانية" }
        val dir = File(ctx.cacheDir, "cuts").apply { mkdirs() }
        dir.listFiles()?.forEach { if (System.currentTimeMillis() - it.lastModified() > 3600_000) it.delete() }
        val base = safeName(name)
        if (fadeIn <= 0 && fadeOut <= 0) {
            val viaMuxer = runCatching { remux(ctx, uri, startMs, endMs, audioOnly, dir, base) }.getOrNull()
            if (viaMuxer != null) return viaMuxer
        }
        return viaFfmpeg(ctx, uri, startMs, endMs, audioOnly, fadeIn, fadeOut, dir, base)
    }

    private fun remux(ctx: Context, uri: String, startMs: Long, endMs: Long, audioOnly: Boolean, dir: File, base: String): File? {
        val ex = MediaExtractor()
        var muxer: MediaMuxer? = null
        var out: File? = null
        try {
            setSource(ctx, ex, uri)
            val picked = mutableListOf<Int>()
            val mimes = mutableListOf<String>()
            for (i in 0 until ex.trackCount) {
                val mime = ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: continue
                val isAudio = mime.startsWith("audio/")
                val isVideo = mime.startsWith("video/")
                if (!isAudio && !isVideo) continue
                if (audioOnly && !isAudio) continue
                picked.add(i); mimes.add(mime)
            }
            if (picked.isEmpty()) return null
            val hasVideo = mimes.any { it.startsWith("video/") }
            if (!hasVideo && mimes.size == 1 && mimes[0] == "audio/mpeg") return copyMp3(ex, picked[0], startMs, endMs, dir, base)
            val (format, ext) = when {
                mimes.all { it in MP4_OK } -> MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4 to (if (hasVideo) "mp4" else "m4a")
                mimes.all { it in WEBM_OK } -> MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM to "webm"
                else -> return null
            }
            out = File(dir, "$base.$ext")
            if (out.exists()) out.delete()
            val m = MediaMuxer(out.path, format)
            muxer = m
            val map = HashMap<Int, Int>()
            var bufSize = 2 shl 20
            for (i in picked) {
                val f = ex.getTrackFormat(i)
                map[i] = m.addTrack(f)
                if (f.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) bufSize = maxOf(bufSize, f.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                ex.selectTrack(i)
            }
            val startUs = startMs * 1000
            val endUs = endMs * 1000
            ex.seekTo(startUs, if (hasVideo) MediaExtractor.SEEK_TO_PREVIOUS_SYNC else MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            m.start()
            val buf = ByteBuffer.allocate(bufSize)
            val info = MediaCodec.BufferInfo()
            var base0 = -1L
            var wrote = 0
            while (true) {
                val size = ex.readSampleData(buf, 0)
                if (size < 0) break
                val t = ex.sampleTime
                if (t < 0 || t > endUs) break
                val track = map[ex.sampleTrackIndex]
                if (track != null) {
                    if (base0 < 0) base0 = t
                    info.offset = 0
                    info.size = size
                    info.presentationTimeUs = maxOf(0L, t - base0)
                    info.flags = if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                    m.writeSampleData(track, buf, info)
                    wrote++
                }
                ex.advance()
            }
            m.stop()
            m.release()
            muxer = null
            if (wrote == 0) { out.delete(); return null }
            return out
        } catch (e: Throwable) {
            runCatching { muxer?.release() }
            out?.delete()
            return null
        } finally {
            runCatching { ex.release() }
        }
    }

    /** MP3 frames are self-contained, so a cut is just the frames in range written one after another. */
    private fun copyMp3(ex: MediaExtractor, track: Int, startMs: Long, endMs: Long, dir: File, base: String): File? {
        val out = File(dir, "$base.mp3")
        if (out.exists()) out.delete()
        ex.selectTrack(track)
        ex.seekTo(startMs * 1000, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
        val buf = ByteBuffer.allocate(1 shl 16)
        var wrote = 0
        out.outputStream().use { o ->
            while (true) {
                val size = ex.readSampleData(buf, 0)
                if (size < 0) break
                val t = ex.sampleTime
                if (t < 0 || t > endMs * 1000) break
                o.write(buf.array(), 0, size)
                wrote++
                ex.advance()
            }
        }
        if (wrote == 0) { out.delete(); return null }
        return out
    }

    private fun ts(ms: Long) = String.format(java.util.Locale.US, "%.3f", ms / 1000.0)

    private fun viaFfmpeg(ctx: Context, uri: String, startMs: Long, endMs: Long, audioOnly: Boolean, fadeIn: Long, fadeOut: Long, dir: File, base: String): File {
        // ffmpeg reads a plain file, so a document/content source is copied once into the cache
        val (input, temp) = Ffmpeg.localInput(ctx, uri, dir)
        require(input.exists()) { "الملف الأصلي مش موجود" }
        val duration = (endMs - startMs)
        val fades = mutableListOf<String>()
        if (fadeIn > 0) fades.add("afade=t=in:st=0:d=${ts(minOf(fadeIn, duration))}")
        if (fadeOut > 0) fades.add("afade=t=out:st=${ts(maxOf(0L, duration - fadeOut))}:d=${ts(minOf(fadeOut, duration))}")
        val needAudioEncode = fades.isNotEmpty()
        try {
            val attempts = mutableListOf<Pair<String, List<String>>>()
            if (audioOnly) {
                val args = mutableListOf("-vn")
                if (needAudioEncode) args += listOf("-af", fades.joinToString(","))
                args += listOf("-c:a", "aac", "-b:a", "192k")
                attempts.add("m4a" to args)
                attempts.add("mp3" to (listOf("-vn") + (if (needAudioEncode) listOf("-af", fades.joinToString(",")) else emptyList()) + listOf("-c:a", "libmp3lame", "-b:a", "192k")))
            } else {
                val copyArgs = mutableListOf<String>()
                if (needAudioEncode) copyArgs += listOf("-c:v", "copy", "-af", fades.joinToString(","), "-c:a", "aac", "-b:a", "192k")
                else copyArgs += listOf("-c", "copy", "-avoid_negative_ts", "make_zero")
                attempts.add("mp4" to copyArgs)
                val enc = mutableListOf("-c:v", "mpeg4", "-q:v", "3")
                if (needAudioEncode) enc += listOf("-af", fades.joinToString(","))
                enc += listOf("-c:a", "aac", "-b:a", "192k")
                attempts.add("mp4" to enc)
            }
            var lastLog = ""
            for ((ext, extra) in attempts) {
                val out = File(dir, "$base.$ext")
                if (out.exists()) out.delete()
                val args = mutableListOf("-y", "-nostdin", "-ss", ts(startMs), "-to", ts(endMs), "-i", input.path)
                args.addAll(extra)
                args.add(out.path)
                val r = Ffmpeg.run(ctx, args)
                if (r.ok && out.exists() && out.length() > 0) return out
                lastLog = r.log
                out.delete()
                if (r.log.contains("CANNOT LINK", true)) break
            }
            error("تعذر القص: " + Ffmpeg.explain(lastLog))
        } finally {
            if (temp) input.delete()
        }
    }

    // ---------------------------------------------------------------- library

    fun saveToLibrary(runtime: DownloadRuntime, file: File, title: String, audio: Boolean, thumbnail: String?, label: String = "قص"): Map<String, Any?> {
        val size = file.length()
        val uri = runtime.publish(file, false, false, null, "")
        file.delete()
        val id = "cut-" + System.nanoTime()
        val row = JSONObject()
            .put("id", id).put("title", title).put("url", "local://$id").put("label", label).put("selector", "b")
            .put("audio", audio).put("createdAt", System.currentTimeMillis()).put("path", uri)
            .put("status", "done").put("progress", 1.0).put("afmt", "m4a").put("abr", 0).put("item", 0).put("bytes", size)
        if (!thumbnail.isNullOrEmpty()) row.put("thumbnail", thumbnail)
        // the rows and their event sink belong to the main thread: this runs on a pool thread
        MainThread.call { runtime.insert(listOf(row.toString()), true) }
        return mapOf("id" to id, "path" to uri)
    }

    // ---------------------------------------------------------------- ringtones

    private fun mimeFor(file: File) = when (file.extension.lowercase()) {
        "m4a", "mp4" -> "audio/mp4"
        "mp3" -> "audio/mpeg"
        "ogg", "opus" -> "audio/ogg"
        "webm" -> "audio/webm"
        else -> "audio/*"
    }

    private fun exportRingtone(ctx: Context, file: File, name: String, kind: String): Uri {
        val dirName = when (kind) {
            "notification" -> Environment.DIRECTORY_NOTIFICATIONS
            "alarm" -> Environment.DIRECTORY_ALARMS
            else -> Environment.DIRECTORY_RINGTONES
        }
        val display = safeName(name) + "." + file.extension
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, display)
            put(MediaStore.MediaColumns.TITLE, safeName(name))
            put(MediaStore.MediaColumns.MIME_TYPE, mimeFor(file))
            put(MediaStore.Audio.Media.IS_RINGTONE, kind == "ringtone")
            put(MediaStore.Audio.Media.IS_NOTIFICATION, kind == "notification")
            put(MediaStore.Audio.Media.IS_ALARM, kind == "alarm")
            put(MediaStore.Audio.Media.IS_MUSIC, false)
        }
        if (Build.VERSION.SDK_INT >= 29) {
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, "$dirName/ibetoo")
            values.put(MediaStore.MediaColumns.IS_PENDING, 1)
            val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = ctx.contentResolver.insert(collection, values) ?: error("تعذر إنشاء ملف النغمة")
            try {
                requireNotNull(ctx.contentResolver.openOutputStream(uri)).use { o -> file.inputStream().use { it.copyTo(o) } }
                ctx.contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            } catch (e: Throwable) {
                ctx.contentResolver.delete(uri, null, null)
                throw e
            }
            return uri
        }
        // Android 9: an app-owned folder needs no storage permission and can still be indexed
        val dir = ctx.getExternalFilesDir(dirName) ?: error("مفيش مساحة تخزين")
        dir.mkdirs()
        val target = File(dir, display)
        file.copyTo(target, overwrite = true)
        values.put(MediaStore.MediaColumns.DATA, target.absolutePath)
        return ctx.contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values) ?: error("تعذر تسجيل النغمة")
    }

    private fun setDefault(ctx: Context, uri: Uri, kind: String): Boolean {
        if (!Settings.System.canWrite(ctx)) return false
        val type = when (kind) {
            "notification" -> RingtoneManager.TYPE_NOTIFICATION
            "alarm" -> RingtoneManager.TYPE_ALARM
            else -> RingtoneManager.TYPE_RINGTONE
        }
        RingtoneManager.setActualDefaultRingtoneUri(ctx, type, uri)
        return true
    }
}
