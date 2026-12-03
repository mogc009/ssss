package com.vidora.vidora

import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import org.json.JSONArray
import org.json.JSONObject
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.MethodCall

/**
 * Lets the Flutter UI (mini-player, full music player, queue, sleep timer) control the same
 * playback service that drives the notification and lock screen. Everything runs on the main thread.
 */
object PlayerBridge {
    private var future: ListenableFuture<MediaController>? = null
    private var controller: MediaController? = null
    private val main = Handler(Looper.getMainLooper())
    private var sleepTask: Runnable? = null
    private var sleepEndsAt = 0L
    private var appContext: Context? = null

    /** A queue of videos built by the app (e.g. the related videos under a watch page), handed to the video player once. */
    @Volatile private var pendingVideoQueue: List<Map<String, String>>? = null
    fun takePendingVideoQueue(): List<Map<String, String>>? {
        val q = pendingVideoQueue
        pendingVideoQueue = null
        return q
    }

    internal fun videoController(): MediaController? = controller?.takeIf { isVideo(it) }

    private fun isVideo(c: MediaController): Boolean {
        return when (c.currentMediaItem?.mediaMetadata?.extras?.getString("kind")) {
            "video" -> true
            "audio" -> false
            else -> c.currentTracks.containsType(C.TRACK_TYPE_VIDEO)
        }
    }

