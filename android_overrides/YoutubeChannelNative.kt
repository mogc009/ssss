package com.vidora.vidora

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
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
        val h = LinkedHashMap<String, String>()
        h["User-Agent"] = ua
        h["Accept-Language"] = "ar,en;q=0.8"
        h["Origin"] = ORIGIN
        h["X-Youtube-Client-Name"] = clientId
        h["X-Youtube-Client-Version"] = clientVersion
        if (auth) {
            val c = cookies(ctx)
            if (!c.isNullOrEmpty()) {
                h["Cookie"] = c
                sapisidHash(c)?.let {
                    h["Authorization"] = it
                    h["X-Origin"] = ORIGIN
                    h["X-Goog-AuthUser"] = "0"
                }
            }
        }
        val r = Net.postJson("$ORIGIN/youtubei/v1/$endpoint?prettyPrint=false", body.toString(), h, readMs)
        if (auth && (r.code == 401 || r.code == 403)) throw IllegalStateException("AUTH ${r.code}")
        check(r.code == 200) { "HTTP ${r.code}" }
        return r.body
    }

    /**
     * A playable muxed (audio + video) https stream for [videoId], at most 720p, taken from YouTube's own
     * player API through [StreamResolver] (cached, several clients, no Python start-up). Throws when no client
     * gives one (the Dart side then falls back to the yt-dlp based preview).
     */
    fun playerStream(ctx: Context, videoId: String): Map<String, Any?> =
        StreamResolver.videoMap("https://www.youtube.com/watch?v=$videoId", videoId, 720)
}
