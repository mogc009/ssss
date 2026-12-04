package com.vidora.vidora

import android.content.Context
import android.net.Uri
import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Fast YouTube stream lookup through YouTube's own player API (no Python start-up, usually under a second),
 * with a small in-memory cache per video id. The answer carries every direct (non-ciphered) format:
 * muxed audio+video, video-only, audio-only and the multi-language audio tracks (dubbing) when present.
 *
 * Every stream URL belongs to the client that asked for it (`c=` in the query), and googlevideo refuses it when
 * another User-Agent fetches it. [headersFor] gives the matching headers, used by the player's data source for
 * every request, whoever resolved the link (this class or yt-dlp).
 */
object StreamResolver {
    const val DESKTOP_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
    private const val ANDROID_UA = "com.google.android.youtube/19.44.38 (Linux; U; Android 14) gzip"
    private const val IOS_UA = "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X)"
    private const val VR_UA = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
    private const val ENDPOINT = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"

    class Fmt(
        val itag: Int, val url: String, val mime: String, val height: Int, val width: Int, val fps: Int, val bitrate: Int,
        val hasAudio: Boolean, val hasVideo: Boolean, val trackId: String, val trackName: String, val trackDefault: Boolean,
    )

    class Resolved(
        val videoId: String, val client: String, val ua: String, val title: String, val author: String, val thumb: String,
        val duration: Int, val formats: List<Fmt>, val expiresAt: Long,
    )

    private class Client(val name: String, val id: String, val version: String, val ua: String, val extra: (JSONObject) -> Unit)

    private val CLIENTS = listOf(
        Client("ANDROID_VR", "28", "1.60.19", VR_UA) {
            it.put("deviceMake", "Oculus").put("deviceModel", "Quest 3").put("androidSdkVersion", 32)
                .put("osName", "Android").put("osVersion", "12L")
        },
        Client("IOS", "5", "19.45.4", IOS_UA) {
            it.put("deviceMake", "Apple").put("deviceModel", "iPhone16,2").put("osName", "iPhone").put("osVersion", "18.1.0.22B83")
        },
        Client("ANDROID", "3", "19.44.38", ANDROID_UA) {
            it.put("androidSdkVersion", 34).put("osName", "Android").put("osVersion", "14")
        },
    )

    private const val MAX_CACHED = 48
    private const val MAX_PREFETCH = 4
    private val cache = LinkedHashMap<String, Resolved>(16, .75f, true)

    @Synchronized
    private fun cached(id: String): Resolved? {
        val now = System.currentTimeMillis()
        cache.entries.removeAll { it.value.expiresAt <= now }
        return cache[id]
    }

    @Synchronized
    private fun remember(id: String, entry: Resolved) {
        val now = System.currentTimeMillis()
        cache.entries.removeAll { it.value.expiresAt <= now }
        if (entry.expiresAt <= now) return
        cache[id] = entry
        while (cache.size > MAX_CACHED) cache.remove(cache.entries.first().key)
    }
    private val pool = Executors.newFixedThreadPool(3)
    private val inflight = ConcurrentHashMap<String, Boolean>()

    // ------------------------------------------------------------------ pure helpers

    private val idPattern = Regex("^[A-Za-z0-9_-]{11}$")

    /** The 11-character video id of a YouTube watch / shorts / youtu.be address, or null. */
    fun videoId(url: String): String? {
        val u = try { Uri.parse(url) } catch (_: Throwable) { return null }
        val host = (u.host ?: return null).lowercase().removePrefix("www.").removePrefix("m.")
        val id = when {
            host == "youtu.be" -> u.pathSegments.firstOrNull()
            host == "youtube.com" || host == "music.youtube.com" -> {
                val seg = u.pathSegments
                when {
                    seg.firstOrNull() == "watch" -> u.getQueryParameter("v")
                    seg.firstOrNull() in setOf("shorts", "live", "embed", "v") -> seg.getOrNull(1)
                    else -> null
                }
            }
            else -> null
        }
        return id?.takeIf { idPattern.matches(it) }
    }

