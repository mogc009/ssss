package com.vidora.vidora

import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File

/** Sharing, renaming and saving copies of downloaded media. Files are content:// uris (MediaStore or a chosen folder). */
object ShareTools {
    private val iconCache = HashMap<String, ByteArray>()
    private val pinned = listOf(
        "com.whatsapp", "com.whatsapp.w4b", "com.facebook.orca", "org.telegram.messenger", "org.thunderdog.challegram",
        "com.instagram.android", "com.facebook.katana", "com.google.android.gm", "com.twitter.android", "com.snapchat.android",
    )

    private fun mimeOf(ctx: Context, uri: Uri, audio: Boolean): String {
        ctx.contentResolver.getType(uri)?.takeIf { it.contains('/') && it != "application/octet-stream" }?.let { return it }
        val ext = MimeTypeMap.getFileExtensionFromUrl(uri.toString()).lowercase()
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let { return it }
        return if (audio) "audio/*" else "video/*"
    }

    /** A path that is not a content uri is copied into the cache and shared through the existing file provider. */
    private fun shareable(ctx: Context, raw: String): Uri {
        if (raw.startsWith("content://")) return Uri.parse(raw)
        val file = if (raw.startsWith("file://")) File(Uri.parse(raw).path ?: raw) else File(raw)
        require(file.exists()) { "الملف مش موجود" }
        val dir = File(ctx.cacheDir, "updates/share").apply { mkdirs() }
        val copy = File(dir, file.name)
        if (!copy.exists() || copy.length() != file.length()) file.copyTo(copy, overwrite = true)
        return FileProvider.getUriForFile(ctx, ctx.packageName + ".updates", copy)
    }

    private fun iconBytes(ctx: Context, info: ResolveInfo): ByteArray {
        val key = info.activityInfo.packageName
        iconCache[key]?.let { return it }
        val d = info.loadIcon(ctx.packageManager)
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(canvas)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray().also { iconCache[key] = it }
    }

    /** Apps that accept this kind of file, the usual messengers first. */
    fun apps(ctx: Context, firstPath: String, audio: Boolean): List<Map<String, Any?>> {
        val mime = mimeOf(ctx, Uri.parse(firstPath), audio)
        val probe = Intent(Intent.ACTION_SEND).setType(mime)
        val found = ctx.packageManager.queryIntentActivities(probe, PackageManager.MATCH_DEFAULT_ONLY)
            .filter { it.activityInfo.packageName != ctx.packageName }
        // one entry per package (some apps list several share targets: keep the first)
        val perPackage = LinkedHashMap<String, ResolveInfo>()
        for (r in found) perPackage.putIfAbsent(r.activityInfo.packageName, r)
        val ordered = perPackage.values.sortedWith(compareBy({ val i = pinned.indexOf(it.activityInfo.packageName); if (i < 0) 999 else i },
            { it.loadLabel(ctx.packageManager).toString().lowercase() }))
        return ordered.map {
            mapOf(
                "pkg" to it.activityInfo.packageName,
                "cls" to it.activityInfo.name,
                "label" to it.loadLabel(ctx.packageManager).toString(),
                "icon" to iconBytes(ctx, it),
                "pinned" to (pinned.contains(it.activityInfo.packageName)),
            )
        }
    }

    /** Sends the files to one app (pkg+cls) or opens the system chooser when pkg is empty. */
    fun send(ctx: Context, paths: List<String>, audio: Boolean, pkg: String?, cls: String?, title: String) {
        val uris = ArrayList<Uri>(paths.map { shareable(ctx, it) })
        val mime = if (uris.size == 1) mimeOf(ctx, uris[0], audio) else if (audio) "audio/*" else "*/*"
        val intent = if (uris.size == 1)
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
        else
            Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        intent.setType(mime).putExtra(Intent.EXTRA_TITLE, title).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (!pkg.isNullOrEmpty() && !cls.isNullOrEmpty()) {
            intent.component = ComponentName(pkg, cls)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            for (u in uris) ctx.grantUriPermission(pkg, u, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            ctx.startActivity(intent)
        } else {
            val chooser = Intent.createChooser(intent, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(chooser)
        }
    }

    private fun displayName(ctx: Context, uri: Uri): String? =
        ctx.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    private fun clean(name: String) = name.replace(Regex("[\\\\/:*?\"<>|\\n\\r]"), " ").replace(Regex("\\s+"), " ").trim().trimEnd('.')

    /** Renames the file keeping its extension. Returns the file's uri after the rename (it can change). */
    fun rename(ctx: Context, uriStr: String, newBase: String): String {
        val uri = Uri.parse(uriStr)
        val old = displayName(ctx, uri) ?: throw IllegalStateException("الملف مش موجود")
        val ext = old.substringAfterLast('.', "")
        val base = clean(newBase)
        require(base.isNotEmpty()) { "اكتب اسم" }
        val full = if (ext.isEmpty() || base.endsWith(".$ext", true)) base else "$base.$ext"
        if (full == old) return uriStr
        if (DocumentsContract.isDocumentUri(ctx, uri)) {
            val renamed = try { DocumentsContract.renameDocument(ctx.contentResolver, uri, full) } catch (e: Exception) { null }
            return renamed?.toString() ?: throw IllegalStateException("تعذر تغيير الاسم")
        }
        val n = try {
            ctx.contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, full) }, null, null)
        } catch (e: SecurityException) {
            throw IllegalStateException("مفيش صلاحية لتغيير اسم الملف ده")
        } catch (e: IllegalArgumentException) {
            throw IllegalStateException("الاسم ده مستخدم أو فيه رموز غير مسموحة")
        }
        check(n > 0) { "تعذر تغيير الاسم" }
        return uriStr
    }

    /** Copies the file to the public Download/ibetoo folder. Returns the new uri. */
    fun saveCopy(ctx: Context, uriStr: String, audio: Boolean): String {
        require(Build.VERSION.SDK_INT >= 29) { "الحفظ في التنزيلات محتاج أندرويد 10 أو أحدث" }
        val uri = Uri.parse(uriStr)
        val name = displayName(ctx, uri) ?: "ibetoo"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeOf(ctx, uri, audio))
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/ibetoo")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val target = requireNotNull(ctx.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)) { "تعذر الحفظ" }
        try {
            requireNotNull(ctx.contentResolver.openInputStream(uri)).use { input ->
                requireNotNull(ctx.contentResolver.openOutputStream(target)).use { out -> input.copyTo(out, 1 shl 16) }
            }
            ctx.contentResolver.update(target, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Throwable) {
            ctx.contentResolver.delete(target, null, null)
            throw e
        }
        return target.toString()
    }
}
