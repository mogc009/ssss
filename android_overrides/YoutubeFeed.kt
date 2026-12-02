package com.vidora.vidora

import android.content.Context
import android.webkit.CookieManager
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Native YouTube feed for the in-app YouTube tab: home, subscriptions, channels and search,
 * fetched through the same JSON API the website uses, with the person's cookies when signed in.
 */
object YoutubeFeed {
    private const val ORIGIN = "https://www.youtube.com"
    private const val UA = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"
    private const val PREFS = "yt_auth"

    private fun prefs(ctx: Context) = ctx.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ------------------------------------------------------------------ account
    private fun cookieValue(cookies: String, name: String): String? =
        cookies.split(";").map { it.trim() }.firstOrNull { it.startsWith("$name=") }?.substringAfter("=")

    /** Copies the cookies of the sign-in page (WebView store) into private prefs. True when signed in. */
    fun saveCookies(ctx: Context): Boolean {
        val cm = CookieManager.getInstance()
        val merged = LinkedHashMap<String, String>()
        for (site in listOf("https://www.youtube.com", "https://accounts.google.com", "https://www.google.com", "https://m.youtube.com")) {
            val raw = cm.getCookie(site) ?: continue
            for (part in raw.split(";")) {
                val p = part.trim()
                val i = p.indexOf('=')
                if (i > 0) merged[p.substring(0, i)] = p.substring(i + 1)
            }
        }
        val signed = merged.containsKey("SAPISID") || merged.containsKey("__Secure-3PAPISID")
        if (signed) prefs(ctx).edit().putString("cookies", merged.entries.joinToString("; ") { it.key + "=" + it.value }).apply()
        return signed
    }

    fun signedIn(ctx: Context): Boolean = !prefs(ctx).getString("cookies", null).isNullOrEmpty()

    fun signOut(ctx: Context) {
        prefs(ctx).edit().clear().apply()
        runCatching {
            CookieManager.getInstance().removeAllCookies(null)
            CookieManager.getInstance().flush()
        }
    }

    private fun sapisidHash(cookies: String): String? {
        val sid = cookieValue(cookies, "SAPISID") ?: cookieValue(cookies, "__Secure-3PAPISID") ?: return null
        val ts = System.currentTimeMillis() / 1000
        val digest = MessageDigest.getInstance("SHA-1").digest("$ts $sid $ORIGIN".toByteArray())
        return "SAPISIDHASH ${ts}_" + digest.joinToString("") { "%02x".format(it) }
    }

    // ------------------------------------------------------------------ requests
    private fun call(ctx: Context, endpoint: String, body: JSONObject, auth: Boolean): JSONObject {
        val client = JSONObject().put("clientName", "WEB").put("clientVersion", "2.20250101.01.00").put("hl", "ar").put("gl", "EG")
        body.put("context", JSONObject().put("client", client))
        val conn = (URL("$ORIGIN/youtubei/v1/$endpoint?prettyPrint=false").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"; connectTimeout = 8000; readTimeout = 12000; doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("User-Agent", UA)
            setRequestProperty("Accept-Language", "ar,en;q=0.8")
            setRequestProperty("Origin", ORIGIN)
            setRequestProperty("X-Youtube-Client-Name", "1")
            setRequestProperty("X-Youtube-Client-Version", "2.20250101.01.00")
            if (auth) {
                val cookies = prefs(ctx).getString("cookies", null)
                if (!cookies.isNullOrEmpty()) {
                    setRequestProperty("Cookie", cookies)
                    sapisidHash(cookies)?.let {
                        setRequestProperty("Authorization", it)
                        setRequestProperty("X-Origin", ORIGIN)
                        setRequestProperty("X-Goog-AuthUser", "0")
                    }
                }
            }
        }
        try {
            conn.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = conn.responseCode
            // an expired session answers 401/403 (or bounces to a login page): the app asks for a new sign-in
            if (auth && (code == 401 || code == 403)) throw IllegalStateException("AUTH " + code)
            check(code == 200) { "HTTP " + code }
            return JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
        } finally {
            conn.disconnect()
        }
    }