    /** The headers googlevideo expects for [url] (matched to the client that produced the link). */
    fun headersFor(url: String): Map<String, String> {
        val u = try { Uri.parse(url) } catch (_: Throwable) { return mapOf("User-Agent" to DESKTOP_UA) }
        val host = u.host ?: ""
        if (!host.endsWith("googlevideo.com") && !host.endsWith("youtube.com")) return mapOf("User-Agent" to DESKTOP_UA)
        return when (u.getQueryParameter("c")) {
            "ANDROID" -> mapOf("User-Agent" to ANDROID_UA)
            "IOS" -> mapOf("User-Agent" to IOS_UA)
            "ANDROID_VR" -> mapOf("User-Agent" to VR_UA)
            else -> mapOf("User-Agent" to DESKTOP_UA, "Origin" to "https://www.youtube.com", "Referer" to "https://www.youtube.com/")
        }
    }

    /** `expire=` (epoch seconds) of a googlevideo URL as milliseconds, or 0. */
    fun expiryOf(url: String): Long = try { (Uri.parse(url).getQueryParameter("expire")?.toLongOrNull() ?: 0L) * 1000 } catch (_: Throwable) { 0L }

    // ------------------------------------------------------------------ lookup

    private fun fetch(id: String, c: Client): Resolved {
        val client = JSONObject().put("clientName", c.name).put("clientVersion", c.version).put("hl", "en").put("gl", "US")
        c.extra(client)
        val body = JSONObject().put("videoId", id).put("contentCheckOk", true).put("racyCheckOk", true)
            .put("context", JSONObject().put("client", client))
        val reply = Net.postJson(ENDPOINT, body.toString(), mapOf(
            "User-Agent" to c.ua, "Origin" to "https://www.youtube.com",
            "X-Youtube-Client-Name" to c.id, "X-Youtube-Client-Version" to c.version,
        ), 9000)
        check(reply.code == 200) { "HTTP ${reply.code}" }
        val text = reply.body
        val root = JSONObject(text)
        val status = root.optJSONObject("playabilityStatus")?.optString("status")
        check(status == "OK") { "playability $status" }
        val details = root.optJSONObject("videoDetails")
        check(details?.optBoolean("isLive") != true) { "live" }
        val streaming = root.optJSONObject("streamingData") ?: throw IllegalStateException("no streamingData")
        val out = ArrayList<Fmt>()
        for (key in arrayOf("formats", "adaptiveFormats")) {
            val arr = streaming.optJSONArray(key) ?: continue
            for (i in 0 until arr.length()) {
                val f = arr.optJSONObject(i) ?: continue
                val url = f.optString("url")
                if (!url.startsWith("https://")) continue // ciphered formats carry no direct url
                val mime = f.optString("mimeType")
                val hasVideo = mime.startsWith("video/")
                val hasAudio = f.optString("audioQuality").isNotEmpty() || mime.startsWith("audio/")
                val track = f.optJSONObject("audioTrack")
                out.add(Fmt(
                    itag = f.optInt("itag"), url = url, mime = mime,
                    height = f.optInt("height", 0), width = f.optInt("width", 0), fps = f.optInt("fps", 0),
                    bitrate = f.optInt("bitrate", f.optInt("averageBitrate", 0)),
                    hasAudio = hasAudio, hasVideo = hasVideo,
                    trackId = track?.optString("id") ?: "", trackName = track?.optString("displayName") ?: "",
                    trackDefault = track?.optBoolean("audioIsDefault", false) ?: false,
                ))
            }
        }
        check(out.isNotEmpty()) { "no direct stream" }
        val now = System.currentTimeMillis()
        val firstExpiry = out.map { expiryOf(it.url) }.filter { it > 0 }.minOrNull() ?: (now + 5L * 3600_000)
        val thumbs = details?.optJSONObject("thumbnail")?.optJSONArray("thumbnails")
        val thumb = if (thumbs != null && thumbs.length() > 0) thumbs.optJSONObject(thumbs.length() - 1)?.optString("url") ?: "" else ""
        return Resolved(
            videoId = id, client = c.name, ua = c.ua,
            title = details?.optString("title") ?: "", author = details?.optString("author") ?: "", thumb = thumb,
            duration = details?.optString("lengthSeconds")?.toIntOrNull() ?: 0,
            formats = out, expiresAt = minOf(firstExpiry - 10 * 60_000, now + 5L * 3600_000),
        )
    }

    private val race = Executors.newCachedThreadPool()

