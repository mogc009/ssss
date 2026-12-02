package com.vidora.vidora

import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.session.MediaController
import androidx.media3.session.SessionCommand

/**
 * Quality and audio-language switching for a YouTube video playing in the native player.
 * Heights that exist as a muxed stream just swap the link; higher ones (and any non-default dubbing language) play
 * a video-only and an audio-only stream together, merged inside the playback service.
 */
object QualityControl {
    class Options(val resolved: StreamResolver.Resolved) {
        val heights: List<Pair<Int, Boolean>> = StreamResolver.qualities(resolved)
        val tracks: List<StreamResolver.Fmt> = StreamResolver.audioTracks(resolved)
    }

    /** Blocking (network): call off the main thread. Null when the item is not a YouTube video. */
    fun load(page: String): Options? {
        val id = StreamResolver.videoId(page) ?: return null
        return Options(StreamResolver.resolve(id))
    }

    /** Last chosen height (0 = automatic), shared by the player and the watch page. */
    fun savedHeight(ctx: android.content.Context): Int =
        ctx.getSharedPreferences("playback", android.content.Context.MODE_PRIVATE).getInt("pref_height", 0)

    fun saveHeight(ctx: android.content.Context, h: Int) {
        ctx.getSharedPreferences("playback", android.content.Context.MODE_PRIVATE).edit().putInt("pref_height", h).apply()
    }

    private fun mp4(f: StreamResolver.Fmt) = f.mime.contains("mp4")

    /** Applies [height] (0 = automatic) and [trackId] (null/"" = the default language) to the item with id [page]. Main thread. */
    fun apply(c: MediaController, page: String, o: Options, height: Int, trackId: String?) {
        val r = o.resolved
        val index = (0 until c.mediaItemCount).firstOrNull { c.getMediaItemAt(it).mediaId == page } ?: return
        val old = c.getMediaItemAt(index)
        val current = index == c.currentMediaItemIndex
        val pos = c.currentPosition
        val defaultTrack = o.tracks.firstOrNull { it.trackDefault }?.trackId ?: o.tracks.firstOrNull()?.trackId ?: ""
        val wantsOtherLanguage = !trackId.isNullOrEmpty() && o.tracks.isNotEmpty() && trackId != defaultTrack

        val autoMuxed = StreamResolver.pickMuxed(r, 0)
        val targetHeight = when {
            height > 0 -> height
            else -> autoMuxed?.height ?: (old.mediaMetadata.extras?.getInt("height", 0) ?: 0)
        }
        val exactMuxed = r.formats.firstOrNull { it.hasAudio && it.hasVideo && mp4(it) && it.height == targetHeight }

        if (!wantsOtherLanguage && exactMuxed != null) {
            val info = mapOf("stream" to exactMuxed.url, "client" to r.client, "height" to exactMuxed.height)
            val fresh: MediaItem = StreamResolver.item(page, info, old.mediaMetadata, "video")
            c.replaceMediaItem(index, fresh)
            if (current) { c.seekTo(index, pos); c.prepare(); c.play() }
            return
        }
        val video = StreamResolver.pickVideoOnly(r, targetHeight)
            ?: r.formats.filter { it.hasVideo && !it.hasAudio && it.height in 1..targetHeight }.maxByOrNull { it.height }
            ?: return
        val audio = StreamResolver.pickAudio(r, false, if (wantsOtherLanguage) trackId else null) ?: return
        val args = Bundle().apply {
            putString("page", page); putString("video", video.url); putString("audio", audio.url)
            putInt("height", video.height); putLong("pos", pos); putString("track", trackId ?: "")
        }
        c.sendCustomCommand(SessionCommand(CMD_MERGE, Bundle.EMPTY), args)
    }
}
