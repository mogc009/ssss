package com.vidora.vidora

import android.content.Context
import android.os.SystemClock
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.net.URLEncoder
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction

/** File names, mime types and share-link rules (pure functions, mirrored in lib/core/engine/file_names.dart). */
object FileNames {
    private val EXTRA_MIME = mapOf(
        "apk" to "application/vnd.android.package-archive", "rar" to "application/vnd.rar", "7z" to "application/x-7z-compressed",
        "zip" to "application/zip", "pdf" to "application/pdf", "epub" to "application/epub+zip", "apks" to "application/octet-stream",
        "xapk" to "application/octet-stream", "iso" to "application/x-iso9660-image", "exe" to "application/vnd.microsoft.portable-executable",
        "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "tar" to "application/x-tar", "gz" to "application/gzip", "csv" to "text/csv", "json" to "application/json", "txt" to "text/plain",
    )
    private val EXTRA_EXT = mapOf(
        "application/vnd.android.package-archive" to "apk", "application/vnd.rar" to "rar", "application/x-rar-compressed" to "rar",
        "application/x-7z-compressed" to "7z", "application/zip" to "zip", "application/x-zip-compressed" to "zip",
        "application/pdf" to "pdf", "application/epub+zip" to "epub", "application/gzip" to "gz", "application/x-tar" to "tar",
        "application/vnd.microsoft.portable-executable" to "exe", "application/x-msdownload" to "exe",
    )