    // ------------------------------------------------------------------ parsing (defensive)
    private fun text(o: JSONObject?): String {
        if (o == null) return ""
        o.optString("simpleText").takeIf { it.isNotEmpty() }?.let { return it }
        o.optString("content").takeIf { it.isNotEmpty() }?.let { return it }
        val runs = o.optJSONArray("runs") ?: return ""
        return (0 until runs.length()).joinToString("") { runs.optJSONObject(it)?.optString("text") ?: "" }
    }

    private fun seconds(t: String?): Int {
        if (t.isNullOrBlank()) return 0
        val parts = t.trim().split(":").mapNotNull { it.toIntOrNull() }
        if (parts.isEmpty() || parts.size != t.trim().split(":").size) return 0
        return parts.fold(0) { acc, n -> acc * 60 + n }
    }

    private fun video(id: String, title: String, channel: String, channelId: String, views: String, published: String, dur: Int, thumb: String?): JSONObject =
        JSONObject().put("kind", "video").put("id", id).put("title", title).put("channel", channel).put("channelId", channelId)
            .put("views", views).put("published", published).put("duration", dur)
            .put("thumbnail", thumb ?: "https://i.ytimg.com/vi/$id/mqdefault.jpg")

    private fun lastThumb(o: JSONObject?): String? {
        val arr = o?.optJSONArray("thumbnails") ?: return null
        val url = arr.optJSONObject(arr.length() - 1)?.optString("url") ?: return null
        return if (url.startsWith("//")) "https:$url" else url
    }

    private fun parseVideoRenderer(v: JSONObject): JSONObject? {
        val id = v.optString("videoId")
        if (id.isEmpty()) return null
        val owner = v.optJSONObject("ownerText") ?: v.optJSONObject("shortBylineText") ?: v.optJSONObject("longBylineText")
        val channelId = owner?.optJSONArray("runs")?.optJSONObject(0)?.optJSONObject("navigationEndpoint")?.optJSONObject("browseEndpoint")?.optString("browseId") ?: ""
        val lenText = text(v.optJSONObject("lengthText")).ifEmpty {
            val ov = v.optJSONArray("thumbnailOverlays")
            var t = ""
            if (ov != null) for (i in 0 until ov.length()) {
                val r = ov.optJSONObject(i)?.optJSONObject("thumbnailOverlayTimeStatusRenderer")
                if (r != null) { t = text(r.optJSONObject("text")); break }
            }
            t
        }
        return video(
            id, text(v.optJSONObject("title")).ifEmpty { text(v.optJSONObject("headline")) }, text(owner), channelId,
            text(v.optJSONObject("shortViewCountText")).ifEmpty { text(v.optJSONObject("viewCountText")) },
            text(v.optJSONObject("publishedTimeText")), seconds(lenText), lastThumb(v.optJSONObject("thumbnail"))
        )
    }

    private fun parseLockup(l: JSONObject): JSONObject? {
        if (l.optString("contentType") != "LOCKUP_CONTENT_TYPE_VIDEO") return null
        val id = l.optString("contentId")
        if (id.isEmpty()) return null
        val meta = l.optJSONObject("metadata")?.optJSONObject("lockupMetadataViewModel")
        val title = text(meta?.optJSONObject("title"))
        val rows = meta?.optJSONObject("metadata")?.optJSONObject("contentMetadataViewModel")?.optJSONArray("metadataRows")
        var channel = ""
        var views = ""
        var published = ""
        if (rows != null) for (i in 0 until rows.length()) {
            val parts = rows.optJSONObject(i)?.optJSONArray("metadataParts") ?: continue
            val texts = (0 until parts.length()).map { text(parts.optJSONObject(it)?.optJSONObject("text")) }
            if (i == 0 && channel.isEmpty()) channel = texts.firstOrNull() ?: ""
            else if (texts.isNotEmpty()) { views = texts[0]; published = texts.getOrNull(1) ?: "" }
        }
        var dur = 0
        val sources = l.optJSONObject("contentImage")?.optJSONObject("thumbnailViewModel")
        val overlays = sources?.optJSONArray("overlays")
        if (overlays != null) for (i in 0 until overlays.length()) {
            val badges = overlays.optJSONObject(i)?.optJSONObject("thumbnailBottomOverlayViewModel")?.optJSONArray("badges") ?: continue
            for (k in 0 until badges.length()) {
                val t = badges.optJSONObject(k)?.optJSONObject("thumbnailBadgeViewModel")?.optString("text") ?: ""
                if (seconds(t) > 0) dur = seconds(t)
            }
        }
        val src = sources?.optJSONObject("image")?.optJSONArray("sources")
        val thumb = src?.optJSONObject(src.length() - 1)?.optString("url")
        return video(id, title, channel, "", views, published, dur, thumb)
    }

