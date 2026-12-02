package com.vidora.vidora

import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.mozilla.geckoview.WebResponse
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Browser downloads. GeckoView hands the response to onExternalResponse; we emit 'webdl' and keep the response
 * (body unread) until Dart calls acceptDownload / rejectDownload (60 s timeout = reject). On accept the body is
 * streamed in 512 KB chunks into DownloadRuntime.saveBytes, with 'dlprogress' events. Works for cookie-protected
 * links (the response already belongs to the authenticated session) and blob:/data: URLs.
 */
object GeckoDownloads {
    private class Pending(val tabId: String, val response: WebResponse, val name: String, val mime: String, val size: Long)
    private val pending = HashMap<String, Pending>()
    private val ui = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()

    private fun header(r: WebResponse, key: String): String? =
        r.headers.entries.firstOrNull { it.key.equals(key, true) }?.value

    fun offer(tabId: String, r: WebResponse) {
        val id = UUID.randomUUID().toString()
        val mime = (header(r, "content-type") ?: "application/octet-stream").substringBefore(';').trim().lowercase()
        val name = FileNames.ensureExt(
            FileNames.clean(FileNames.fromDisposition(header(r, "content-disposition")) ?: FileNames.fromUrl(r.uri)).ifEmpty { "download" }, mime)
        val size = header(r, "content-length")?.trim()?.toLongOrNull() ?: -1L
        pending[id] = Pending(tabId, r, name, mime, size)
        GeckoPlugin.emit(mapOf("type" to "webdl", "tabId" to tabId, "downloadId" to id, "url" to r.uri,
            "filename" to name, "mime" to mime, "size" to size))
        ui.postDelayed({ if (pending.containsKey(id)) reject(id) }, 60_000)
    }

    fun reject(id: String) {
        val p = pending.remove(id) ?: return
        try { p.response.body?.close() } catch (_: Throwable) {}
    }

    fun dropTab(tabId: String) { pending.entries.filter { it.value.tabId == tabId }.map { it.key }.forEach { reject(it) } }

    /** Returns false when the id is unknown/expired. */
    fun accept(id: String, filename: String?): Boolean {
        val p = pending.remove(id) ?: return false
        val name = FileNames.ensureExt(FileNames.clean(filename ?: p.name).ifEmpty { p.name }, p.mime)
        pool.execute { stream(id, p, name) }
        return true
    }

    private fun stream(id: String, p: Pending, name: String) {
        val rt = DownloadRuntime.get(GeckoPlugin.activity.applicationContext)
        var got = 0L
        var last = 0L
        fun ev(done: Boolean, row: String?, err: String?) = GeckoPlugin.emit(mapOf("type" to "dlprogress", "tabId" to p.tabId, "downloadId" to id,
            "filename" to name, "received" to got, "total" to p.size, "done" to done, "rowId" to row, "error" to err))
        try {
            val body = p.response.body ?: error("لا توجد بيانات")
            ev(false, null, null)
            body.use { input ->
                val buf = ByteArray(512 * 1024)
                var first = true
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    if (n == 0) continue
                    rt.saveBytes(name, p.mime, Base64.encodeToString(buf, 0, n, Base64.NO_WRAP), !first, false, id)
                    first = false
                    got += n
                    val now = System.currentTimeMillis()
                    if (now - last > 300) { last = now; ev(false, null, null) }
                }
                if (first) error("الملف فاضي")
            }
            val row = rt.saveBytes(name, p.mime, "", true, true, id)
            ev(true, row, null)
        } catch (t: Throwable) {
            ev(true, null, t.message ?: t.toString())
        }
    }
}