    fun connect(ctx: Context) {
        if (future != null) return
        val app = ctx.applicationContext
        appContext = app
        val f = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()
        future = f
        f.addListener({
            controller = runCatching { f.get() }.getOrNull()
            if (controller == null) future = null
            controller?.let { c ->
                c.addListener(object : Player.Listener {
                    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) = schedulePersist()
                    override fun onTimelineChanged(timeline: Timeline, reason: Int) = schedulePersist()
                    override fun onRepeatModeChanged(repeatMode: Int) = schedulePersist()
                    override fun onShuffleModeEnabledChanged(shuffleModeEnabled: Boolean) = schedulePersist()
                })
                restoreIfEmpty(app, c)
            }
        }, ContextCompat.getMainExecutor(app))
    }

    // ---- the last downloaded-media queue survives closing the app ----
    private val persistTask = Runnable { persistNow() }
    private var restoreTries = 0

    private fun schedulePersist() {
        main.removeCallbacks(persistTask)
        main.postDelayed(persistTask, 500)
    }

    private fun persistNow() {
        val c = controller ?: return
        val app = appContext ?: return
        val prefs = app.getSharedPreferences("playback", Context.MODE_PRIVATE)
        if (c.mediaItemCount == 0) {
            prefs.edit().remove("queue_state").apply()
            return
        }
        val arr = JSONArray()
        for (i in 0 until minOf(c.mediaItemCount, 500)) {
            val it = c.getMediaItemAt(i)
            if (it.mediaId.startsWith("http")) continue
            arr.put(JSONObject().put("uri", it.mediaId).put("title", titleOf(it)))
        }
        if (arr.length() == 0) {
            prefs.edit().remove("queue_state").apply()
            return
        }
        prefs.edit().putString(
            "queue_state",
            JSONObject().put("items", arr).put("current", c.currentMediaItem?.mediaId ?: "")
                .put("repeat", c.repeatMode).put("shuffle", c.shuffleModeEnabled).toString()
        ).apply()
    }

    /** Puts the saved queue back (paused) so the mini player shows where the person stopped. */
    private fun restoreIfEmpty(app: Context, c: MediaController) {
        if (c.mediaItemCount > 0 || restoreTries >= 3) return
        restoreTries++
        val prefs = app.getSharedPreferences("playback", Context.MODE_PRIVATE)
        val raw = prefs.getString("queue_state", null) ?: return
        runCatching {
            val j = JSONObject(raw)
            val arr = j.getJSONArray("items")
            val downloads = DownloadRuntime.get(app)
            val known = (downloads.playlist(true) + downloads.playlist(false)).associateBy { it.mediaId }
            val list = ArrayList<MediaItem>()
            for (i in 0 until arr.length()) known[arr.getJSONObject(i).getString("uri")]?.let { list.add(it) }
            if (list.isEmpty()) return
            val index = list.indexOfFirst { it.mediaId == j.optString("current") }.coerceAtLeast(0)
            c.repeatMode = j.optInt("repeat", 0)
            c.shuffleModeEnabled = j.optBoolean("shuffle", false)
            c.setMediaItems(list, index, prefs.getLong(list[index].mediaId, 0))
            c.prepare()
            restoreTries = 3
        }
    }

    private fun itemOf(known: Map<String, MediaItem>, q: Map<String, Any?>): MediaItem {
        val id = q["uri"].toString()
        known[id]?.let { return it }
        val meta = MediaMetadata.Builder().setTitle((q["title"] ?: "").toString())
        (q["artist"] as? String)?.takeIf { it.isNotBlank() }?.let { meta.setArtist(it) }
        (q["art"] as? String)?.takeIf { it.startsWith("https://") }?.let { meta.setArtworkUri(Uri.parse(it)) }
        return MediaItem.Builder().setMediaId(id).setUri(id).setMediaMetadata(meta.build()).build()
    }

    /** Adds audio files to the end of the queue, or right after the current one when [next]. Starts playback if idle. */
    fun enqueue(ctx: Context, items: List<Map<String, Any?>>, next: Boolean) {
        val app = ctx.applicationContext
        whenReady(app) { c ->
            val known = DownloadRuntime.get(app).playlist(true).associateBy { it.mediaId }
            val list = items.map { itemOf(known, it) }
            if (list.isEmpty()) return@whenReady
            if (c.mediaItemCount == 0) {
                val saved = app.getSharedPreferences("playback", Context.MODE_PRIVATE).getLong(list[0].mediaId, 0)
                c.setMediaItems(list, 0, saved)
                c.prepare()
                c.play()
                return@whenReady
            }
            var at = if (next) c.currentMediaItemIndex + 1 else c.mediaItemCount
            for (item in list) {
                val existing = (0 until c.mediaItemCount).firstOrNull { c.getMediaItemAt(it).mediaId == item.mediaId }
                if (existing != null) {
                    if (next && existing != c.currentMediaItemIndex) {
                        val target = if (existing < at) at - 1 else at
                        c.moveMediaItem(existing, target)
                        at = target + 1
                    }
                    continue
                }
                c.addMediaItem(at, item)
                at++
            }
        }
    }

    /** Loads a downloaded file (with its siblings as a queue) into the service without opening a screen. */
    fun load(ctx: Context, uri: String, queue: List<Map<String, Any?>>?, start: Long) {
        val app = ctx.applicationContext
        whenReady(app) { c ->
            if (c.currentMediaItem?.mediaId != uri) {
                val known = DownloadRuntime.get(app).playlist(true)
                val list = if (!queue.isNullOrEmpty()) {
                    queue.map { q ->
                        val id = q["uri"].toString()
                        known.firstOrNull { it.mediaId == id } ?: MediaItem.Builder().setMediaId(id).setUri(id)
                            .setMediaMetadata(MediaMetadata.Builder().setTitle((q["title"] ?: "").toString()).build()).build()
                    }
                } else if (known.any { it.mediaId == uri }) known
                else listOf(MediaItem.Builder().setMediaId(uri).setUri(uri).build())
                val index = list.indexOfFirst { it.mediaId == uri }.coerceAtLeast(0)
                val saved = app.getSharedPreferences("playback", Context.MODE_PRIVATE).getLong(uri, 0)
                c.setMediaItems(list, index, if (start >= 0) start else saved)
                c.prepare()
            }
            c.play()
        }
    }

    private fun whenReady(app: Context, block: (MediaController) -> Unit) {
        connect(app)
        val ready = controller
        if (ready != null) {
            block(ready)
            return
        }
        val pending = future ?: return
        pending.addListener({ runCatching { pending.get() }.getOrNull()?.let(block) }, ContextCompat.getMainExecutor(app))
    }

    /** Plays an audio-only network stream; the media service keeps it going with the screen locked. */
    private fun playStream(c: MediaController, call: MethodCall) {
        val page = call.argument<String>("page")!!
        val stream = call.argument<String>("stream")!!
        require(stream.startsWith("https://"))
        val meta = MediaMetadata.Builder()
            .setTitle(call.argument<String>("title"))
            .setArtist(call.argument<String>("artist"))
        val art = call.argument<String>("thumbnail")
        if (art != null && art.startsWith("https://")) meta.setArtworkUri(Uri.parse(art))
        // the kind / client / saver flags let the service re-resolve a dead link the right way (see StreamRecovery)
        meta.setExtras(Bundle().apply {
            putString("kind", "audio")
            putString("client", call.argument<String>("client") ?: "")
            putBoolean("saver", call.argument<Boolean>("saver") == true)
        })
        val item = MediaItem.Builder().setMediaId(page).setUri(stream).setMediaMetadata(meta.build()).build()
        val saved = appContext?.getSharedPreferences("playback", Context.MODE_PRIVATE)?.getLong(page, 0) ?: 0L
        c.setMediaItem(item, call.argument<Number>("start")?.toLong() ?: saved)
        c.prepare()
        c.play()
    }

    private fun titleOf(item: MediaItem): String {
        val t = item.mediaMetadata.title?.toString()
        if (!t.isNullOrBlank()) return t
        return item.mediaId.substringAfterLast('/').substringBeforeLast('.')
    }

    private fun state(): Map<String, Any?> {
        val c = controller
        if (c == null || c.mediaItemCount == 0 || c.currentMediaItem == null) return mapOf("active" to false)
        val left = if (sleepEndsAt > 0) (sleepEndsAt - System.currentTimeMillis()).coerceAtLeast(0) else 0L
        return mapOf(
            "active" to true,
            "uri" to c.currentMediaItem!!.mediaId,
            "title" to titleOf(c.currentMediaItem!!),
            "playing" to c.isPlaying,
            "playWhenReady" to c.playWhenReady,
            "buffering" to (c.playbackState == Player.STATE_BUFFERING),
            "pos" to c.currentPosition,
            "dur" to (if (c.duration > 0) c.duration else 0L),
            "hasNext" to c.hasNextMediaItem(),
            "hasPrev" to c.hasPreviousMediaItem(),
            "index" to c.currentMediaItemIndex,
            "count" to c.mediaItemCount,
            "speed" to c.playbackParameters.speed.toDouble(),
            "shuffle" to c.shuffleModeEnabled,
            "repeat" to c.repeatMode,
            "sleepLeft" to left,
            "art" to (c.currentMediaItem!!.mediaMetadata.artworkUri?.toString() ?: ""),
            "artist" to (c.currentMediaItem!!.mediaMetadata.artist?.toString() ?: ""),
            "stream" to c.currentMediaItem!!.mediaId.startsWith("http"),
            "video" to isVideo(c),
            "videoWidth" to c.videoSize.width,
            "videoHeight" to c.videoSize.height,
            "error" to (c.playerError?.errorCodeName ?: ""),
        )
    }

    private fun cancelSleep() {
        sleepTask?.let { main.removeCallbacks(it) }
        sleepTask = null
        sleepEndsAt = 0L
    }

    fun handle(op: String, call: MethodCall): Any? {
        val c = controller
        when (op) {
            "state" -> {
                if (c != null && c.mediaItemCount == 0 && restoreTries < 3) appContext?.let { restoreIfEmpty(it, c) }
                return state()
            }
            "queue" -> {
                if (c == null) return emptyList<Map<String, Any?>>()
                return (0 until c.mediaItemCount).map { i ->
                    val it = c.getMediaItemAt(i)
                    mapOf(
                        "uri" to it.mediaId,
                        "title" to titleOf(it),
                        "artist" to (it.mediaMetadata.artist?.toString() ?: ""),
                        "art" to (it.mediaMetadata.artworkUri?.toString() ?: ""),
                    )
                }
            }
            "enqueue" -> {
                val app = appContext ?: return null
                val items = call.argument<List<Map<String, Any?>>>("items") ?: return null
                enqueue(app, items, call.argument<Boolean>("next") == true)
                return null
            }
            "videoQueue" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: return null
                pendingVideoQueue = items.map { m -> m.entries.associate { it.key to (it.value?.toString() ?: "") } }
                // the first entries' stream links are looked up now, so each one starts the moment it comes up
                StreamResolver.prefetch(pendingVideoQueue!!.mapNotNull { StreamResolver.videoId(it["uri"].orEmpty()) })
                return null
            }
            "prefetch" -> {
                val urls = call.argument<List<String>>("urls") ?: return null
                StreamResolver.prefetch(urls.mapNotNull { StreamResolver.videoId(it) })
                return null
            }
            "autoNext" -> {
                appContext?.getSharedPreferences("playback", Context.MODE_PRIVATE)?.edit()
                    ?.putBoolean("auto_next", call.argument<Boolean>("value") != false)?.apply()
                return null
            }
            "eqInfo" -> return AudioFx.info()
            "eqSet" -> { AudioFx.set(call); return null }
        }
        if (c == null) return null
        when (op) {
            "playStream" -> playStream(c, call)
            // Retry never replays the dead link: the page is looked up again from scratch (a local file just restarts)
            "retry" -> { val app = appContext; if (app == null || !StreamRecovery.recover(app, c, true)) { c.prepare(); c.play() } }
            "toggle" -> {
                if (c.playWhenReady) c.pause() else {
                    if (c.playbackState == Player.STATE_ENDED) c.seekTo(0)
                    c.play()
                }
            }
            "next" -> c.seekToNextMediaItem()
            "prev" -> c.seekToPrevious()
            "seek" -> c.seekTo(call.argument<Number>("ms")!!.toLong())
            "skipTo" -> c.seekToDefaultPosition(call.argument<Number>("index")!!.toInt())
            "speed" -> c.playbackParameters = PlaybackParameters(call.argument<Number>("value")!!.toFloat())
            "shuffle" -> c.shuffleModeEnabled = call.argument<Boolean>("value") == true
            "repeat" -> c.repeatMode = call.argument<Number>("value")!!.toInt()
            "move" -> {
                val from = call.argument<Number>("from")!!.toInt()
                val to = call.argument<Number>("to")!!.toInt()
                if (from in 0 until c.mediaItemCount && to in 0 until c.mediaItemCount) c.moveMediaItem(from, to)
            }
            "remove" -> {
                val i = call.argument<Number>("index")!!.toInt()
                if (i in 0 until c.mediaItemCount) c.removeMediaItem(i)
            }
            "clearQueue" -> {
                val keep = c.currentMediaItemIndex
                for (i in c.mediaItemCount - 1 downTo 0) if (i != keep) c.removeMediaItem(i)
            }
            "stop" -> {
                restoreTries = 3
                appContext?.getSharedPreferences("playback", Context.MODE_PRIVATE)?.edit()?.remove("queue_state")?.apply()
                cancelSleep()
                c.stop()
                c.clearMediaItems()
            }
            "sleep" -> {
                cancelSleep()
                val minutes = call.argument<Number>("minutes")!!.toInt()
                if (minutes > 0) {
                    val ms = minutes * 60_000L
                    sleepEndsAt = System.currentTimeMillis() + ms
                    val task = Runnable {
                        controller?.pause()
                        sleepEndsAt = 0L
                        sleepTask = null
                    }
                    sleepTask = task
                    main.postDelayed(task, ms)
                }
            }
        }
        return null
    }
}