    private fun attempt(id: String, c: Client, pick: ((Resolved) -> Fmt?)?): Resolved {
        val r = fetch(id, c)
        if (pick != null) {
            val f = pick(r) ?: throw IllegalStateException("no suitable stream")
            if (!Net.reachable(f.url, c.ua)) throw IllegalStateException("link refused")
        }
        return r
    }

    /**
     * Resolves [id] (cached). [force] ignores the cache; clients named in [skip] are not tried
     * (used after a client's link was refused). [pick] says which format the caller will play: a client is only
     * accepted when it offers one and that link really answers (the VR client has no muxed audio+video stream,
     * for example). With a [pick] every client is asked at once and the first good answer wins, so one slow or
     * refused client costs nothing; without it they are asked in order (the VR one has the richest format list).
     */
    fun resolve(id: String, force: Boolean = false, skip: Set<String> = emptySet(), pick: ((Resolved) -> Fmt?)? = null): Resolved {
        if (!force) cached(id)?.let {
            if (it.expiresAt > System.currentTimeMillis() && it.client !in skip && (pick == null || pick(it) != null)) return it
        }
        val clients = CLIENTS.filter { it.name !in skip }
        var last: Throwable? = null
        if (pick == null) {
            for (c in clients) {
                try {
                    val r = attempt(id, c, null)
                    remember(id, r)
                    return r
                } catch (e: Throwable) { last = e }
            }
        } else {
            val done = java.util.concurrent.ExecutorCompletionService<Resolved>(race)
            val futures = clients.map { c -> done.submit(java.util.concurrent.Callable { attempt(id, c, pick) }) }
            try {
                repeat(clients.size) {
                    try {
                        val r = done.take().get()
                        remember(id, r)
                        return r
                    } catch (e: java.util.concurrent.ExecutionException) { last = e.cause }
                }
            } finally { futures.forEach { it.cancel(true) } }
        }
        throw IllegalStateException(last?.message ?: "no stream")
    }

    @Synchronized
    fun invalidate(id: String) { cache.remove(id) }

    /** Looks the ids up in the background so their links are cached before the person taps them. */
    fun prefetch(ids: Collection<String>) {
        for (id in ids.take(6)) {
            if (cached(id) != null) continue
            val accepted = synchronized(inflight) {
                inflight.size < MAX_PREFETCH && inflight.putIfAbsent(id, true) == null
            }
            if (!accepted) continue
            pool.execute { try { resolve(id, false, emptySet()) { pickMuxed(it, 0) } } catch (_: Throwable) { } finally { inflight.remove(id) } }
        }
    }

    // ------------------------------------------------------------------ choosing

    private fun mp4(f: Fmt) = f.mime.contains("mp4")

    /** Best audio-only format; [trackId] picks a language track, [saver] the lightest usable one. */
    fun pickAudio(r: Resolved, saver: Boolean, trackId: String?): Fmt? {
        var audio = r.formats.filter { it.hasAudio && !it.hasVideo }
        if (audio.isEmpty()) return null
        val wanted = if (!trackId.isNullOrEmpty()) audio.filter { it.trackId == trackId } else emptyList()
        audio = when {
            wanted.isNotEmpty() -> wanted
            else -> audio.filter { it.trackId.isEmpty() || it.trackDefault }.ifEmpty { audio }
        }
        return if (saver) audio.filter { it.bitrate >= 44_000 }.minByOrNull { it.bitrate } ?: audio.maxByOrNull { it.bitrate }
        else audio.maxByOrNull { it.bitrate + (if (mp4(it)) 40_000 else 0) }
    }

    /** Best muxed (audio + video) mp4 not above [maxHeight] (0 means 720). */
    fun pickMuxed(r: Resolved, maxHeight: Int): Fmt? {
        val limit = if (maxHeight > 0) maxHeight else 720
        val all = r.formats.filter { it.hasAudio && it.hasVideo && mp4(it) }
        return all.filter { it.height <= limit }.maxByOrNull { it.height } ?: all.minByOrNull { it.height }
    }

    /** Best video-only stream at exactly [height] (mp4 first, any codec otherwise). */
    fun pickVideoOnly(r: Resolved, height: Int): Fmt? {
        val v = r.formats.filter { it.hasVideo && !it.hasAudio && it.height == height }
        return v.filter { mp4(it) }.maxByOrNull { it.bitrate } ?: v.maxByOrNull { it.bitrate }
    }

