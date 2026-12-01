package com.vidora.vidora

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.TextUtils
import android.util.Rational
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.google.common.util.concurrent.ListenableFuture
import kotlin.math.abs

private const val BRAND = 0xFFFCD535.toInt()
private const val INK = 0xFF181A20.toInt()

/**
 * Full-screen video player with its own controls and touch gestures:
 * tap = show/hide, double tap sides = 10 s, long press = 2x while held,
 * horizontal swipe = seek, vertical swipe left/right = brightness/volume.
 */
class PlaybackActivity : Activity() {
    private lateinit var view: PlayerView
    private lateinit var binding: ListenableFuture<MediaController>
    private lateinit var controls: FrameLayout
    private lateinit var gestureLayer: View
    private lateinit var titleView: TextView
    private lateinit var playButton: ImageView
    private lateinit var prevButton: ImageView
    private lateinit var nextButton: ImageView
    private lateinit var repeatButton: ImageView
    private lateinit var seekBar: SeekBar
    private lateinit var positionView: TextView
    private lateinit var durationView: TextView
    private lateinit var speedView: TextView
    private lateinit var hud: TextView
    private lateinit var spinner: ProgressBar
    private lateinit var unlockButton: ImageView
    private var controller: MediaController? = null
    private val handler = Handler(Looper.getMainLooper())
    private val audioManager by lazy { getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    private var locked = false
    private var controlsShown = true
    private var scrubbing = false
    private var resizeIndex = 0
    private val speeds = floatArrayOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f)