    private fun playlist(id: String, title: String, channel: String, count: String, thumb: String?): JSONObject =
        JSONObject().put("kind", "playlist").put("id", id).put("title", title).put("channel", channel).put("count", count)
            .put("thumbnail", thumb ?: "")

    private fun parsePlaylist(p: JSONObject): JSONObject? {
        val id = p.optString("playlistId")
        if (id.isEmpty()) return null
        val thumbs = p.optJSONArray("thumbnails")?.optJSONObject(0) ?: p.optJSONObject("thumbnail")
        val count = p.optString("videoCount").ifEmpty { text(p.optJSONObject("videoCountText")) }
        return playlist(id, text(p.optJSONObject("title")), text(p.optJSONObject("shortBylineText")), count, lastThumb(thumbs))
    }

    private fun parsePlaylistLockup(l: JSONObject): JSONObject? {
        val id = l.optString("contentId")
        if (id.isEmpty()) return null
        val meta = l.optJSONObject("metadata")?.optJSONObject("lockupMetadataViewModel")
        val thumbVm = l.optJSONObject("contentImage")?.optJSONObject("collectionThumbnailViewModel")?.optJSONObject("primaryThumbnail")?.optJSONObject("thumbnailViewModel")
        val src = thumbVm?.optJSONObject("image")?.optJSONArray("sources")
        var count = ""
        val overlays = thumbVm?.optJSONArray("overlays")
        if (overlays != null) for (i in 0 until overlays.length()) {
            val badges = overlays.optJSONObject(i)?.optJSONObject("thumbnailOverlayBadgeViewModel")?.optJSONArray("thumbnailBadges") ?: continue
            for (k in 0 until badges.length()) {
                val t = badges.optJSONObject(k)?.optJSONObject("thumbnailBadgeViewModel")?.optString("text") ?: ""
                if (t.isNotEmpty() && count.isEmpty()) count = t
            }
        }
        return playlist(id, text(meta?.optJSONObject("title")), "", count, src?.optJSONObject(src.length() - 1)?.optString("url"))
    }

    private fun parseShortLockup(s: JSONObject): JSONObject? {
        val id = s.optJSONObject("onTap")?.optJSONObject("innertubeCommand")?.optJSONObject("reelWatchEndpoint")?.optString("videoId") ?: ""
        if (id.isEmpty()) return null
        val title = text(s.optJSONObject("overlayMetadata")?.optJSONObject("primaryText"))
        val views = text(s.optJSONObject("overlayMetadata")?.optJSONObject("secondaryText"))
        return video(id, title, "", "", views, "", 0, null).put("short", true)
    }

    private fun parseChannel(c: JSONObject): JSONObject? {
        val id = c.optString("channelId")
        if (id.isEmpty()) return null
        var thumb = lastThumb(c.optJSONObject("thumbnail"))
        return JSONObject().put("kind", "channel").put("id", id).put("title", text(c.optJSONObject("title")))
            .put("thumbnail", thumb ?: "").put("subs", text(c.optJSONObject("videoCountText")).ifEmpty { text(c.optJSONObject("subscriberCountText")) })
    }

    private val VIDEO_KEYS = setOf("videoRenderer", "compactVideoRenderer", "gridVideoRenderer", "videoWithContextRenderer", "reelItemRenderer", "playlistVideoRenderer")

