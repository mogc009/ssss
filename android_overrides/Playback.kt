package com.vidora.vidora

import android.app.PendingIntent
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

private const val STREAM_UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"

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
    override fun onCreate() {
        super.onCreate()
        // Network streams (audio-only listening) use a desktop identity, matching how the link was resolved.
        val http=DefaultHttpDataSource.Factory().setUserAgent(STREAM_UA).setConnectTimeoutMs(15000).setReadTimeoutMs(20000)
        val player=ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(this,http)))
            .setSeekBackIncrementMs(10000)
            .setSeekForwardIncrementMs(10000)
            .build()
        player.setAudioAttributes(AudioAttributes.DEFAULT,true)
        AudioFx.attach(this,player.audioSessionId)
        player.addListener(object:Player.Listener {
            override fun onAudioSessionIdChanged(audioSessionId:Int) { AudioFx.attach(this@PlaybackService,audioSessionId) }
        })
        player.setHandleAudioBecomingNoisy(true)
        player.setWakeMode(C.WAKE_MODE_NETWORK)
        val open=PendingIntent.getActivity(this,0,
            requireNotNull(packageManager.getLaunchIntentForPackage(packageName)),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session=MediaSession.Builder(this,player).setSessionActivity(open).build()
        setMediaNotificationProvider(androidx.media3.session.DefaultMediaNotificationProvider.Builder(this).build().also { it.setSmallIcon(R.drawable.ic_stat_ibetoo) })
        handler.post(checkpoint)
    }
    override fun onGetSession(controllerInfo:MediaSession.ControllerInfo):MediaSession? =
        if(controllerInfo.packageName==packageName || controllerInfo.isTrusted) session else null
    override fun onDestroy() {
        handler.removeCallbacks(checkpoint); remember(); AudioFx.release(); session.player.release(); session.release(); super.onDestroy()
    }
}