    /** All heights on offer, highest first; `muxed` tells whether the height plays without merging. */
    fun qualities(r: Resolved): List<Pair<Int, Boolean>> {
        val muxed = r.formats.filter { it.hasAudio && it.hasVideo && mp4(it) }.map { it.height }.toSet()
        val adaptive = r.formats.filter { it.hasVideo && !it.hasAudio }.map { it.height }.toSet()
        return (muxed + adaptive).filter { it > 0 }.sortedDescending().map { it to (it in muxed) }
    }

    /** The audio languages on offer (empty when the video has a single track). */
    fun audioTracks(r: Resolved): List<Fmt> {
        val seen = LinkedHashMap<String, Fmt>()
        for (f in r.formats) if (f.hasAudio && !f.hasVideo && f.trackId.isNotEmpty() && !seen.containsKey(f.trackId)) seen[f.trackId] = f
        return if (seen.size > 1) seen.values.toList() else emptyList()
    }

    // ------------------------------------------------------------------ maps for the Dart side / player

    private fun extras(r: Resolved): Map<String, Any?> = mapOf(
        "videoId" to r.videoId, "client" to r.client,
        "qualities" to qualities(r).map { (height, muxed) ->
            val format = if (muxed) pickMuxed(r, height) else pickVideoOnly(r, height)
            mapOf("height" to height, "muxed" to muxed, "url" to format?.url, "audioUrl" to (if (muxed) null else pickAudio(r, false, null)?.url), "ua" to r.ua)
        },
        "audioTracks" to audioTracks(r).map { mapOf("id" to it.trackId, "name" to it.trackName, "isDefault" to it.trackDefault) },
    )

    /** Same shape as the yt-dlp based audio lookup, plus the client and the language tracks. */
    fun audioMap(page: String, id: String, saver: Boolean, trackId: String?, force: Boolean = false, skip: Set<String> = emptySet()): Map<String, Any?> {
        val r = resolve(id, force, skip) { pickAudio(it, saver, trackId) }
        val f = pickAudio(r, saver, trackId) ?: throw IllegalStateException("no audio")
        return mapOf(
            "page" to page, "stream" to f.url, "title" to r.title, "artist" to r.author, "thumbnail" to r.thumb,
            "ua" to r.ua, "referer" to "", "kbps" to f.bitrate / 1000, "videoFallback" to false,
        ) + extras(r)
    }

    /** A playable muxed stream (at most [maxHeight], default 720) for the watch page and the previews. */
    fun videoMap(page: String, id: String, maxHeight: Int, force: Boolean = false, skip: Set<String> = emptySet()): Map<String, Any?> {
        val r = resolve(id, force, skip) { pickMuxed(it, maxHeight) }
        val f = pickMuxed(r, maxHeight) ?: throw IllegalStateException("no muxed stream")
        return mapOf(
            "page" to page, "stream" to f.url, "title" to r.title, "artist" to r.author, "thumbnail" to r.thumb,
            "ua" to r.ua, "referer" to "", "width" to f.width, "height" to f.height, "duration" to r.duration,
        ) + extras(r)
    }

    // ------------------------------------------------------------------ media items

    /** The player item for a looked-up stream; [kind] is "audio" or "video" and travels in the item's extras. */
    fun item(page: String, info: Map<String, Any?>, old: MediaMetadata?, kind: String, saver: Boolean = false): MediaItem {
        val stream = info["stream"] as String
        val meta = (old?.buildUpon() ?: MediaMetadata.Builder()).apply {
            if (old?.title.isNullOrBlank()) setTitle(info["title"]?.toString())
            if (old?.artist.isNullOrBlank()) (info["artist"] as? String)?.takeIf { it.isNotBlank() }?.let { setArtist(it) }
            if (old?.artworkUri == null) (info["thumbnail"] as? String)?.takeIf { it.startsWith("https://") }?.let { setArtworkUri(Uri.parse(it)) }
        }.setExtras(Bundle().apply {
            putString("kind", kind)
            putString("client", info["client"]?.toString() ?: "")
            putBoolean("saver", saver)
            putInt("height", (info["height"] as? Number)?.toInt() ?: 0)
        }).build()
        return MediaItem.Builder().setMediaId(page).setUri(stream).setMediaMetadata(meta).build()
    }
}
