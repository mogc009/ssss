package com.vidora.vidora

import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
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

    fun connect(ctx: Context) {
        if (future != null) return
        val app = ctx.applicationContext
        appContext = app
        val f = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()
        future = f
        f.addListener({
            controller = runCatching { f.get() }.getOrNull()
            if (controller == null) future = null
        }, ContextCompat.getMainExecutor(app))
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
        val item = MediaItem.Builder().setMediaId(page).setUri(stream).setMediaMetadata(meta.build()).build()
        val saved = appContext?.getSharedPreferences("playback", Context.MODE_PRIVATE)?.getLong(page, 0) ?: 0L
        c.setMediaItem(item, saved)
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
            "state" -> return state()
            "queue" -> {
                if (c == null) return emptyList<Map<String, Any?>>()
                return (0 until c.mediaItemCount).map { i ->
                    val it = c.getMediaItemAt(i)
                    mapOf("uri" to it.mediaId, "title" to titleOf(it))
                }
            }
        }
        if (c == null) return null
        when (op) {
            "playStream" -> playStream(c, call)
            "retry" -> { c.prepare(); c.play() }
            "toggle" -> {
                if (c.isPlaying) c.pause() else {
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
            "stop" -> {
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
