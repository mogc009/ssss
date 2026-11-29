package com.vidora.vidora

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.ComponentName
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.MotionEvent
import android.content.pm.ActivityInfo
import android.view.Gravity
import android.widget.Button
import android.widget.FrameLayout
import android.widget.Toast
import androidx.media3.common.*
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.*
import androidx.media3.ui.PlayerView
import com.google.common.util.concurrent.ListenableFuture

class PlaybackService: MediaSessionService() {
    private lateinit var session:MediaSession
    private val handler=Handler(Looper.getMainLooper())
    private val positions by lazy { getSharedPreferences("playback",MODE_PRIVATE) }
    private val checkpoint=object:Runnable {
        override fun run() { remember(); handler.postDelayed(this,5000) }
    }
    private fun remember() {
        val player=session.player
        player.currentMediaItem?.let { positions.edit().putLong(it.mediaId,if(player.playbackState==Player.STATE_ENDED) 0 else player.currentPosition).apply() }
    }
    override fun onCreate() {
        super.onCreate()
        val player=ExoPlayer.Builder(this).build()
        player.setAudioAttributes(AudioAttributes.DEFAULT,true)
        player.setHandleAudioBecomingNoisy(true)
        player.setWakeMode(C.WAKE_MODE_LOCAL)
        session=MediaSession.Builder(this,player).build()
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
    private var controller:MediaController?=null
    private var audio=false
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        audio=intent.getBooleanExtra("audio",false)
        view=PlayerView(this)
        val root=FrameLayout(this)
        root.addView(view)
        view.setShowNextButton(true)
        view.setShowPreviousButton(true)
        view.setRepeatToggleModes(androidx.media3.common.util.RepeatModeUtil.REPEAT_TOGGLE_MODE_ONE or androidx.media3.common.util.RepeatModeUtil.REPEAT_TOGGLE_MODE_ALL)
        if(!audio) {
            val rotate=Button(this).apply { text="↻"; contentDescription="تدوير الشاشة"; setOnClickListener {
                requestedOrientation=if(resources.configuration.orientation==android.content.res.Configuration.ORIENTATION_LANDSCAPE)
                  ActivityInfo.SCREEN_ORIENTATION_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            } }
            root.addView(rotate,FrameLayout.LayoutParams(-2,-2,Gravity.TOP or Gravity.END))
        }
        setContentView(root)
        val detector=GestureDetector(this,object:GestureDetector.SimpleOnGestureListener(){
            override fun onDown(e:MotionEvent)=true
            override fun onSingleTapConfirmed(e:MotionEvent):Boolean { if(view.isControllerFullyVisible) view.hideController() else view.showController(); return true }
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
            val uri=intent.dataString ?: return@addListener
            if(p.currentMediaItem?.mediaId!=uri) {
                val items=DownloadRuntime.get(this).playlist(audio)
                val index=items.indexOfFirst { it.mediaId==uri }
                val list=if(index<0) listOf(MediaItem.Builder().setMediaId(uri).setUri(uri).build()) else items
                p.setMediaItems(list,index.coerceAtLeast(0),getSharedPreferences("playback",MODE_PRIVATE).getLong(uri,0))
                p.prepare()
            }
            p.play()
        },mainExecutor)
    }
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if(!audio && controller?.isPlaying==true && packageManager.hasSystemFeature("android.software.picture_in_picture")) {
            enterPictureInPictureMode(PictureInPictureParams.Builder().build())
        }
    }
    override fun onStop() { if(!audio && !isChangingConfigurations && !isInPictureInPictureMode) controller?.pause(); super.onStop() }
    override fun onDestroy() { view.player=null; MediaController.releaseFuture(binding); super.onDestroy() }
}