    /** RFC 6266 / 5987: filename*=UTF-8''%D8%.. wins over filename="..." . Null when the header names no file. */
    fun fromDisposition(header: String?): String? {
        if (header.isNullOrBlank()) return null
        val star = Regex("""filename\*\s*=\s*([^;]+)""", RegexOption.IGNORE_CASE).find(header)?.groupValues?.get(1)?.trim()
        if (star != null) {
            val m = Regex("""^([A-Za-z0-9._-]+)'[^']*'(.*)$""").find(star.trim('"'))
            if (m != null) {
                val decoded = runCatching { URLDecoder.decode(m.groupValues[2].replace("+", "%2B"), m.groupValues[1]) }.getOrNull()
                if (!decoded.isNullOrBlank()) return clean(decoded).ifEmpty { null }
            }
        }
        val quoted = Regex("""filename\s*=\s*"((?:[^"\\]|\\.)*)"""", RegexOption.IGNORE_CASE).find(header)?.groupValues?.get(1)
        val plain = Regex("""filename\s*=\s*([^;"]+)""", RegexOption.IGNORE_CASE).find(header)?.groupValues?.get(1)?.trim()
        var raw = (quoted?.replace(Regex("""\\(["\\])"""), "$1") ?: plain) ?: return null
        if (Regex("%[0-9A-Fa-f]{2}").containsMatchIn(raw)) raw = runCatching { URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8") }.getOrDefault(raw)
        return clean(fixLatin1(raw)).ifEmpty { null }
    }

    /** Servers often send UTF-8 bytes that were read as Latin-1: undo that when the result is valid UTF-8. */
    private fun fixLatin1(s: String): String {
        if (s.all { it.code < 0x80 } || s.any { it.code > 0xFF }) return s
        val decoder = Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
        return runCatching { decoder.decode(ByteBuffer.wrap(s.toByteArray(Charsets.ISO_8859_1))).toString() }.getOrDefault(s)
    }

    /** Last path segment of an address, or a name carried in the query (?filename=...). Empty when nothing sensible is there. */
    fun fromUrl(url: String): String {
        val u = runCatching { java.net.URI(url.trim()) }.getOrNull()
        val query = u?.rawQuery ?: url.substringAfter('?', "")
        for (key in listOf("filename", "file_name", "fname", "file", "name")) {
            val v = Regex("(?:^|&)$key=([^&]+)", RegexOption.IGNORE_CASE).find(query)?.groupValues?.get(1) ?: continue
            val decoded = runCatching { URLDecoder.decode(v, "UTF-8") }.getOrDefault(v)
            if (decoded.contains('.') && !decoded.startsWith("http")) return clean(decoded)
        }
        val path = (u?.rawPath ?: url.substringBefore('?')).trimEnd('/')
        val seg = path.substringAfterLast('/')
        if (seg.isBlank()) return ""
        val decoded = runCatching { URLDecoder.decode(seg.replace("+", "%2B"), "UTF-8") }.getOrDefault(seg)
        return clean(decoded)
    }

    fun clean(raw: String): String {
        var n = raw.substringAfterLast('/').substringAfterLast('\\')
        n = n.replace(Regex("[\\p{Cntrl}<>:\"|?*]"), " ").replace(Regex("\\s+"), " ").trim().trim('.')
        if (n.length > 120) {
            val ext = n.substringAfterLast('.', "")
            n = if (ext.isNotEmpty() && ext.length <= 8) n.take(110).trimEnd('.', ' ') + "." + ext else n.take(120)
        }
        return n
    }

    fun extOf(name: String): String {
        val e = name.substringAfterLast('.', "")
        return if (e.length in 1..8 && e.all { it.isLetterOrDigit() }) e.lowercase() else ""
    }

    fun extForMime(mime: String): String? {
        val m = mime.substringBefore(';').trim().lowercase()
        if (m.isEmpty() || m == "application/octet-stream" || m == "binary/octet-stream" || m == "text/html") return null
        return EXTRA_EXT[m] ?: MimeTypeMap.getSingleton().getExtensionFromMimeType(m)
    }

    fun mimeFor(name: String): String {
        val e = extOf(name)
        if (e.isEmpty()) return "application/octet-stream"
        return EXTRA_MIME[e] ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(e) ?: "application/octet-stream"
    }

    /** Adds the extension the mime type implies when the name has none. */
    fun ensureExt(name: String, mime: String): String {
        if (extOf(name).isNotEmpty()) return name
        val e = extForMime(mime) ?: return name
        return "${name.trimEnd('.')}.$e"
    }

    /** Short label shown on the row: PDF, ZIP, APK... */
    fun labelFor(name: String): String = extOf(name).uppercase().ifEmpty { "ملف" }

    fun isInterstitialHost(host: String): Boolean {
        val h = host.lowercase()
        return h == "drive.google.com" || h.endsWith(".google.com") && h.startsWith("drive.") || h == "docs.google.com" ||
            h == "drive.usercontent.google.com" || h.endsWith("mediafire.com")
    }
}

/** Google Drive, Dropbox and MediaFire share links: the direct address and the "can't scan for viruses" page. */
object DriveLink {
    private val FILE_ID = Regex("""drive\.google\.com/(?:file/d/|open\?id=|uc\?(?:[^#]*&)?id=)([A-Za-z0-9_-]{10,})""")

    fun normalize(url: String): String {
        val u = url.trim()
        val host = runCatching { java.net.URI(u).host }.getOrNull()?.lowercase() ?: return u
        if (host == "drive.google.com" && !u.contains("confirm=")) {
            FILE_ID.find(u)?.let { return "https://drive.usercontent.google.com/download?id=${it.groupValues[1]}&export=download&confirm=t" }
        }
        if (host.endsWith("dropbox.com") && !Regex("[?&]dl=1").containsMatchIn(u) && !host.startsWith("dl.")) {
            return when {
                Regex("[?&]dl=0").containsMatchIn(u) -> u.replace(Regex("([?&])dl=0"), "$1dl=1")
                u.contains('?') -> "$u&dl=1"
                else -> "$u?dl=1"
            }
        }
        return u
    }

    private fun attr(tag: String, name: String): String? {
        val m = Regex("""\b$name\s*=\s*(?:"([^"]*)"|'([^']*)')""", RegexOption.IGNORE_CASE).find(tag) ?: return null
        return unescape(m.groupValues[1].ifEmpty { m.groupValues[2] })
    }

    private fun unescape(s: String) = s.replace("&amp;", "&").replace("&quot;", "\"").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">")
    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
    private fun resolve(base: String, rel: String): String = runCatching { URL(URL(base), rel).toString() }.getOrDefault(rel)

    /** The address that really starts the download, found in the warning page the host serves instead of the file. */
    fun parseConfirm(html: String, baseUrl: String): String? {
        val tag = Regex("""<form[^>]*id=["']download-form["'][^>]*>""", RegexOption.IGNORE_CASE).find(html)
        if (tag != null) {
            val body = html.substring(tag.range.last + 1).substringBefore("</form>")
            val action = attr(tag.value, "action") ?: baseUrl
            val params = Regex("""<input[^>]*>""", RegexOption.IGNORE_CASE).findAll(body).mapNotNull { input ->
                val name = attr(input.value, "name") ?: return@mapNotNull null
                name to (attr(input.value, "value") ?: "")
            }.toList()
            if (params.isNotEmpty()) {
                val target = resolve(baseUrl, action)
                return target + (if (target.contains('?')) "&" else "?") + params.joinToString("&") { enc(it.first) + "=" + enc(it.second) }
            }
        }
        Regex("""href=["'](/uc\?export=download[^"']+)["']""").find(html)?.let { return resolve(baseUrl, unescape(it.groupValues[1])) }
        Regex("""href=["'](https?://download[0-9]*\.mediafire\.com/[^"']+)["']""").find(html)?.let { return unescape(it.groupValues[1]) }
        return null
    }
}

class FileResult(val name: String, val mime: String, val bytes: Long)

/** Direct HTTP download of any file with resume (HTTP Range), the browser's cookies and redirects handled by hand. */
object FileSaver {
    private const val MAX_REDIRECTS = 10

