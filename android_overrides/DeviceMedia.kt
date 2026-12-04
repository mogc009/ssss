package com.vidora.vidora

import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.util.Size
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * On-device media manager: lists every audio/video file the phone has (MediaStore), makes thumbnails,
 * renames and deletes them. Files this app does not own need the user's consent, which Android asks for itself
 * (createWriteRequest / createDeleteRequest on 11+, the "recoverable" prompt on 10).
 */
@android.annotation.SuppressLint("NewApi")
object DeviceMedia {
    private const val REQ_PERM = 5721
    private const val REQ_GRANT = 5731
    private var pendingPerm: MethodChannel.Result? = null
    private const val MAX_THUMBNAILS = 240
    private const val THUMBNAIL_TTL_MS = 86_400_000L
    private val thumbnailWorkers = ThreadPoolExecutor(2, 2, 0L, TimeUnit.MILLISECONDS, ArrayBlockingQueue(48))
    private val thumbnailRequests = mutableMapOf<Pair<String, Boolean>, MutableList<MethodChannel.Result>>()
    private val thumbnailWrites = AtomicInteger()
    // Independent of the thumbnail and download pools. No background scans or persistent hashes.
    private val duplicateWorker = ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS, ArrayBlockingQueue(1))
    private val duplicateScans = mutableMapOf<String, AtomicBoolean>()

    private class Grant(val result: MethodChannel.Result, val deleteDirect: Boolean, val retry: () -> Any?)
    private var pendingGrant: Grant? = null

    private fun permissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= 33) arrayOf("android.permission.READ_MEDIA_AUDIO", "android.permission.READ_MEDIA_VIDEO")
        else arrayOf("android.permission.READ_EXTERNAL_STORAGE")

    private fun granted(ctx: Context) = permissions().all { ctx.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun handle(activity: Activity, runtime: DownloadRuntime, call: MethodCall, result: MethodChannel.Result) {
        when (call.argument<String>("op")) {
            "permission" -> result.success(granted(activity))
            "requestPermission" -> {
                if (granted(activity)) { result.success(true); return }
                pendingPerm?.success(false)
                pendingPerm = result
                activity.requestPermissions(permissions(), REQ_PERM)
            }
            "list" -> {
                if (!granted(activity)) { result.error("PERMISSION", "محتاج إذن الوصول للصوت والفيديو", null); return }
                val video = call.argument<String>("kind") == "video"
                runtime.background(result) { list(activity, video) }
            }
            "thumb" -> requestThumbnail(activity.applicationContext, call.argument<String>("uri")!!,
                call.argument<Boolean>("video") == true, result)
            "libraryDuplicates" -> {
                val token = call.argument<String>("token").orEmpty()
                val paths = call.argument<List<String>>("paths").orEmpty()
                if (token.isEmpty()) { result.error("INVALID_SCAN", "تعذّر بدء الفحص", null); return }
                startDuplicateScan(activity.applicationContext, token, paths, result)
            }
            "cancelLibraryDuplicates" -> {
                call.argument<String>("token")?.let { duplicateScans[it]?.set(true) }
                result.success(null)
            }
            "rename" -> {
                val uri = Uri.parse(call.argument<String>("uri")!!)
                val name = call.argument<String>("name") ?: ""
                withGrant(activity, runtime, result, uri, false) { rename(activity, uri, name) }
            }
            "delete" -> {
                val uri = Uri.parse(call.argument<String>("uri")!!)
                withGrant(activity, runtime, result, uri, true) { delete(activity, uri) }
            }
            else -> result.notImplemented()
        }
    }

    private data class ScanFile(val path: String, val size: Long, val device: Long, val inode: Long, val modified: Long) {
        fun sameSnapshot(stat: StructStat) =
            size == stat.st_size && device == stat.st_dev && inode == stat.st_ino && modified == stat.st_mtime
    }

    private fun openLocalMedia(ctx: Context, path: String): ParcelFileDescriptor? {
        val uri = Uri.parse(path)
        return when (uri.scheme) {
            "content" -> ctx.contentResolver.openFileDescriptor(uri, "r")
            "file" -> uri.path?.let { ParcelFileDescriptor.open(File(it), ParcelFileDescriptor.MODE_READ_ONLY) }
            null -> File(path).takeIf { it.isAbsolute }?.let {
                ParcelFileDescriptor.open(it, ParcelFileDescriptor.MODE_READ_ONLY)
            }
            else -> null
        }
    }

    private fun mediaSnapshot(ctx: Context, path: String): ScanFile? =
        openLocalMedia(ctx, path)?.use { fd ->
            val stat = Os.fstat(fd.fileDescriptor)
            if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_size <= 0) return@use null
            ScanFile(path, stat.st_size, stat.st_dev, stat.st_ino, stat.st_mtime)
        }

    private fun completeHash(ctx: Context, file: ScanFile, cancelled: AtomicBoolean): String? {
        val fd = openLocalMedia(ctx, file.path) ?: return null
        ParcelFileDescriptor.AutoCloseInputStream(fd).use { stream ->
            if (!file.sameSnapshot(Os.fstat(fd.fileDescriptor))) return null
            val digest = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(128 * 1024)
            var count = 0L
            while (!cancelled.get()) {
                val read = stream.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
                count += read
                if (count > file.size) return null
            }
            if (cancelled.get() || count != file.size || !file.sameSnapshot(Os.fstat(fd.fileDescriptor))) return null
            return android.util.Base64.encodeToString(digest.digest(), android.util.Base64.NO_WRAP)
        }
    }

    private fun startDuplicateScan(ctx: Context, token: String, paths: List<String>, result: MethodChannel.Result) {
        if (duplicateScans.containsKey(token)) {
            result.error("BUSY", "الفحص شغّال بالفعل", null)
            return
        }
        val cancelled = AtomicBoolean(false)
        duplicateScans[token] = cancelled
        try {
            duplicateWorker.execute {
                try {
                    android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND)
                    var unreadable = 0
                    val sameSizes = linkedMapOf<Long, MutableList<ScanFile>>()
                    val physicalFiles = hashSetOf<Pair<Long, Long>>()
                    for (path in paths.distinct()) {
                        if (cancelled.get()) break
                        val file = runCatching { mediaSnapshot(ctx, path) }.getOrNull()
                        if (file == null) unreadable++
                        else if (physicalFiles.add(file.device to file.inode)) {
                            sameSizes.getOrPut(file.size) { mutableListOf() }.add(file)
                        }
                    }
                    val groups = mutableListOf<List<String>>()
                    for (candidates in sameSizes.values) {
                        if (cancelled.get()) break
                        if (candidates.size < 2) continue
                        val sameContent = linkedMapOf<String, MutableList<String>>()
                        for (file in candidates) {
                            if (cancelled.get()) break
                            val hash = runCatching { completeHash(ctx, file, cancelled) }.getOrNull()
                            if (hash == null) unreadable++
                            else sameContent.getOrPut(hash) { mutableListOf() }.add(file.path)
                        }
                        groups.addAll(sameContent.values.filter { it.size > 1 })
                    }
                    MainThread.post {
                        duplicateScans.remove(token)
                        result.success(mapOf("groups" to if (cancelled.get()) emptyList<List<String>>() else groups,
                            "unreadable" to unreadable, "cancelled" to cancelled.get()))
                    }
                } catch (e: Exception) {
                    MainThread.post {
                        duplicateScans.remove(token)
                        result.error("SCAN", "تعذّر فحص الملفات", null)
                    }
                }
            }
        } catch (e: RejectedExecutionException) {
            duplicateScans.remove(token)
            result.error("BUSY", "فيه فحص تاني شغّال، جرّب بعد شوية", null)
        }
    }

    /** Runs [op] in the background; when Android refuses for lack of ownership, asks the user once and continues. */
    private fun withGrant(activity: Activity, runtime: DownloadRuntime, result: MethodChannel.Result, uri: Uri, delete: Boolean, op: () -> Any?) {
        runtime.pool.execute {
            try {
                val v = op()
                MainThread.post { result.success(v) }
            } catch (e: SecurityException) {
                MainThread.post {
                    try {
                        val sender = when {
                            Build.VERSION.SDK_INT >= 30 -> (if (delete) MediaStore.createDeleteRequest(activity.contentResolver, listOf(uri))
                                else MediaStore.createWriteRequest(activity.contentResolver, listOf(uri))).intentSender
                            Build.VERSION.SDK_INT == 29 && e is RecoverableSecurityException -> e.userAction.actionIntent.intentSender
                            else -> throw e
                        }
                        pendingGrant?.result?.error("BUSY", "عملية تانية مستنية موافقتك", null)
                        pendingGrant = Grant(result, delete && Build.VERSION.SDK_INT >= 30, op)
                        activity.startIntentSenderForResult(sender, REQ_GRANT, null, 0, 0, 0)
                    } catch (t: Throwable) {
                        result.error("ENGINE", "مفيش صلاحية على الملف ده", null)
                    }
                }
            } catch (e: Throwable) {
                MainThread.post { result.error("ENGINE", runtime.describe(e), null) }
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQ_GRANT) return false
        val g = pendingGrant ?: return true
        pendingGrant = null
        if (resultCode != Activity.RESULT_OK) { g.result.error("DENIED", "اتلغت الموافقة", null); return true }
        if (g.deleteDirect) { g.result.success(true); return true } // the system already deleted it
        Thread {
            try {
                val v = g.retry()
                MainThread.post { g.result.success(v) }
            } catch (e: Throwable) {
                MainThread.post { g.result.error("ENGINE", e.message ?: "تعذر تنفيذ العملية", null) }
            }
        }.start()
        return true
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_PERM) return false
        val r = pendingPerm ?: return true
        pendingPerm = null
        r.success(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
        return true
    }

    private fun list(ctx: Context, video: Boolean): List<Map<String, Any?>> {
        val collection = if (Build.VERSION.SDK_INT >= 29)
            (if (video) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL) else MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL))
        else (if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)
        val cols = mutableListOf(
            MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.TITLE,
            MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DATE_MODIFIED, MediaStore.MediaColumns.MIME_TYPE,
            "duration"
        )
        if (video) { cols.add(MediaStore.MediaColumns.WIDTH); cols.add(MediaStore.MediaColumns.HEIGHT) }
        if (Build.VERSION.SDK_INT >= 29) cols.add(MediaStore.MediaColumns.RELATIVE_PATH) else cols.add(MediaStore.MediaColumns.DATA)
        val out = ArrayList<Map<String, Any?>>()
        ctx.contentResolver.query(collection, cols.toTypedArray(), null, null, "${MediaStore.MediaColumns.DATE_MODIFIED} DESC")?.use { c ->
            val iId = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val iName = c.getColumnIndexOrThrow(MediaStore.MediaColumns.DISPLAY_NAME)
            val iTitle = c.getColumnIndexOrThrow(MediaStore.MediaColumns.TITLE)
            val iSize = c.getColumnIndexOrThrow(MediaStore.MediaColumns.SIZE)
            val iDate = c.getColumnIndexOrThrow(MediaStore.MediaColumns.DATE_MODIFIED)
            val iMime = c.getColumnIndexOrThrow(MediaStore.MediaColumns.MIME_TYPE)
            val iDur = c.getColumnIndexOrThrow("duration")
            val iW = if (video) c.getColumnIndexOrThrow(MediaStore.MediaColumns.WIDTH) else -1
            val iH = if (video) c.getColumnIndexOrThrow(MediaStore.MediaColumns.HEIGHT) else -1
            val iPath = c.getColumnIndexOrThrow(if (Build.VERSION.SDK_INT >= 29) MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA)
            while (c.moveToNext() && out.size < 8000) {
                val size = c.getLong(iSize)
                if (size <= 0) continue
                val id = c.getLong(iId)
                var folder = c.getString(iPath) ?: ""
                if (Build.VERSION.SDK_INT < 29) folder = folder.substringBeforeLast('/', "").substringAfterLast('/')
                else folder = folder.trimEnd('/')
                out.add(
                    mapOf(
                        "uri" to ContentUris.withAppendedId(collection, id).toString(),
                        "name" to (c.getString(iName) ?: ""),
                        "title" to (c.getString(iTitle) ?: ""),
                        "size" to size,
                        "modified" to c.getLong(iDate) * 1000,
                        "mime" to (c.getString(iMime) ?: ""),
                        "durationMs" to c.getLong(iDur),
                        "width" to if (iW >= 0) c.getInt(iW) else 0,
                        "height" to if (iH >= 0) c.getInt(iH) else 0,
                        "folder" to folder,
                    )
                )
            }
        }
        return out
    }

    private fun requestThumbnail(ctx: Context, uri: String, video: Boolean, result: MethodChannel.Result) {
        // MethodChannel handlers and callbacks both use the main thread. Workers only decode and read/write files.
        val request = uri to video
        thumbnailRequests[request]?.let { it.add(result); return }
        thumbnailRequests[request] = mutableListOf(result)
        try {
            thumbnailWorkers.execute {
                val bytes = runCatching { thumbnail(ctx, uri, video) }.getOrNull()
                MainThread.post { thumbnailRequests.remove(request)?.forEach { it.success(bytes) } }
            }
        } catch (_: RejectedExecutionException) {
            thumbnailRequests.remove(request)
            result.success(null)
        }
    }

    private fun mediaUri(uri: String): Uri = if (uri.startsWith("/")) Uri.fromFile(File(uri)) else Uri.parse(uri)

    private fun sourceStamp(ctx: Context, uri: Uri): String {
        if (uri.scheme == "file") {
            val path = uri.path ?: return ""
            val file = File(path)
            return "${file.length()}:${file.lastModified()}"
        }
        val columns = if (uri.authority == "media") {
            arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DATE_MODIFIED)
        } else {
            arrayOf(DocumentsContract.Document.COLUMN_SIZE, DocumentsContract.Document.COLUMN_LAST_MODIFIED)
        }
        return runCatching {
            ctx.contentResolver.query(uri, columns, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) columns.joinToString(":") { column ->
                    val index = cursor.getColumnIndex(column)
                    if (index < 0 || cursor.isNull(index)) "" else cursor.getString(index)
                } else ""
            }
        }.getOrNull().orEmpty()
    }

    private fun thumbnail(ctx: Context, uri: String, video: Boolean): ByteArray? {
        val source = mediaUri(uri)
        if (!video) return decodeThumb(ctx, source, false)
        val identity = "$uri\n${sourceStamp(ctx, source)}"
        val key = MessageDigest.getInstance("SHA-256").digest(identity.toByteArray()).joinToString("") { "%02x".format(it) }
        val folder = File(ctx.cacheDir, "video-thumbnails").apply { mkdirs() }
        val cached = File(folder, "$key.jpg")
        if (cached.isFile && System.currentTimeMillis() - cached.lastModified() in 0L until THUMBNAIL_TTL_MS) {
            runCatching { cached.readBytes() }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { return it }
        }
        val image = decodeThumb(ctx, source, true) ?: return null
        runCatching {
            val temp = File.createTempFile(key, ".tmp", folder)
            try { temp.writeBytes(image); temp.renameTo(cached) } finally { temp.delete() }
            if (thumbnailWrites.getAndIncrement() % 16 == 0) {
                folder.listFiles()?.filter { it.extension == "jpg" }?.sortedByDescending { it.lastModified() }
                    ?.drop(MAX_THUMBNAILS)?.forEach { it.delete() }
            }
        }
        return image
    }

    private fun decodeThumb(ctx: Context, u: Uri, video: Boolean): ByteArray? {
        var bmp: Bitmap? = null
        if (Build.VERSION.SDK_INT >= 29) bmp = runCatching { ctx.contentResolver.loadThumbnail(u, Size(256, 256), null) }.getOrNull()
        if (bmp == null && video) {
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(ctx, u)
                bmp = r.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 256, 256)
            } catch (_: Throwable) {
            } finally { runCatching { r.release() } }
        }
        val b = bmp ?: return null
        val o = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG, 80, o)
        b.recycle()
        return o.toByteArray()
    }

    private fun rename(ctx: Context, uri: Uri, newBase: String): String {
        val old = ctx.contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: throw IllegalStateException("الملف مش موجود")
        val ext = old.substringAfterLast('.', "")
        val base = newBase.replace(Regex("[\\\\/:*?\"<>|\\n\\r]"), " ").replace(Regex("\\s+"), " ").trim().trimEnd('.')
        require(base.isNotEmpty()) { "اكتب اسم" }
        val full = if (ext.isEmpty() || base.endsWith(".$ext", true)) base else "$base.$ext"
        if (full == old) return uri.toString()
        val n = try {
            ctx.contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, full) }, null, null)
        } catch (e: IllegalArgumentException) {
            throw IllegalStateException("الاسم ده مستخدم أو فيه رموز غير مسموحة")
        }
        check(n > 0) { "تعذر تغيير الاسم" }
        return uri.toString()
    }

    private fun delete(ctx: Context, uri: Uri): Boolean {
        check(ctx.contentResolver.delete(uri, null, null) > 0) { "تعذر حذف الملف" }
        return true
    }
}