    // gesture state
    private var mode = 0 // 0 none, 1 seek, 2 brightness, 3 volume, 4 speed hold
    private var startPosition = 0L
    private var targetPosition = 0L
    private var startLevel = 0f
    private var speedBeforeHold = 1f

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun speedLabel(s: Float) = (if (s == s.toInt().toFloat()) s.toInt().toString() else s.toString()) + "x"
    private fun clock(ms: Long): String {
        val total = (ms.coerceAtLeast(0) / 1000)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) String.format(java.util.Locale.US, "%d:%02d:%02d", h, m, s)
        else String.format(java.util.Locale.US, "%02d:%02d", m, s)
    }

    private val ticker = object : Runnable {
        override fun run() {
            refreshProgress()
            handler.postDelayed(this, 400)
        }
    }
    private val autoHide = Runnable { if (controller?.isPlaying == true && !scrubbing) showControls(false) }
    private val hideHud = Runnable { hud.animate().alpha(0f).setDuration(220).start() }
    private val hideUnlock = Runnable { unlockButton.visibility = View.GONE }

    private val listener = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) { refreshState() }
        override fun onPlayerError(error: PlaybackException) {
            Toast.makeText(this@PlaybackActivity, "تعذر تشغيل الفيديو (" + error.errorCodeName + ")", Toast.LENGTH_LONG).show()
            showControls(true)
        }
    }

    // ------------------------------------------------------------------ view building

    private fun circle(color: Int) = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(color) }

    private fun icon(res: Int, description: String, size: Int = 48, padding: Int = 12, onClick: () -> Unit): ImageView =
        ImageView(this).apply {
            setImageResource(res)
            contentDescription = description
            setPadding(dp(padding), dp(padding), dp(padding), dp(padding))
            background = RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), null, circle(Color.WHITE))
            layoutParams = LinearLayout.LayoutParams(dp(size), dp(size))
            setOnClickListener { onClick(); scheduleHide() }
        }

    private fun label(size: Float, bold: Boolean = false) = TextView(this).apply {
        setTextColor(Color.WHITE)
        textSize = size
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun gap(view: View, start: Int = 0, end: Int = 0): View {
        (view.layoutParams as LinearLayout.LayoutParams).apply { marginStart = dp(start); marginEnd = dp(end) }
        return view
    }

    private fun scrim(top: Boolean) = View(this).apply {
        background = GradientDrawable(
            if (top) GradientDrawable.Orientation.TOP_BOTTOM else GradientDrawable.Orientation.BOTTOM_TOP,
            intArrayOf(0xCC000000.toInt(), 0x00000000)
        )
    }

    private fun buildControls(): FrameLayout {
        val layer = FrameLayout(this)
        layer.layoutDirection = View.LAYOUT_DIRECTION_LTR
        layer.addView(scrim(true), FrameLayout.LayoutParams(-1, dp(120), Gravity.TOP))
        layer.addView(scrim(false), FrameLayout.LayoutParams(-1, dp(170), Gravity.BOTTOM))

        val top = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(8), dp(20), dp(8), 0) }
        top.addView(icon(R.drawable.ib_back, "رجوع") { finish() })
        titleView = label(15f, true).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
        }
        top.addView(titleView, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(8); marginEnd = dp(8) })
        if (packageManager.hasSystemFeature("android.software.picture_in_picture")) {
            top.addView(icon(R.drawable.ib_pip, "نافذة عائمة") { enterPip() })
        }
        top.addView(icon(R.drawable.ib_lock, "قفل الشاشة") { setLocked(true) })
        layer.addView(top, FrameLayout.LayoutParams(-1, -2, Gravity.TOP))

        val center = LinearLayout(this).apply { gravity = Gravity.CENTER }
        prevButton = icon(R.drawable.ib_prev, "السابق", 52, 12) { controller?.seekToPrevious() }
        nextButton = icon(R.drawable.ib_next, "التالي", 52, 12) { controller?.seekToNextMediaItem() }
        playButton = icon(R.drawable.ib_play, "تشغيل", 76, 18) { togglePlay() }.apply {
            background = RippleDrawable(ColorStateList.valueOf(0x50000000), circle(BRAND), null)
            imageTintList = ColorStateList.valueOf(INK)
        }
        center.addView(prevButton)
        center.addView(gap(icon(R.drawable.ib_replay, "رجوع 10 ثواني", 56, 12) { seekBy(-10000) }, 12, 12))
        center.addView(playButton)
        center.addView(gap(icon(R.drawable.ib_forward, "تقديم 10 ثواني", 56, 12) { seekBy(10000) }, 12, 12))
        center.addView(nextButton)
        layer.addView(center, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))

        val bottom = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(14), 0, dp(14), dp(14)) }
        val timeline = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        positionView = label(12.5f, true)
        durationView = label(12.5f).apply { alpha = 0.8f }
        seekBar = SeekBar(this).apply {
            max = 1000
            progressTintList = ColorStateList.valueOf(BRAND)
            thumbTintList = ColorStateList.valueOf(BRAND)
            progressBackgroundTintList = ColorStateList.valueOf(0x66FFFFFF)
            secondaryProgressTintList = ColorStateList.valueOf(0x99FFFFFF.toInt())
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, value: Int, fromUser: Boolean) {
                    val duration = controller?.duration ?: return
                    if (fromUser && duration > 0) {
                        positionView.text = clock(duration * value / 1000)
                        showHud(clock(duration * value / 1000) + " / " + clock(duration))
                    }
                }
                override fun onStartTrackingTouch(bar: SeekBar) { scrubbing = true; handler.removeCallbacks(autoHide) }
                override fun onStopTrackingTouch(bar: SeekBar) {
                    scrubbing = false
                    controller?.let { if (it.duration > 0) it.seekTo(it.duration * bar.progress / 1000) }
                    scheduleHide()
                }
            })
        }
        timeline.addView(positionView)
        timeline.addView(seekBar, LinearLayout.LayoutParams(0, dp(40), 1f))
        timeline.addView(durationView)
        bottom.addView(timeline)

        val actions = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        speedView = label(14f, true).apply {
            gravity = Gravity.CENTER
            minWidth = dp(56)
            minHeight = dp(40)
            background = GradientDrawable().apply { setColor(0x33FFFFFF); cornerRadius = dp(20).toFloat() }
            contentDescription = "سرعة التشغيل"
            text = "1x"
            setOnClickListener { cycleSpeed(); scheduleHide() }
        }
        actions.addView(speedView, LinearLayout.LayoutParams(-2, -2))
        actions.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        repeatButton = icon(R.drawable.ib_repeat, "تكرار") { cycleRepeat() }
        actions.addView(repeatButton)
        actions.addView(icon(R.drawable.ib_headphones, "تشغيل كصوت في الخلفية") {
            setVideoEnabled(false)
            Toast.makeText(this, "الصوت مستمر في الخلفية. تحكم من الإشعار أو شاشة القفل", Toast.LENGTH_SHORT).show()
            moveTaskToBack(true)
        })
        actions.addView(icon(R.drawable.ib_aspect, "مقاس الصورة") { cycleResize() })
        actions.addView(icon(R.drawable.ib_rotate, "تدوير الشاشة") {
            requestedOrientation = if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE)
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        })
        bottom.addView(actions)
        layer.addView(bottom, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        return layer
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= 28) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        view = PlayerView(this)
        view.useController = false
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        gestureLayer = View(this)
        root.addView(gestureLayer, FrameLayout.LayoutParams(-1, -1))
        spinner = ProgressBar(this).apply { indeterminateTintList = ColorStateList.valueOf(BRAND); visibility = View.GONE }
        controls = buildControls()
        root.addView(controls, FrameLayout.LayoutParams(-1, -1))
        root.addView(spinner, FrameLayout.LayoutParams(dp(96), dp(96), Gravity.CENTER))
        hud = label(18f, true).apply {
            alpha = 0f
            gravity = Gravity.CENTER
            setPadding(dp(22), dp(12), dp(22), dp(12))
            background = GradientDrawable().apply { setColor(0xCC000000.toInt()); cornerRadius = dp(24).toFloat() }
        }
        root.addView(hud, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.TOP).apply { topMargin = dp(88) })
        unlockButton = icon(R.drawable.ib_lock, "فتح القفل", 60, 16) { setLocked(false) }.apply {
            background = circle(0xCC000000.toInt())
            imageTintList = ColorStateList.valueOf(BRAND)
            visibility = View.GONE
        }
        root.addView(unlockButton, FrameLayout.LayoutParams(dp(60), dp(60), Gravity.CENTER_VERTICAL or Gravity.START).apply { marginStart = dp(24) })
        setContentView(root)
        installGestures()

        binding = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
        binding.addListener({
            if (isDestroyed || isFinishing) return@addListener
            val p = runCatching { binding.get() }.getOrElse { finish(); return@addListener }
            controller = p
            view.player = p
            p.addListener(listener)
            setVideoEnabled(true)
            load(p)
            refreshState()
            scheduleHide()
        }, mainExecutor)
    }

    // ------------------------------------------------------------------ gestures

    private fun installGestures() {
        val slop = ViewConfiguration.get(this).scaledTouchSlop
        var downX = 0f
        var downY = 0f
        var lastTapSeek = 0L
        val detector = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true
            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (locked) {
                    unlockButton.visibility = View.VISIBLE
                    handler.removeCallbacks(hideUnlock)
                    handler.postDelayed(hideUnlock, 2500)
                } else if (SystemClock.elapsedRealtime() - lastTapSeek > 600) {
                    showControls(!controlsShown)
                }
                return true
            }
            override fun onDoubleTap(e: MotionEvent): Boolean {
                if (locked) return true
                val third = gestureLayer.width / 3f
                lastTapSeek = SystemClock.elapsedRealtime()
                when {
                    e.x < third -> { seekBy(-10000); showHud("« 10 ثواني") }
                    e.x > third * 2 -> { seekBy(10000); showHud("10 ثواني »") }
                    else -> togglePlay()
                }
                return true
            }
            override fun onLongPress(e: MotionEvent) {
                val p = controller ?: return
                if (locked || mode != 0 || !p.isPlaying) return
                mode = 4
                speedBeforeHold = p.playbackParameters.speed
                p.setPlaybackSpeed(2f)
                gestureLayer.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                showHud("2x ▶▶", sticky = true)
            }
        })
        gestureLayer.setOnTouchListener { _, e ->
            detector.onTouchEvent(e)
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> { downX = e.x; downY = e.y; mode = 0 }
                MotionEvent.ACTION_MOVE -> if (!locked && e.pointerCount == 1) {
                    val dx = e.x - downX
                    val dy = e.y - downY
                    // Ignore swipes that start on the system gesture edges.
                    val edge = downY < dp(48) || downY > gestureLayer.height - dp(48)
                    if (mode == 0 && !edge && (abs(dx) > slop * 2 || abs(dy) > slop * 2)) beginSwipe(abs(dx) > abs(dy), downX)
                    updateSwipe(dx, dy)
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> endSwipe(e.actionMasked == MotionEvent.ACTION_UP)
            }
            true
        }
    }

    private fun beginSwipe(horizontal: Boolean, x: Float) {
        val p = controller ?: return
        if (horizontal) {
            if (p.duration <= 0) return
            mode = 1
            startPosition = p.currentPosition
            targetPosition = startPosition
        } else if (x < gestureLayer.width / 2f) {
            mode = 2
            val current = window.attributes.screenBrightness
            startLevel = if (current < 0) 0.5f else current
        } else {
            mode = 3
            startLevel = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() /
                audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        }
    }

    private fun updateSwipe(dx: Float, dy: Float) {
        val p = controller ?: return
        val height = gestureLayer.height.coerceAtLeast(1)
        val width = gestureLayer.width.coerceAtLeast(1)
        when (mode) {
            1 -> {
                val range = minOf(p.duration, 180000L)
                targetPosition = (startPosition + (dx / width * range).toLong()).coerceIn(0, p.duration.coerceAtLeast(0))
                val delta = targetPosition - startPosition
                showHud((if (delta >= 0) "+" else "−") + clock(abs(delta)) + "   " + clock(targetPosition), sticky = true)
            }
            2 -> {
                val level = (startLevel - dy / (height * 0.8f)).coerceIn(0.02f, 1f)
                window.attributes = window.attributes.apply { screenBrightness = level }
                showHud("☀ السطوع " + (level * 100).toInt() + "%", sticky = true)
            }
            3 -> {
                val level = (startLevel - dy / (height * 0.8f)).coerceIn(0f, 1f)
                val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                runCatching { audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(level * max), 0) }
                showHud("♪ الصوت " + (level * 100).toInt() + "%", sticky = true)
            }
        }
    }

    private fun endSwipe(commit: Boolean) {
        if (mode == 1 && commit) controller?.seekTo(targetPosition)
        if (mode == 4) controller?.setPlaybackSpeed(speedBeforeHold)
        if (mode != 0) {
            handler.removeCallbacks(hideHud)
            handler.postDelayed(hideHud, 350)
        }
        mode = 0
    }

    // ------------------------------------------------------------------ actions & state

    private fun showHud(text: String, sticky: Boolean = false) {
        handler.removeCallbacks(hideHud)
        hud.animate().cancel()
        hud.text = text
        hud.alpha = 1f
        if (!sticky) handler.postDelayed(hideHud, 700)
    }

    private fun showControls(show: Boolean) {
        controlsShown = show
        controls.animate().cancel()
        if (show) {
            controls.visibility = View.VISIBLE
            controls.animate().alpha(1f).setDuration(180).start()
            refreshProgress()
            handler.removeCallbacks(ticker)
            handler.post(ticker)
            scheduleHide()
        } else {
            handler.removeCallbacks(ticker)
            controls.animate().alpha(0f).setDuration(220).withEndAction { if (!controlsShown) controls.visibility = View.GONE }.start()
        }
        immersive(!show)
    }

    private fun scheduleHide() {
        handler.removeCallbacks(autoHide)
        handler.postDelayed(autoHide, 3500)
    }

    @Suppress("DEPRECATION")
    private fun immersive(on: Boolean) {
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            (if (on) View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY else 0)
    }

    private fun setLocked(value: Boolean) {
        locked = value
        handler.removeCallbacks(hideUnlock)
        if (value) {
            showControls(false)
            unlockButton.visibility = View.VISIBLE
            handler.postDelayed(hideUnlock, 2500)
        } else {
            unlockButton.visibility = View.GONE
            showControls(true)
        }
    }

    private fun togglePlay() {
        val p = controller ?: return
        if (p.isPlaying) p.pause() else {
            if (p.playbackState == Player.STATE_ENDED) p.seekTo(0)
            if (p.playbackState == Player.STATE_IDLE) p.prepare()
            p.play()
        }
    }

    private fun seekBy(delta: Long) {
        val p = controller ?: return
        val max = if (p.duration > 0) p.duration else Long.MAX_VALUE
        p.seekTo((p.currentPosition + delta).coerceIn(0, max))
        refreshProgress()
    }

    private fun cycleSpeed() {
        val p = controller ?: return
        val i = speeds.indexOfFirst { it == p.playbackParameters.speed }
        val next = speeds[(i + 1) % speeds.size]
        p.setPlaybackSpeed(next)
        showHud("السرعة " + speedLabel(next))
    }

    private fun cycleRepeat() {
        val p = controller ?: return
        p.repeatMode = (p.repeatMode + 1) % 3
        showHud(
            when (p.repeatMode) {
                Player.REPEAT_MODE_ONE -> "تكرار الفيديو الحالي"
                Player.REPEAT_MODE_ALL -> "تكرار القائمة"
                else -> "بدون تكرار"
            }
        )
    }

    private fun cycleResize() {
        resizeIndex = (resizeIndex + 1) % 3
        view.resizeMode = when (resizeIndex) {
            1 -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
            2 -> AspectRatioFrameLayout.RESIZE_MODE_FILL
            else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
        }
        showHud(arrayOf("ملاءمة الشاشة", "تكبير وقص", "ملء الشاشة")[resizeIndex])
    }

    private fun refreshProgress() {
        val p = controller ?: return
        val duration = p.duration.coerceAtLeast(0)
        durationView.text = clock(duration)
        if (scrubbing) return
        positionView.text = clock(p.currentPosition)
        seekBar.progress = if (duration > 0) (p.currentPosition * 1000 / duration).toInt() else 0
        seekBar.secondaryProgress = if (duration > 0) (p.bufferedPosition * 1000 / duration).toInt() else 0
    }

    private fun refreshState() {
        val p = controller ?: return
        playButton.setImageResource(if (p.isPlaying) R.drawable.ib_pause else R.drawable.ib_play)
        playButton.contentDescription = if (p.isPlaying) "إيقاف مؤقت" else "تشغيل"
        val buffering = p.playbackState == Player.STATE_BUFFERING
        spinner.visibility = if (buffering) View.VISIBLE else View.GONE
        playButton.alpha = if (buffering) 0f else 1f
        val item = p.currentMediaItem
        titleView.text = item?.mediaMetadata?.title ?: item?.mediaId?.substringAfterLast('/') ?: ""
        speedView.text = speedLabel(p.playbackParameters.speed)
        prevButton.alpha = if (p.hasPreviousMediaItem()) 1f else 0.45f
        nextButton.isEnabled = p.hasNextMediaItem()
        nextButton.alpha = if (p.hasNextMediaItem()) 1f else 0.35f
        repeatButton.imageTintList = ColorStateList.valueOf(if (p.repeatMode == Player.REPEAT_MODE_OFF) Color.WHITE else BRAND)
        repeatButton.setImageResource(if (p.repeatMode == Player.REPEAT_MODE_ONE) R.drawable.ib_repeat_one else R.drawable.ib_repeat)
        refreshProgress()
    }

    /** Starts the requested item (with an optional ordered queue and start position) unless it is already playing. */
    private fun load(p: MediaController) {
        val uri = intent.dataString ?: return
        if (p.currentMediaItem?.mediaId != uri) {
            val uris = intent.getStringArrayExtra("uris")
            val titles = intent.getStringArrayExtra("titles")
            val prefs = getSharedPreferences("playback", MODE_PRIVATE)
            val list: List<MediaItem>
            val index: Int
            if (uris != null && uris.isNotEmpty()) {
                list = uris.mapIndexed { i, u ->
                    MediaItem.Builder().setMediaId(u).setUri(u)
                        .setMediaMetadata(MediaMetadata.Builder().setTitle(titles?.getOrNull(i)).build()).build()
                }
                index = list.indexOfFirst { it.mediaId == uri }
            } else {
                val items = DownloadRuntime.get(this).playlist(intent.getBooleanExtra("audio", false))
                index = items.indexOfFirst { it.mediaId == uri }
                list = if (index < 0) listOf(MediaItem.Builder().setMediaId(uri).setUri(uri).build()) else items
            }
            val start = intent.getLongExtra("start", -1L)
            p.setMediaItems(list, index.coerceAtLeast(0), if (start >= 0) start else prefs.getLong(uri, 0))
            p.prepare()
        }
        p.play()
    }

    private fun setVideoEnabled(enabled: Boolean) {
        val p = controller ?: return
        runCatching {
            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, !enabled).build()
        }
    }

    private fun enterPip() {
        val size = controller?.videoSize
        val builder = PictureInPictureParams.Builder()
        if (size != null && size.width > 0 && size.height > 0) {
            val ratio = size.width.toFloat() / size.height
            if (ratio > 0.42f && ratio < 2.39f) builder.setAspectRatio(Rational(size.width, size.height))
        }
        runCatching { enterPictureInPictureMode(builder.build()) }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (isInPictureInPictureMode) {
            showControls(false)
            unlockButton.visibility = View.GONE
            hud.alpha = 0f
        } else if (!locked) showControls(true)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) immersive(!controlsShown)
    }

    override fun onNewIntent(i: Intent) {
        super.onNewIntent(i)
        setIntent(i)
        controller?.let { load(it) }
    }

    override fun onStart() {
        super.onStart()
        setVideoEnabled(true)
        if (controlsShown) { handler.removeCallbacks(ticker); handler.post(ticker) }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        val p = controller ?: return
        val videoOn = !p.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_VIDEO)
        if (videoOn && p.isPlaying && packageManager.hasSystemFeature("android.software.picture_in_picture")) enterPip()
    }

    /** Leaving the screen never stops playback: video drops its picture and keeps playing as audio. */
    override fun onStop() {
        handler.removeCallbacks(ticker)
        if (!isChangingConfigurations && !isInPictureInPictureMode) setVideoEnabled(false)
        super.onStop()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        controller?.removeListener(listener)
        view.player = null
        MediaController.releaseFuture(binding)
        super.onDestroy()
    }
}
