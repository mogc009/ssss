package com.vidora.vidora

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.Surface
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/** Inline video and listening share the same timeline, surface and transport controls. */
class WatchPlayer(private val context: Context, engine: FlutterEngine) {
    private val textures = engine.renderer
    private class Session(val entry: TextureRegistry.SurfaceTextureEntry, val surface: Surface, val player: ExoPlayer) {
        var firstFrame = false
        fun release() { player.release(); surface.release(); entry.release() }
    }
    private val sessions = mutableMapOf<Long, Session>()
    private val prefs = context.getSharedPreferences("watch_quality", Context.MODE_PRIVATE)
    private fun network(): String {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        return if (cm?.getNetworkCapabilities(cm.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) "wifi" else "mobile"
    }
    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "ibetoo/watch").setMethodCallHandler { call, result ->
            try { result.success(handle(call)) }
            catch (e: Exception) { result.error("WATCH", e.message, null) }
        }
    }
    fun close() { sessions.values.forEach { it.release() }; sessions.clear() }

    private fun handle(call: MethodCall): Any? {
        when (call.method) {
            "preferences" -> return listOf("wifi", "mobile").associateWith { prefs.getInt(it, 0) }
            "preferred" -> return prefs.getInt(network(), 0)
            "save" -> {
                val key = call.argument<String>("network")!!
                val height = call.argument<Int>("height")!!
                require(key in setOf("wifi", "mobile") && height in setOf(0, 144, 240, 360, 480, 720, 1080, 1440, 2160))
                prefs.edit().putInt(key, height).apply()
                return null
            }
            "create" -> {
                val entry = textures.createSurfaceTexture()
                val surface = Surface(entry.surfaceTexture())
                val player = ExoPlayer.Builder(context).build()
                player.setAudioAttributes(androidx.media3.common.AudioAttributes.DEFAULT, true)
                player.setVideoSurface(surface)
                val session = Session(entry, surface, player)
                player.addListener(object : Player.Listener {
                    override fun onRenderedFirstFrame() { session.firstFrame = true }
                })
                sessions[entry.id()] = session
                return entry.id()
            }
        }
        val id = call.argument<Number>("id")!!.toLong()
        val s = sessions[id] ?: return null
        val p = s.player
        when (call.method) {
            "source" -> {
                fun source(url: String): androidx.media3.exoplayer.source.MediaSource {
                    val headers = StreamResolver.headersFor(url) + (call.argument<Map<String,String>>("headers") ?: emptyMap())
                    val factory = DefaultDataSource.Factory(context, OkHttpDataSource.Factory(Net.stream).setDefaultRequestProperties(headers))
                    return DefaultMediaSourceFactory(factory).createMediaSource(MediaItem.fromUri(url))
                }
                val video = source(call.argument<String>("url")!!)
                val audio = call.argument<String>("audio").orEmpty()
                s.firstFrame = false
                p.setMediaSource(if (audio.isEmpty()) video else MergingMediaSource(video, source(audio)), call.argument<Number>("position")?.toLong() ?: 0)
                p.prepare()
            }
            "audio" -> p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, call.argument<Boolean>("enabled") == true).build()
            "play" -> p.play()
            "pause" -> p.pause()
            "seek" -> p.seekTo(call.argument<Number>("position")!!.toLong())
            "dispose" -> sessions.remove(id)?.release()
            "state" -> {
                p.playerError?.let { throw IllegalStateException(it.errorCodeName, it) }
                return mapOf("ready" to (p.playbackState in setOf(Player.STATE_READY, Player.STATE_ENDED)),
                    "buffering" to (p.playbackState == Player.STATE_BUFFERING), "playing" to p.isPlaying,
                    "position" to p.currentPosition, "duration" to p.duration.coerceAtLeast(0),
                    "width" to p.videoSize.width, "height" to p.videoSize.height, "frame" to s.firstFrame)
            }
        }
        return null
    }
}