    private fun recoveryMarker(part: File) = android.util.AtomicFile(File(part.parentFile, part.name + ".finished"))

    /** A fully downloaded temporary file can be published after a process kill without a new request. */
    fun completed(part: File): FileResult? = runCatching {
        val info = JSONObject(String(recoveryMarker(part).readFully(), Charsets.UTF_8))
        val bytes = info.getLong("bytes")
        if (!part.isFile || bytes < 0 || part.length() != bytes) return null
        val name = FileNames.clean(info.getString("name"))
        if (name.isBlank()) return null
        FileResult(name, info.getString("mime"), bytes)
    }.getOrNull()

    private fun checkpoint(part: File, result: FileResult) {
        val file = recoveryMarker(part)
        val stream = file.startWrite()
        try {
            val payload = JSONObject().put("bytes", result.bytes).put("name", result.name).put("mime", result.mime)
            stream.write(payload.toString().toByteArray(Charsets.UTF_8))
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
    }

    private fun cookieHeader(url: String, jar: Map<String, String>): String? {
        val merged = LinkedHashMap<String, String>()
        runCatching { CookieManager.getInstance().getCookie(url) }.getOrNull()?.split(";")?.forEach { part ->
            val p = part.trim()
            val i = p.indexOf('=')
            if (i > 0) merged[p.substring(0, i)] = p.substring(i + 1)
        }
        merged.putAll(jar)
        return if (merged.isEmpty()) null else merged.entries.joinToString("; ") { it.key + "=" + it.value }
    }

    private fun collectCookies(conn: HttpURLConnection, jar: MutableMap<String, String>) {
        conn.headerFields.entries.filter { it.key != null && it.key.equals("Set-Cookie", true) }.flatMap { it.value }.forEach { line ->
            val pair = line.substringBefore(';')
            val i = pair.indexOf('=')
            if (i > 0) jar[pair.substring(0, i).trim()] = pair.substring(i + 1).trim()
        }
    }

    private fun open(url: String, ua: String, referer: String, jar: Map<String, String>, from: Long, validator: String?): HttpURLConnection {
        require(url.startsWith("http://") || url.startsWith("https://")) { "الرابط لازم يبدأ بـ http أو https" }
        return (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20000; readTimeout = 30000; instanceFollowRedirects = false
            setRequestProperty("User-Agent", ua)
            setRequestProperty("Accept", "*/*")
            setRequestProperty("Accept-Encoding", "identity")
            if (referer.startsWith("http")) setRequestProperty("Referer", referer)
            cookieHeader(url, jar)?.let { setRequestProperty("Cookie", it) }
            if (from > 0) {
                setRequestProperty("Range", "bytes=$from-")
                validator?.let { setRequestProperty("If-Range", it) }
            }
        }
    }

    private fun validator(conn: HttpURLConnection): String? =
        conn.getHeaderField("ETag")?.takeIf { it.startsWith('"') && it.endsWith('"') }
            ?: conn.getHeaderField("Last-Modified")?.takeIf { it.isNotBlank() }

    private fun readLimited(conn: HttpURLConnection, limit: Int): String {
        val out = java.io.ByteArrayOutputStream()
        conn.inputStream.use { input ->
            val buf = ByteArray(16384)
            while (out.size() < limit) {
                val n = input.read(buf)
                if (n < 0) break
                out.write(buf, 0, n)
            }
        }
        return out.toString("UTF-8")
    }

    /**
     * Downloads [job] into [part] (appending when it already holds the start of the file).
     * [cancelled] is polled while reading; [track] gets the live connection so a pause can close it.
     */
    fun download(
        ctx: Context, job: JSONObject, part: File,
        cancelled: () -> Boolean, track: (HttpURLConnection?) -> Unit,
        reserve: (alreadyHave: Long, total: Long) -> Unit,
        onMeta: (name: String, mime: String, total: Long) -> Unit, onProgress: (done: Long, total: Long) -> Unit,
    ): FileResult {
        val original = job.getString("url")
        var url = DriveLink.normalize(original)
        val ua = job.optString("ua").ifEmpty { DownloadRuntime.BROWSER_UA }
        val referer = job.optString("referer")
        val givenName = FileNames.clean(job.optString("name"))
        val givenMime = job.optString("mime").substringBefore(';').trim().lowercase()
        val jar = LinkedHashMap<String, String>()
        var confirmTries = 0
        var redirects = 0
        var restarts = 0
        val entity = File(part.parentFile, part.name + ".validator")
        while (true) {
            if (cancelled()) throw InterruptedException()
            val bytesOnDisk = if (part.isFile) part.length() else 0L
            val savedValidator = if (bytesOnDisk > 0) runCatching { entity.readText() }.getOrNull()?.trim()?.takeIf { it.isNotBlank() } else null
            // Without a stored validator, appending could mix two different versions of a file.
            val existing = if (savedValidator == null) 0L else bytesOnDisk
            val conn = open(url, ua, referer, jar, existing, savedValidator)
            track(conn)
            try {
                if (cancelled()) throw InterruptedException()
                val code = conn.responseCode
                collectCookies(conn, jar)
                if (code in 300..399 && code != 304) {
                    val location = conn.getHeaderField("Location") ?: throw IOException("HTTP error $code")
                    check(++redirects <= MAX_REDIRECTS) { "تحويلات كتير" }
                    url = URL(URL(url), location).toString()
                    conn.disconnect()
                    continue
                }
                if (code == 416) {
                    // The saved part does not fit the file any more: start over once.
                    if (existing == 0L || restarts++ >= 1) throw IOException("HTTP error 416")
                    if (!part.delete()) throw IOException("تعذّر إعادة بدء التحميل")
                    continue
                }
                if (code != 200 && code != 206) throw IOException("HTTP error $code")
                val ctype = (conn.contentType ?: "").substringBefore(';').trim().lowercase()
                val disposition = conn.getHeaderField("Content-Disposition")
                val html = ctype == "text/html" || ctype == "application/xhtml+xml"
                val host = URL(url).host.lowercase()
                if (html && disposition == null && FileNames.isInterstitialHost(host) && confirmTries < 4) {
                    val page = readLimited(conn, 600_000)
                    conn.disconnect()
                    val next = DriveLink.parseConfirm(page, url)
                        ?: jar.entries.firstOrNull { it.key.startsWith("download_warning") }?.let {
                            url + (if (url.contains('?')) "&" else "?") + "confirm=" + enc(it.value)
                        }
                        ?: throw IOException("الملف ده خاص أو محتاج تسجيل دخول")
                    confirmTries++
                    url = next
                    continue
                }
                if (html && disposition == null && givenMime != "text/html" && FileNames.extOf(givenName) != "html") {
                    throw IOException("الرابط ده رجّع صفحة ويب مش ملف، ممكن يكون محتاج تسجيل دخول")
                }
                val contentRange = conn.getHeaderField("Content-Range")
                val range = if (code == 206) QueuePolicy.partialRange(contentRange, existing) else null
                val responseValidator = validator(conn)
                if (code == 206 && (range == null || savedValidator != null && responseValidator != null && responseValidator != savedValidator)) {
                    if (existing == 0L || restarts++ >= 1) throw IOException("read error: نطاق الملف غير صالح")
                    if (!part.delete()) throw IOException("تعذّر إعادة بدء التحميل")
                    continue
                }
                val append = range != null && existing > 0
                val total = if (code == 206) {
                    contentRange?.substringAfter('/', "")?.trim()?.toLongOrNull() ?: -1L
                } else conn.contentLengthLong
                var name = FileNames.fromDisposition(disposition)
                    ?: givenName.ifEmpty { FileNames.fromUrl(url).ifEmpty { FileNames.fromUrl(original) } }
                name = name.ifEmpty { "download" }
                val resolvedMime = when {
                    ctype.isNotEmpty() && ctype != "application/octet-stream" && ctype != "binary/octet-stream" && !html -> ctype
                    givenMime.isNotEmpty() && givenMime != "application/octet-stream" -> givenMime
                    else -> FileNames.mimeFor(name)
                }
                name = FileNames.ensureExt(name, resolvedMime)
                val mime = if (resolvedMime == "application/octet-stream") FileNames.mimeFor(name) else resolvedMime
                reserve(bytesOnDisk, total)
                onMeta(name, mime, total)
                var done = if (append) existing else 0L
                var last = 0L
                val end = range?.last?.plus(1) ?: total
                conn.inputStream.use { input ->
                    FileOutputStream(part, append).use { out ->
                        // Opening in overwrite mode truncates first, before storing the new entity identity.
                        if (!append) {
                            recoveryMarker(part).delete()
                            entity.writeText(responseValidator.orEmpty())
                        } else if (responseValidator != null) entity.writeText(responseValidator)
                        val buf = ByteArray(65536)
                        while (true) {
                            if (cancelled()) throw InterruptedException()
                            val n = input.read(buf)
                            if (n < 0) break
                            if (end >= 0 && n > end - done) throw IOException("read error: حجم البيانات أكبر من الحجم المتوقع")
                            out.write(buf, 0, n)
                            done += n
                            val now = SystemClock.elapsedRealtime()
                            if (now - last >= 300) {
                                last = now
                                reserve(done, total)
                                onProgress(done, total)
                            }
                        }
                        if ((end < 0 || done == end) && (total < 0 || done == total)) out.fd.sync()
                    }
                }
                if ((end >= 0 && done != end) || (total >= 0 && done != total)) {
                    throw IOException("read error: الاتصال اتقطع قبل ما الملف يكتمل")
                }
                val result = FileResult(name, mime, done)
                checkpoint(part, result)
                onProgress(done, total)
                return result
            } finally {
                track(null)
                conn.disconnect()
            }
        }
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
}
