package com.vidora.vidora

import android.app.PendingIntent
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** Session command: swap the current item for a merged video-only + audio-only pair (qualities above the muxed ones). */
const val CMD_MERGE="ib_merge"

/**
 * Owns the single ExoPlayer. Because playback lives in this foreground service, audio and video keep
 * playing with the screen off or the app closed, and the media notification (play/pause, previous,
 * next, seek) and lock-screen controls come from the Media3 session.
 */
class PlaybackService: MediaSessionService() {
    private lateinit var session:MediaSession
    private val handler=Handler(Looper.getMainLooper())
    private val positions by lazy { getSharedPreferences("playback",MODE_PRIVATE) }
    private val checkpoint=object:Runnable {
        override fun run() { remember(); handler.postDelayed(this,5000) }
    }
    private fun remember() {
        val player=session.player
        player.currentMediaItem?.let {
            val ended=player.playbackState==Player.STATE_ENDED
            if(player.playbackState==Player.STATE_IDLE && player.currentPosition==0L) return
            val e=positions.edit().putLong(it.mediaId,if(ended) 0 else player.currentPosition)
            if(player.duration>0) e.putLong("d:"+it.mediaId,player.duration)
            e.apply()
        }
    }
    private lateinit var exo:ExoPlayer
    private lateinit var dataSources:DataSource.Factory

    /** Video-only + audio-only from the same page, played together; the item keeps its id, title and place in the queue. */
    private fun mergeItem(args:Bundle) {
        val page=args.getString("page") ?: return
        val videoUrl=args.getString("video") ?: return
        val audioUrl=args.getString("audio") ?: return
        val pos=args.getLong("pos",0L)
        val idx=(0 until exo.mediaItemCount).firstOrNull { exo.getMediaItemAt(it).mediaId==page } ?: return
        val old=exo.getMediaItemAt(idx)
        val extras=Bundle(old.mediaMetadata.extras ?: Bundle()).apply {
            putString("kind","video"); putInt("height",args.getInt("height",0)); putString("track",args.getString("track") ?: "")
        }
        val meta=old.mediaMetadata.buildUpon().setExtras(extras).build()
        val factory=ProgressiveMediaSource.Factory(dataSources)
        val video=factory.createMediaSource(MediaItem.Builder().setMediaId(page).setUri(videoUrl).setMediaMetadata(meta).build())
        val audio=factory.createMediaSource(MediaItem.fromUri(audioUrl))
        val wasCurrent=idx==exo.currentMediaItemIndex
        exo.addMediaSource(idx+1,MergingMediaSource(video,audio))
        exo.removeMediaItem(idx)
        if(wasCurrent) { exo.seekTo(idx,pos); exo.prepare(); exo.play() }
    }

    private val sessionCallback=object:MediaSession.Callback {
        override fun onConnect(session:MediaSession,controller:MediaSession.ControllerInfo):MediaSession.ConnectionResult {
            val commands=MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS.buildUpon().add(SessionCommand(CMD_MERGE,Bundle.EMPTY)).build()
            return MediaSession.ConnectionResult.AcceptedResultBuilder(session).setAvailableSessionCommands(commands).build()
        }
        override fun onCustomCommand(session:MediaSession,controller:MediaSession.ControllerInfo,customCommand:SessionCommand,args:Bundle):ListenableFuture<SessionResult> {
            if(customCommand.customAction==CMD_MERGE) {
                runCatching { mergeItem(args) }
                return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
            }
            return Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_NOT_SUPPORTED))
        }
    }

    override fun onCreate() {
        super.onCreate()
        // No fixed User-Agent on the factory: the resolver below sends the one that matches each stream link
        // (a link resolved by the Android/iOS client is refused when fetched with a desktop identity).
        val http=DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true).setConnectTimeoutMs(10000).setReadTimeoutMs(15000)
        val resolver=ResolvingDataSource.Resolver { spec:DataSpec ->
            val scheme=spec.uri.scheme
            if(scheme=="http" || scheme=="https") spec.withAdditionalHeaders(StreamResolver.headersFor(spec.uri.toString())) else spec
        }
        dataSources=ResolvingDataSource.Factory(DefaultDataSource.Factory(this,http),resolver)
        // Starts playing after half a second of data and keeps the buffer modest, so a stream starts fast.
        val loadControl=DefaultLoadControl.Builder()
            .setBufferDurationsMs(1500,30000,500,1000)
            .setBackBuffer(10000,false)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()
        val player=ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSources))
            .setLoadControl(loadControl)
            .setSeekBackIncrementMs(10000)
            .setSeekForwardIncrementMs(10000)
            .build()
        exo=player
        player.setAudioAttributes(AudioAttributes.DEFAULT,true)
        AudioFx.attach(this,player.audioSessionId)
        player.addListener(object:Player.Listener {
            override fun onAudioSessionIdChanged(audioSessionId:Int) { AudioFx.attach(this@PlaybackService,audioSessionId) }
            // A dead link (expired, refused, throttled) is looked up again by itself, then with another client, then with yt-dlp.
            override fun onPlayerError(error:PlaybackException) { StreamRecovery.recover(this@PlaybackService,player,false) }
            override fun onPlaybackStateChanged(state:Int) { if(state==Player.STATE_READY) StreamRecovery.succeeded(player.currentMediaItem?.mediaId) }
        })
        player.setHandleAudioBecomingNoisy(true)
        player.setWakeMode(C.WAKE_MODE_NETWORK)
        val open=PendingIntent.getActivity(this,0,
            requireNotNull(packageManager.getLaunchIntentForPackage(packageName)),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session=MediaSession.Builder(this,player).setSessionActivity(open).setCallback(sessionCallback).build()
        setMediaNotificationProvider(androidx.media3.session.DefaultMediaNotificationProvider.Builder(this).build().also { it.setSmallIcon(R.drawable.ic_stat_ibetoo) })
        handler.post(checkpoint)
    }
    override fun onGetSession(controllerInfo:MediaSession.ControllerInfo):MediaSession? =
        if(controllerInfo.packageName==packageName || controllerInfo.isTrusted) session else null
    override fun onDestroy() {
        handler.removeCallbacks(checkpoint); remember(); AudioFx.release(); session.player.release(); session.release(); super.onDestroy()
    }
}