    private fun walk(node: Any?, out: JSONArray, seen: MutableSet<String>, token: Array<String?>) {
        when (node) {
            is JSONObject -> {
                val keys = node.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    val v = node.opt(k)
                    if (k in VIDEO_KEYS && v is JSONObject) {
                        parseVideoRenderer(v)?.let {
                            if (k == "reelItemRenderer") it.put("short", true)
                            if (seen.add("v" + it.getString("id"))) out.put(it)
                        }
                    } else if (k == "shortsLockupViewModel" && v is JSONObject) {
                        parseShortLockup(v)?.let { if (seen.add("v" + it.getString("id"))) out.put(it) }
                    } else if ((k == "playlistRenderer" || k == "gridPlaylistRenderer") && v is JSONObject) {
                        parsePlaylist(v)?.let { if (seen.add("p" + it.getString("id"))) out.put(it) }
                    } else if (k == "lockupViewModel" && v is JSONObject) {
                        if (v.optString("contentType") == "LOCKUP_CONTENT_TYPE_PLAYLIST") {
                            parsePlaylistLockup(v)?.let { if (seen.add("p" + it.getString("id"))) out.put(it) }
                        } else parseLockup(v)?.let { if (seen.add("v" + it.getString("id"))) out.put(it) }
                    } else if ((k == "channelRenderer" || k == "gridChannelRenderer") && v is JSONObject) {
                        parseChannel(v)?.let { if (seen.add("c" + it.getString("id"))) out.put(it) }
                    } else if (k == "continuationCommand" && v is JSONObject) {
                        if (token[0] == null) token[0] = v.optString("token").ifEmpty { null }
                    } else {
                        walk(v, out, seen, token)
                    }
                }
            }
            is JSONArray -> for (i in 0 until node.length()) walk(node.opt(i), out, seen, token)
        }
    }

    private fun result(root: JSONObject, allowEmpty: Boolean = false): String {
        val out = JSONArray()
        val token = arrayOfNulls<String>(1)
        walk(root, out, HashSet(), token)
        check(allowEmpty || out.length() > 0) { "empty" }
        return JSONObject().put("items", out).put("continuation", token[0] ?: JSONObject.NULL).toString()
    }

    /** kind: home | subs | channels | channel | search | next. Throws when nothing could be read. */
    fun fetch(ctx: Context, kind: String, query: String?, continuation: String?): String {
        if (kind == "channelPlaylists") {
            // a channel's "Playlists" tab. `query` carries the channel id.
            val body = if (!continuation.isNullOrEmpty()) JSONObject().put("continuation", continuation)
            else JSONObject().put("browseId", query ?: "").put("params", "EglwbGF5bGlzdHPyBgQKAkIA")
            return result(call(ctx, "browse", body, signedIn(ctx)), allowEmpty = true)
        }
        if (kind == "channel") {
            // a channel's "Videos" tab, newest first. `query` carries the channel id.
            val auth = signedIn(ctx)
            val body = if (!continuation.isNullOrEmpty()) JSONObject().put("continuation", continuation)
            else JSONObject().put("browseId", query ?: "").put("params", "EgZ2aWRlb3PyBgQKAjoA")
            return result(call(ctx, "browse", body, auth), allowEmpty = true)
        }
        if (!continuation.isNullOrEmpty()) {
            val endpoint = if (kind == "search") "search" else "browse"
            return result(call(ctx, endpoint, JSONObject().put("continuation", continuation), kind != "search" || signedIn(ctx)))
        }
        return when (kind) {
            "search" -> result(call(ctx, "search", JSONObject().put("query", query ?: ""), signedIn(ctx)))
            "subs" -> result(call(ctx, "browse", JSONObject().put("browseId", "FEsubscriptions"), true))
            "channels" -> result(call(ctx, "browse", JSONObject().put("browseId", "FEchannels"), true))
            else -> {
                val signed = signedIn(ctx)
                try {
                    result(call(ctx, "browse", JSONObject().put("browseId", "FEwhat_to_watch"), signed))
                } catch (e: Exception) {
                    // not signed in (or the home feed changed): fall back to trending, then to a search
                    try {
                        result(call(ctx, "browse", JSONObject().put("browseId", "FEtrending"), false))
                    } catch (e2: Exception) {
                        result(call(ctx, "search", JSONObject().put("query", query ?: "الأكثر مشاهدة"), false))
                    }
                }
            }
        }
    }
}
