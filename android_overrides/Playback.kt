package com.vidora.vidora

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.media3.common.*
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.*
import androidx.media3.ui.PlayerView
import com.google.common.util.concurrent.ListenableFuture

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
            val e=positions.edit().putLong(it.mediaId,if(ended) 0 else player.currentPosition)
            if(player.duration>0) e.putLong("d:"+it.mediaId,player.duration)
            e.apply()
        }
    }
    override fun onCreate() {
        super.onCreate()
        val player=ExoPlayer.Builder(this).build()
        player.setAudioAttributes(AudioAttributes.DEFAULT,true)
        player.setHandleAudioBecomingNoisy(true)
        player.setWakeMode(C.WAKE_MODE_LOCAL)
        val open=PendingIntent.getActivity(this,0,
            Intent(this,PlaybackActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session=MediaSession.Builder(this,player).setSessionActivity(open).build()
        handler.post(checkpoint)
    }
    override fun onGetSession(controllerInfo:MediaSession.ControllerInfo):MediaSession? =
        if(controllerInfo.packageName==packageName || controllerInfo.isTrusted) session else null
    override fun onDestroy() {
        handler.removeCallbacks(checkpoint); remember(); session.player.release(); session.release(); super.onDestroy()
    }
}

class PlaybackActivity: Activity() {
    private lateinit var view:PlayerView
    private lateinit var binding:ListenableFuture<MediaController>
    private lateinit var overlay:LinearLayout
    private lateinit var speedChip:TextView
    private var controller:MediaController?=null
    private var audio=false
    private val speeds=floatArrayOf(1f,1.25f,1.5f,2f,0.75f)
    private val speedListener=object:Player.Listener {
        override fun onPlaybackParametersChanged(p:PlaybackParameters) { speedChip.text=speedLabel(p.speed) }
    }

    private fun dp(v:Int)=(v*resources.displayMetrics.density).toInt()
    private fun speedLabel(s:Float)=(if(s==s.toInt().toFloat()) s.toInt().toString() else s.toString())+"x"
    private fun chip(label:String,desc:String,onClick:()->Unit):TextView=TextView(this).apply {
        text=label; contentDescription=desc; setTextColor(Color.WHITE); textSize=14f; gravity=Gravity.CENTER
        minWidth=dp(48); minHeight=dp(40)
        setPadding(dp(14),dp(8),dp(14),dp(8))
        background=GradientDrawable().apply { setColor(0x99000000.toInt()); cornerRadius=dp(8).toFloat() }
        setOnClickListener { onClick() }
    }

    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        audio=intent.getBooleanExtra("audio",false)
        view=PlayerView(this)
        val root=FrameLayout(this)
        root.addView(view)
        view.setShowNextButton(true)
        view.setShowPreviousButton(true)
        view.setRepeatToggleModes(RepeatModeUtilCompat.MODES)
        if(!audio) view.keepScreenOn=true else view.controllerShowTimeoutMs=0

        overlay=LinearLayout(this).apply { orientation=LinearLayout.HORIZONTAL }
        overlay.addView(chip("↓","تشغيل في الخلفية") {
            Toast.makeText(this,"التشغيل مستمر في الخلفية. تحكم من الإشعار",Toast.LENGTH_SHORT).show()
            moveTaskToBack(true)
        })
        speedChip=chip("1x","سرعة التشغيل") {
            val p=controller ?: return@chip
            val i=speeds.indexOfFirst { it==p.playbackParameters.speed }
            p.setPlaybackSpeed(speeds[(i+1)%speeds.size])
        }
        overlay.addView(speedChip,LinearLayout.LayoutParams(-2,-2).apply { marginStart=dp(8) })
        if(!audio) {
            overlay.addView(chip("↻","تدوير الشاشة") {
                requestedOrientation=if(resources.configuration.orientation==android.content.res.Configuration.ORIENTATION_LANDSCAPE)
                  ActivityInfo.SCREEN_ORIENTATION_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            },LinearLayout.LayoutParams(-2,-2).apply { marginStart=dp(8) })
        }
        root.addView(overlay,FrameLayout.LayoutParams(-2,-2,Gravity.TOP or Gravity.END).apply { topMargin=dp(40); marginEnd=dp(12) })
        view.setControllerVisibilityListener(PlayerView.ControllerVisibilityListener { v ->
            overlay.visibility=if(v==View.VISIBLE) View.VISIBLE else View.GONE
        })
        setContentView(root)

        val detector=GestureDetector(this,object:GestureDetector.SimpleOnGestureListener(){
            override fun onDown(e:MotionEvent)=true
            override fun onSingleTapConfirmed(e:MotionEvent):Boolean {
                if(audio) return true
                if(view.isControllerFullyVisible) view.hideController() else view.showController(); return true
            }
            override fun onDoubleTap(e:MotionEvent):Boolean {
                val delta=if(e.x>view.width/2) 10000 else -10000
                controller?.let { it.seekTo((it.currentPosition+delta).coerceAtLeast(0)) }
                Toast.makeText(this@PlaybackActivity,if(delta>0) "+10 s" else "−10 s",Toast.LENGTH_SHORT).show()
                return true
            }
        })
        view.setOnTouchListener { _,e -> detector.onTouchEvent(e) }
        binding=MediaController.Builder(this,SessionToken(this,ComponentName(this,PlaybackService::class.java))).buildAsync()
        binding.addListener({
            if(isDestroyed || isFinishing) return@addListener
            val p=runCatching { binding.get() }.getOrElse { finish(); return@addListener }
            controller=p; view.player=p
            p.addListener(speedListener)
            speedChip.text=speedLabel(p.playbackParameters.speed)
            setVideoEnabled(true)
            load(p)
        },mainExecutor)
    }

    /** Starts the requested item (with an optional ordered queue and start position) unless it is already playing. */
    private fun load(p:MediaController) {
        val uri=intent.dataString ?: return
        audio=intent.getBooleanExtra("audio",audio)
        if(p.currentMediaItem?.mediaId!=uri) {
            val uris=intent.getStringArrayExtra("uris")
            val titles=intent.getStringArrayExtra("titles")
            val prefs=getSharedPreferences("playback",MODE_PRIVATE)
            val list:List<MediaItem>
            var index:Int
            if(uris!=null && uris.isNotEmpty()) {
                list=uris.mapIndexed { i,u ->
                    MediaItem.Builder().setMediaId(u).setUri(u)
                      .setMediaMetadata(MediaMetadata.Builder().setTitle(titles?.getOrNull(i)).build()).build()
                }
                index=list.indexOfFirst { it.mediaId==uri }
            } else {
                val items=DownloadRuntime.get(this).playlist(audio)
                index=items.indexOfFirst { it.mediaId==uri }
                list=if(index<0) listOf(MediaItem.Builder().setMediaId(uri).setUri(uri).build()) else items
            }
            val start=intent.getLongExtra("start",-1L)
            p.setMediaItems(list,index.coerceAtLeast(0),if(start>=0) start else prefs.getLong(uri,0))
            p.prepare()
        }
        p.play()
    }

    private fun setVideoEnabled(enabled:Boolean) {
        val p=controller ?: return
        if(audio) return
        runCatching {
            p.trackSelectionParameters=p.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO,!enabled).build()
        }
    }

    override fun onNewIntent(i:Intent) {
        super.onNewIntent(i)
        setIntent(i)
        controller?.let { load(it) }
    }
    override fun onStart() { super.onStart(); setVideoEnabled(true) }
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if(!audio && controller?.isPlaying==true && packageManager.hasSystemFeature("android.software.picture_in_picture")) {
            enterPictureInPictureMode(PictureInPictureParams.Builder().build())
        }
    }
    /** Leaving the screen never stops playback: video drops its picture and keeps playing as audio. */
    override fun onStop() {
        if(!isChangingConfigurations && !isInPictureInPictureMode) setVideoEnabled(false)
        super.onStop()
    }
    override fun onDestroy() {
        controller?.removeListener(speedListener)
        view.player=null
        MediaController.releaseFuture(binding)
        super.onDestroy()
    }
}

private object RepeatModeUtilCompat {
    const val MODES=androidx.media3.common.util.RepeatModeUtil.REPEAT_TOGGLE_MODE_ONE or androidx.media3.common.util.RepeatModeUtil.REPEAT_TOGGLE_MODE_ALL
}
