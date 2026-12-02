package com.vidora.vidora

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Raw access to YouTube's JSON API for the channel page and the Shorts viewer.
 * The Dart side builds the request and parses the answer (so the parsing is unit tested);
 * this object only sends it with the same session cookies the feed uses, and resolves
 * a small ready-to-play stream for a video id without starting the Python engine (fast).
 */
object YoutubeChannelNative {
    private const val ORIGIN = "https://www.youtube.com"
    private const val WEB_UA = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"
    private const val ANDROID_UA = "com.google.android.youtube/19.44.38 (Linux; U; Android 14) gzip"
    private const val IOS_UA = "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X)"

    private fun cookies(ctx: Context): String? =
        ctx.applicationContext.getSharedPreferences("yt_auth", Context.MODE_PRIVATE).getString("cookies", null)

    private fun cookieValue(all: String, name: String): String? =
        all.split(";").map { it.trim() }.firstOrNull { it.startsWith("$name=") }?.substringAfter("=")

    private fun sapisidHash(all: String): String? {
        val sid = cookieValue(all, "SAPISID") ?: cookieValue(all, "__Secure-3PAPISID") ?: return null
        val ts = System.currentTimeMillis() / 1000
        val digest = MessageDigest.getInstance("SHA-1").digest("$ts $sid $ORIGIN".toByteArray())
        return "SAPISIDHASH ${ts}_" + digest.joinToString("") { "%02x".format(it) }
    }

    private fun webClient(): JSONObject =
        JSONObject().put("clientName", "WEB").put("clientVersion", "2.20250101.01.00").put("hl", "ar").put("gl", "EG")

    /** POSTs [bodyJson] (without the client context) to youtubei/v1/[endpoint] and returns the raw answer text. */
    fun post(ctx: Context, endpoint: String, bodyJson: String, auth: Boolean): String {
        val body = JSONObject(bodyJson)
        body.put("context", JSONObject().put("client", webClient()))
        return send(ctx, endpoint, body, auth, WEB_UA, "1", "2.20250101.01.00", 15000)
    }

    private fun send(ctx: Context, endpoint: String, body: JSONObject, auth: Boolean, ua: String, clientId: String, clientVersion: String, readMs: Int): String {
        val conn = (URL("$ORIGIN/youtubei/v1/$endpoint?prettyPrint=false").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"; connectTimeout = 8000; readTimeout = readMs; doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("User-Agent", ua)
            setRequestProperty("Accept-Language", "ar,en;q=0.8")
            setRequestProperty("Origin", ORIGIN)
            setRequestProperty("X-Youtube-Client-Name", clientId)
            setRequestProperty("X-Youtube-Client-Version", clientVersion)
            if (auth) {
                val c = cookies(ctx)
                if (!c.isNullOrEmpty()) {
                    setRequestProperty("Cookie", c)
                    sapisidHash(c)?.let {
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
            if (auth && (code == 401 || code == 403)) throw IllegalStateException("AUTH $code")
            check(code == 200) { "HTTP $code" }
            return conn.inputStream.bufferedReader().use { it.readText() }
        } finally {
            conn.disconnect()
        }
    }

    private data class Client(val name: String, val id: String, val version: String, val ua: String, val extra: JSONObject)

    private val PLAYER_CLIENTS = listOf(
        Client("ANDROID", "3", "19.44.38", ANDROID_UA,
            JSONObject().put("androidSdkVersion", 34).put("osName", "Android").put("osVersion", "14")),
        Client("IOS", "5", "19.45.4", IOS_UA,
            JSONObject().put("deviceMake", "Apple").put("deviceModel", "iPhone16,2").put("osName", "iPhone").put("osVersion", "18.1.0.22B83"))
    )

    /**
     * A playable muxed (audio + video) https stream for [videoId], at most 720p, taken from YouTube's own
     * player API: no Python start-up, so it answers in a fraction of a second. Throws when no client gives one
     * (the Dart side then falls back to the yt-dlp based preview).
     */
    fun playerStream(ctx: Context, videoId: String): Map<String, Any?> {
        var last: Throwable? = null
        for (c in PLAYER_CLIENTS) {
            try {
                val client = JSONObject().put("clientName", c.name).put("clientVersion", c.version).put("hl", "en").put("gl", "US")
                val keys = c.extra.keys()
                while (keys.hasNext()) { val k = keys.next(); client.put(k, c.extra.get(k)) }
                val body = JSONObject().put("videoId", videoId).put("contentCheckOk", true).put("racyCheckOk", true)
                    .put("context", JSONObject().put("client", client))
                val root = JSONObject(send(ctx, "player", body, false, c.ua, c.id, c.version, 10000))
                val status = root.optJSONObject("playabilityStatus")?.optString("status")
                check(status == "OK") { "playability $status" }
                val formats = root.optJSONObject("streamingData")?.optJSONArray("formats") ?: JSONArray()
                var best: JSONObject? = null
                for (i in 0 until formats.length()) {
                    val f = formats.optJSONObject(i) ?: continue
                    val url = f.optString("url")
                    if (!url.startsWith("https://")) continue // ciphered formats carry no direct url
                    if (!f.optString("mimeType").startsWith("video/mp4")) continue
                    if (f.optString("audioQuality").isEmpty()) continue
                    val h = f.optInt("height", 0)
                    if (h > 720) continue
                    if (best == null || h > best.optInt("height", 0)) best = f
                }
                val chosen = checkNotNull(best) { "no direct stream" }
                return mapOf(
                    "stream" to chosen.getString("url"), "ua" to c.ua, "referer" to "",
                    "width" to chosen.optInt("width", 0), "height" to chosen.optInt("height", 0),
                    "duration" to (root.optJSONObject("videoDetails")?.optString("lengthSeconds")?.toIntOrNull() ?: 0)
                )
            } catch (e: Throwable) {
                last = e
            }
        }
        throw IllegalStateException(last?.message ?: "no stream")
    }
}
