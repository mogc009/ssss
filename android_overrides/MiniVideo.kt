package com.vidora.vidora

import android.view.Surface
import androidx.media3.common.C
import androidx.media3.session.MediaController
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/** Displays the service's existing video on Flutter's mini-player while the shell is visible. */
class MiniVideo(engine: FlutterEngine) {
    private val renderer = engine.renderer
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "ibetoo/mini_video")
    private var entry: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null
    private var attached: MediaController? = null
    private var owner: Number? = null
    private var foreground = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "attach" -> result.success(attach(call.argument<Number>("owner")!!))
                "detach" -> {
                    if (owner == call.argument<Number>("owner")) detach()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun setForeground(active: Boolean) {
        foreground = active
        if (!active) detach()
    }

    private fun attach(requestOwner: Number): Long? {
        if (!foreground) return null
        val controller = PlayerBridge.videoController() ?: return null
        if (attached != controller) {
            detach()
            val texture = renderer.createSurfaceTexture()
            val nextSurface = Surface(texture.surfaceTexture())
            entry = texture
            surface = nextSurface
            attached = controller
            controller.setVideoSurface(nextSurface)
            controller.trackSelectionParameters = controller.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, false).build()
        }
        owner = requestOwner
        return entry?.id()
    }

    fun detach() {
        val controller = attached
        attached = null
        owner = null
        if (controller != null) {
            surface?.let(controller::clearVideoSurface)
            controller.trackSelectionParameters = controller.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
        }
        surface?.release()
        surface = null
        entry?.release()
        entry = null
    }

    fun close() {
        detach()
        channel.setMethodCallHandler(null)
    }
}
