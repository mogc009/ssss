package com.vidora.vidora

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Brings a dead network stream back. A stream link can be refused (403), expired or throttled; replaying the same
 * URL never helps, so each attempt looks the page up again from scratch:
 *   1. YouTube's player API with another client than the failed one,
 *   2. yt-dlp,
 *   3. YouTube's player API again, any client.
 * [recover] is called by the playback service on every error (automatic) and by the Retry button ([manual]).
 */
object StreamRecovery {
    private val tries = ConcurrentHashMap<String, Int>()
    private val pool = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())

    /** How many automatic attempts [page] has used (3 means they are exhausted). */
    fun attempts(page: String): Int = tries[page] ?: 0

    /** Playback of [page] reached the ready state: its failure counter starts again. */
    fun succeeded(page: String?) { if (page != null) tries.remove(page) }

    /** Returns true when a new lookup was started. Must be called on the main thread with the player's own item. */
    fun recover(ctx: Context, player: Player, manual: Boolean): Boolean {
        val item = player.currentMediaItem ?: return false
        val page = item.mediaId
        if (!page.startsWith("http")) return false
        val attempt = if (manual) 0 else (tries[page] ?: 0)
        if (!manual && attempt >= 3) return false
        tries[page] = attempt + 1
        val position = player.currentPosition
        val app = ctx.applicationContext
        pool.execute {
            val fresh = try { lookup(app, item, attempt, manual) } catch (_: Throwable) { null }
            main.post {
                if (fresh == null) return@post
                val index = (0 until player.mediaItemCount).firstOrNull { player.getMediaItemAt(it).mediaId == page } ?: return@post
                val current = index == player.currentMediaItemIndex
                player.replaceMediaItem(index, fresh)
                if (current) {
                    player.seekTo(index, position)
                    player.prepare()
                    player.play()
                }
            }
        }
        return true
    }

    private fun lookup(ctx: Context, item: MediaItem, attempt: Int, manual: Boolean): MediaItem? {
        val page = item.mediaId
        val extras = item.mediaMetadata.extras
        val kind = extras?.getString("kind") ?: "audio"
        val saver = extras?.getBoolean("saver", false) ?: false
        val height = (extras?.getInt("height", 0) ?: 0).let { if (it in 1..720) it else 0 }
        val failedClient = extras?.getString("client") ?: ""
        val id = StreamResolver.videoId(page)
        val old = item.mediaMetadata

        fun innertube(force: Boolean, skip: Set<String>): MediaItem? {
            if (id == null) return null
            val info = if (kind == "video") StreamResolver.videoMap(page, id, height, force, skip)
            else StreamResolver.audioMap(page, id, saver, null, force, skip)
            return StreamResolver.item(page, info, old, kind, saver)
        }

        fun ytdlp(): MediaItem? {
            val key = if (kind == "video") "vpreview:$page" else page
            val info = DownloadRuntime.get(ctx).streamInfo(key, saver)
            if (info["stream"] !is String) return null
            return StreamResolver.item(page, info, old, kind, saver)
        }

        if (id != null) StreamResolver.invalidate(id)
        val steps: List<() -> MediaItem?> = if (manual || id == null) {
            // from scratch: the fast API first (when it is a YouTube page), yt-dlp as the safety net
            listOf({ innertube(true, emptySet()) }, { ytdlp() })
        } else when (attempt) {
            0 -> listOf({ innertube(true, if (failedClient.isNotEmpty()) setOf(failedClient) else emptySet()) }, { ytdlp() })
            1 -> listOf({ ytdlp() }, { innertube(true, emptySet()) })
            else -> listOf({ innertube(true, emptySet()) })
        }
        for (step in steps) {
            val result = try { step() } catch (_: Throwable) { null }
            if (result != null) return result
        }
        return null
    }
}
