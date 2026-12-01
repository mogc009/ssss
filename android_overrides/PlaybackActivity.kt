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
import android.graphics.drawable.ClipDrawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.graphics.drawable.RippleDrawable
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.graphics.Rect
import android.text.TextUtils
import android.util.Rational
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.HorizontalScrollView
import android.widget.ProgressBar
import android.widget.ScrollView
import android.view.WindowInsets
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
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
    private var bottomBar: LinearLayout? = null
    private lateinit var positionView: TextView
    private lateinit var durationView: TextView
    private lateinit var speedView: TextView
    private lateinit var hud: TextView
    private lateinit var spinner: ProgressBar
    private lateinit var unlockButton: ImageView
    private lateinit var ccButton: ImageView
    private lateinit var subPill: TextView
    private lateinit var lockHint: TextView
    private lateinit var rootView: FrameLayout
    private var backCallback: Any? = null
    private lateinit var extSub: TextView
    private lateinit var subScrim: View
    private lateinit var subPanel: ScrollView
    private var subCues: List<SubCue> = emptyList()
    private var subDelay = 0L
    private var subName: String? = null
    private val autoPicked = HashSet<String>()
    private val subPrefs by lazy { getSharedPreferences("playback", MODE_PRIVATE) }
    private class SubCue(val start: Long, val end: Long, val text: String)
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
    private val hideUnlock = Runnable {
        unlockButton.visibility = View.GONE
        lockHint.visibility = View.GONE
    }

    private val listener = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) { refreshState() }
        override fun onTracksChanged(tracks: Tracks) { autoPickSubtitle(); refreshCc() }
        override fun onPlayerError(error: PlaybackException) {
            Toast.makeText(this@PlaybackActivity, "تعذر تشغيل الفيديو (" + error.errorCodeName + ")", Toast.LENGTH_LONG).show()
            if (!locked) showControls(true)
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

        // top bar: back, title, subtitles, picture-in-picture, picture size
        val top = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(10), dp(16), dp(10), 0) }
        top.addView(icon(R.drawable.ib_back, "رجوع", 44, 12) { finish() })
        titleView = label(14f, true).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
        }
        top.addView(titleView, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(6); marginEnd = dp(6) })
        ccButton = icon(R.drawable.ib_cc, "الترجمة", 44, 12) { showSubtitlePanel() }
        top.addView(ccButton)
        if (packageManager.hasSystemFeature("android.software.picture_in_picture")) {
            top.addView(icon(R.drawable.ib_pip, "نافذة عائمة", 44, 12) { enterPip() })
        }
        top.addView(icon(R.drawable.ib_aspect, "مقاس الصورة", 44, 12) { cycleResize() })
        layer.addView(top, FrameLayout.LayoutParams(-1, -2, Gravity.TOP))

        // centre: previous, a 60dp glass play button, next (10 s skips live on the double tap)
        val center = LinearLayout(this).apply { gravity = Gravity.CENTER }
        prevButton = icon(R.drawable.ib_prev, "السابق", 44, 10) { controller?.seekToPrevious() }
        nextButton = icon(R.drawable.ib_next, "التالي", 44, 10) { controller?.seekToNextMediaItem() }
        playButton = icon(R.drawable.ib_play, "تشغيل", 60, 17) { togglePlay() }.apply {
            val glass = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(0x29FFFFFF); setStroke(dp(1), 0x40FFFFFF) }
            background = RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), glass, null)
        }
        center.addView(prevButton)
        center.addView(gap(playButton, 34, 34))
        center.addView(nextButton)
        layer.addView(center, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))

        // bottom: times above a thin seek line, then lock / rotate / repeat / audio / speed ... subtitles
        val bottom = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(28), 0, dp(28), dp(12)) }
        bottomBar = bottom
        positionView = label(11f).apply { alpha = 0.9f; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        durationView = label(11f).apply { alpha = 0.7f; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        val times = LinearLayout(this).apply { layoutDirection = View.LAYOUT_DIRECTION_LTR }
        times.addView(positionView)
        times.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        times.addView(durationView)
        bottom.addView(times, LinearLayout.LayoutParams(-1, -2).apply { leftMargin = dp(10); rightMargin = dp(10) })
        seekBar = styledSeek(1000).apply {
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
        bottom.addView(seekBar, LinearLayout.LayoutParams(-1, dp(32)))

        val actions = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        actions.addView(icon(R.drawable.ib_lock, "قفل الشاشة", 44, 13) { setLocked(true) })
        actions.addView(icon(R.drawable.ib_rotate, "تدوير الشاشة", 44, 13) {
            requestedOrientation = if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE)
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        })
        repeatButton = icon(R.drawable.ib_repeat, "تكرار", 44, 13) { cycleRepeat() }
        actions.addView(repeatButton)
        actions.addView(icon(R.drawable.ib_headphones, "تشغيل كصوت في الخلفية", 44, 13) {
            setVideoEnabled(false)
            Toast.makeText(this, "الصوت مستمر في الخلفية. تحكم من الإشعار أو شاشة القفل", Toast.LENGTH_SHORT).show()
            moveTaskToBack(true)
        })
        speedView = label(11.5f, true).apply {
            gravity = Gravity.CENTER
            minWidth = dp(44)
            minHeight = dp(28)
            background = GradientDrawable().apply { setColor(0x24FFFFFF); cornerRadius = dp(14).toFloat() }
            contentDescription = "سرعة التشغيل"
            text = "1x"
            setOnClickListener { cycleSpeed(); scheduleHide() }
        }
        actions.addView(speedView, LinearLayout.LayoutParams(-2, dp(28)).apply { marginStart = dp(6) })
        actions.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        subPill = label(11.5f, true).apply {
            gravity = Gravity.CENTER
            minHeight = dp(28)
            setPadding(dp(12), 0, dp(12), 0)
            text = "ترجمة"
            background = GradientDrawable().apply { setColor(0x24FFFFFF); cornerRadius = dp(14).toFloat() }
            setOnClickListener { showSubtitlePanel() }
        }
        actions.addView(subPill, LinearLayout.LayoutParams(-2, dp(28)))
        bottom.addView(actions)
        layer.addView(bottom, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        // 28dp margins plus whatever the cutout / system bars take, so the timeline never touches the notch or edge
        layer.setOnApplyWindowInsetsListener { _, insets ->
            val cut = insets.displayCutout
            val bars = insets.getInsets(WindowInsets.Type.systemBars())
            val left = maxOf(cut?.safeInsetLeft ?: 0, bars.left)
            val right = maxOf(cut?.safeInsetRight ?: 0, bars.right)
            bottom.setPadding(dp(28) + left, 0, dp(28) + right, dp(12))
            insets
        }
        return layer
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (locked) { pokeLockHint(); return }
        if (subPanel.visibility == View.VISIBLE) hideSubtitlePanel() else {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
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
        rootView = root
        root.addOnLayoutChangeListener { v, l, t, r, b, _, _, _, _ ->
            if (locked && Build.VERSION.SDK_INT >= 29) v.systemGestureExclusionRects = listOf(Rect(0, 0, r - l, b - t))
        }
        view = PlayerView(this)
        view.useController = false
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        gestureLayer = View(this)
        root.addView(gestureLayer, FrameLayout.LayoutParams(-1, -1))
        spinner = ProgressBar(this).apply { indeterminateTintList = ColorStateList.valueOf(BRAND); visibility = View.GONE }
        controls = buildControls()
        root.addView(controls, FrameLayout.LayoutParams(-1, -1))
        root.addView(spinner, FrameLayout.LayoutParams(dp(56), dp(56), Gravity.CENTER))
        hud = label(18f, true).apply {
            alpha = 0f
            gravity = Gravity.CENTER
            setPadding(dp(22), dp(12), dp(22), dp(12))
            background = GradientDrawable().apply { setColor(0xCC000000.toInt()); cornerRadius = dp(24).toFloat() }
        }
        root.addView(hud, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.TOP).apply { topMargin = dp(88) })
        unlockButton = icon(R.drawable.ib_lock, "فتح القفل (ضغطة مطولة)", 44, 13) {}.apply {
            background = circle(0x99000000.toInt())
            imageTintList = ColorStateList.valueOf(BRAND)
            visibility = View.GONE
            setOnClickListener { pokeLockHint() }
            setOnLongClickListener {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                setLocked(false)
                true
            }
        }
        root.addView(unlockButton, FrameLayout.LayoutParams(dp(44), dp(44), Gravity.BOTTOM or Gravity.LEFT).apply { leftMargin = dp(24); bottomMargin = dp(24) })
        lockHint = label(13f).apply {
            text = "المشغل مقفول. اضغط مطولا على القفل للفتح"
            alpha = 0.85f
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(16), dp(8), dp(16), dp(8))
            background = GradientDrawable().apply { setColor(0x99000000.toInt()); cornerRadius = dp(18).toFloat() }
        }
        root.addView(lockHint, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM).apply { bottomMargin = dp(30) })
        extSub = TextView(this).apply {
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(10), dp(4), dp(10), dp(4))
            layoutDirection = View.LAYOUT_DIRECTION_LTR
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
        }
        root.addView(extSub, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM).apply {
            bottomMargin = dp(46); marginStart = dp(48); marginEnd = dp(48)
        })
        subScrim = View(this).apply { setBackgroundColor(0x66000000); visibility = View.GONE; setOnClickListener { hideSubtitlePanel() } }
        root.addView(subScrim, FrameLayout.LayoutParams(-1, -1))
        subPanel = ScrollView(this).apply {
            visibility = View.GONE
            isVerticalScrollBarEnabled = false
            background = GradientDrawable().apply { setColor(0xF5181A20.toInt()); cornerRadii = floatArrayOf(dp(22).toFloat(), dp(22).toFloat(), dp(22).toFloat(), dp(22).toFloat(), 0f, 0f, 0f, 0f) }
        }
        val panelWidth = minOf(resources.displayMetrics.widthPixels, dp(480))
        root.addView(subPanel, FrameLayout.LayoutParams(panelWidth, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM))
        setContentView(root)
        applySubtitleStyle()
        installGestures()
        if (state?.getBoolean("locked") == true) setLocked(true)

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
                    pokeLockHint()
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

    // ------------------------------------------------------------------ look of the controls

    private fun bar(color: Int) = GradientDrawable().apply { setColor(color); cornerRadius = dp(2).toFloat() }

    /** A thin track with a small round handle, used for the timeline and the subtitle sliders. */
    private fun styledSeek(maxValue: Int) = SeekBar(this).apply {
        max = maxValue
        splitTrack = false
        setPadding(dp(10), 0, dp(10), 0)
        progressDrawable = LayerDrawable(arrayOf(
            bar(0x33FFFFFF),
            ClipDrawable(bar(0x73FFFFFF), Gravity.START, ClipDrawable.HORIZONTAL),
            ClipDrawable(bar(BRAND), Gravity.START, ClipDrawable.HORIZONTAL)
        )).apply {
            setId(0, android.R.id.background)
            setId(1, android.R.id.secondaryProgress)
            setId(2, android.R.id.progress)
            // the layers used to stretch over the whole 26dp control; pin each one to a 3dp line in the middle
            for (i in 0..2) { setLayerHeight(i, dp(3)); setLayerGravity(i, Gravity.CENTER_VERTICAL) }
        }
        thumb = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(BRAND); setSize(dp(12), dp(12)) }
        thumbOffset = 0
        layoutDirection = View.LAYOUT_DIRECTION_LTR
    }

    // ------------------------------------------------------------------ subtitles

    private fun subSize() = subPrefs.getInt("sub_size", 100)
    private fun subStyle() = subPrefs.getString("sub_style", "shadow") ?: "shadow"
    private fun subColor() = if (subPrefs.getString("sub_color", "white") == "yellow") BRAND else Color.WHITE

    /** Applies the chosen size / colour / background to both the built-in track renderer and the file overlay. */
    private fun applySubtitleStyle() {
        val scale = subSize() / 100f
        val style = subStyle()
        val fg = subColor()
        val bg = if (style == "box") 0xB3000000.toInt() else Color.TRANSPARENT
        val edge = if (style == "shadow") CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW else CaptionStyleCompat.EDGE_TYPE_NONE
        view.subtitleView?.apply {
            setApplyEmbeddedStyles(false)
            setApplyEmbeddedFontSizes(false)
            setFractionalTextSize(0.0533f * scale)
            setStyle(CaptionStyleCompat(fg, bg, Color.TRANSPARENT, edge, 0xFF000000.toInt(), Typeface.DEFAULT_BOLD))
        }
        extSub.apply {
            setTextColor(fg)
            textSize = 17f * scale
            typeface = Typeface.DEFAULT_BOLD
            setBackgroundColor(bg)
            setShadowLayer(if (style == "shadow") 5f else 0f, 0f, 1.5f, Color.BLACK)
        }
    }

    private class TextTrack(val group: Tracks.Group, val label: String, val language: String, val selected: Boolean)

    private fun textTracks(): List<TextTrack> {
        val p = controller ?: return emptyList()
        return p.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT && it.length > 0 }.mapIndexed { i, g ->
            val f = g.getTrackFormat(0)
            val lang = f.language ?: ""
            val name = f.label?.takeIf { it.isNotBlank() }
                ?: lang.takeIf { it.isNotBlank() && it != "und" }?.let { java.util.Locale(it).getDisplayLanguage(java.util.Locale("ar")) }
                ?: ("ترجمة " + (i + 1))
            TextTrack(g, name, lang, g.isTrackSelected(0))
        }
    }

    private fun textDisabled() = controller?.trackSelectionParameters?.disabledTrackTypes?.contains(C.TRACK_TYPE_TEXT) == true

    private fun selectEmbedded(track: TextTrack?) {
        val p = controller ?: return
        clearExternal()
        val params = p.trackSelectionParameters.buildUpon()
        if (track == null) {
            params.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        } else {
            params.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
            params.setOverrideForType(TrackSelectionOverride(track.group.mediaTrackGroup, 0))
        }
        p.trackSelectionParameters = params.build()
        refreshCc()
    }

    /** The first time a video with built-in subtitles opens, the Arabic one (if any) is switched on. */
    private fun autoPickSubtitle() {
        val p = controller ?: return
        val id = p.currentMediaItem?.mediaId ?: return
        val tracks = textTracks()
        if (tracks.isEmpty() || !autoPicked.add(id)) return
        tracks.firstOrNull { it.language.startsWith("ar") }?.let { selectEmbedded(it) }
    }

    private fun externalActive() = subCues.isNotEmpty()

    private fun refreshCc() {
        val on = externalActive() || (textTracks().any { it.selected } && !textDisabled())
        ccButton.imageTintList = ColorStateList.valueOf(if (on) BRAND else Color.WHITE)
        subPill.setTextColor(if (on) BRAND else Color.WHITE)
        (subPill.background as GradientDrawable).setColor(if (on) 0x2EFCD535 else 0x24FFFFFF)
    }

    private fun clearExternal() {
        subCues = emptyList()
        subName = null
        extSub.visibility = View.GONE
        handler.removeCallbacks(subTick)
    }

    private val subTick = object : Runnable {
        override fun run() {
            val p = controller
            if (p != null && subCues.isNotEmpty()) {
                val t = p.currentPosition - subDelay
                var lo = 0
                var hi = subCues.size - 1
                var found: SubCue? = null
                while (lo <= hi) {
                    val mid = (lo + hi) ushr 1
                    val c = subCues[mid]
                    when {
                        t < c.start -> hi = mid - 1
                        t > c.end -> lo = mid + 1
                        else -> { found = c; break }
                    }
                }
                if (found == null) {
                    if (extSub.visibility != View.GONE) extSub.visibility = View.GONE
                } else if (extSub.text.toString() != found.text || extSub.visibility != View.VISIBLE) {
                    extSub.text = found.text
                    extSub.visibility = View.VISIBLE
                }
                handler.postDelayed(this, 100)
            }
        }
    }

    private fun parseSubtitles(raw: String): List<SubCue> {
        val time = Regex("""(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})""")
        fun ms(m: MatchResult): Long {
            val h = m.groupValues[1].ifEmpty { "0" }.toLong()
            val mi = m.groupValues[2].toLong()
            val se = m.groupValues[3].toLong()
            val fr = m.groupValues[4].padEnd(3, '0').take(3).toLong()
            return ((h * 60 + mi) * 60 + se) * 1000 + fr
        }
        val out = ArrayList<SubCue>()
        for (block in raw.replace("\r", "").replace("﻿", "").split(Regex("\n\\s*\n"))) {
            val lines = block.split("\n")
            val at = lines.indexOfFirst { it.contains("-->") }
            if (at < 0) continue
            val stamps = time.findAll(lines[at]).toList()
            if (stamps.size < 2) continue
            val text = lines.drop(at + 1).joinToString("\n") { it.trim() }
                .replace(Regex("<[^>]+>"), "").replace(Regex("\\{\\\\[^}]*\\}"), "").trim()
            if (text.isNotEmpty()) out.add(SubCue(ms(stamps[0]), ms(stamps[1]), text))
        }
        out.sortBy { it.start }
        return out
    }

    private fun pickSubtitleFile() {
        hideSubtitlePanel()
        val open = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/x-subrip", "text/vtt", "text/plain", "application/octet-stream"))
        }
        runCatching { startActivityForResult(open, 71) }
            .onFailure { Toast.makeText(this, "تعذر فتح منتقي الملفات", Toast.LENGTH_SHORT).show() }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data ?: return
        if (requestCode != 71 || resultCode != RESULT_OK) return
        val cues = runCatching {
            val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
            var text = String(bytes, Charsets.UTF_8)
            if (text.contains('�')) text = String(bytes, java.nio.charset.Charset.forName("windows-1256"))
            parseSubtitles(text)
        }.getOrDefault(emptyList())
        if (cues.isEmpty()) {
            Toast.makeText(this, "الملف ده مش ملف ترجمة مفهوم (SRT أو VTT)", Toast.LENGTH_LONG).show()
            return
        }
        val player = controller ?: return
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
        subCues = cues
        subDelay = 0
        subName = uri.lastPathSegment?.substringAfterLast('/')?.substringAfterLast(':') ?: "ملف الترجمة"
        handler.removeCallbacks(subTick)
        handler.post(subTick)
        refreshCc()
        showHud("اتحملت الترجمة (" + cues.size + " سطر)")
    }

    private fun pill(text: String, selected: Boolean, onClick: () -> Unit) = TextView(this).apply {
        this.text = text
        textSize = 13f
        typeface = Typeface.DEFAULT_BOLD
        setTextColor(if (selected) INK else Color.WHITE)
        gravity = Gravity.CENTER
        setPadding(dp(14), dp(7), dp(14), dp(7))
        background = GradientDrawable().apply { setColor(if (selected) BRAND else 0x26FFFFFF); cornerRadius = dp(18).toFloat() }
        layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(8) }
        setOnClickListener { onClick() }
    }

    private fun heading(text: String) = TextView(this).apply {
        this.text = text
        setTextColor(0xB3FFFFFF.toInt())
        textSize = 12f
        typeface = Typeface.DEFAULT_BOLD
        setPadding(0, dp(16), 0, dp(8))
        textDirection = View.TEXT_DIRECTION_RTL
    }

    private fun pillRow(vararg pills: View): HorizontalScrollView = HorizontalScrollView(this).apply {
        isHorizontalScrollBarEnabled = false
        addView(LinearLayout(context).apply { pills.forEach { addView(it) } })
    }

    private fun showSubtitlePanel() {
        hideSubtitlePanel(false)
        handler.removeCallbacks(autoHide)
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(20))
            layoutDirection = View.LAYOUT_DIRECTION_RTL
        }
        val head = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        head.addView(TextView(this).apply {
            text = "الترجمة"
            setTextColor(Color.WHITE); textSize = 17f; typeface = Typeface.DEFAULT_BOLD
        }, LinearLayout.LayoutParams(0, -2, 1f))
        head.addView(icon(R.drawable.ib_close, "إغلاق", 40, 10) { hideSubtitlePanel() })
        box.addView(head)

        // 1) which subtitles
        val tracks = textTracks()
        val none = !externalActive() && (tracks.none { it.selected } || textDisabled())
        val choices = ArrayList<View>()
        choices.add(pill("بدون", none) { selectEmbedded(null); showSubtitlePanel() })
        tracks.forEach { t -> choices.add(pill(t.label, t.selected && !textDisabled() && !externalActive()) { selectEmbedded(t); showSubtitlePanel() }) }
        choices.add(pill(if (externalActive()) "ملف: " + (subName ?: "") else "ملف من الجهاز…", externalActive()) { pickSubtitleFile() })
        box.addView(heading("اختيار الترجمة"))
        box.addView(pillRow(*choices.toTypedArray()))
        if (tracks.isEmpty() && !externalActive()) {
            box.addView(TextView(this).apply {
                text = "الفيديو ده مفيهوش ترجمة مدمجة. تقدر تضيف ملف SRT أو VTT من جهازك."
                setTextColor(0x99FFFFFF.toInt()); textSize = 12f; setPadding(0, dp(8), 0, 0)
            })
        }

        // 2) size
        val sizeLabel = TextView(this).apply { setTextColor(Color.WHITE); textSize = 13f; typeface = Typeface.DEFAULT_BOLD }
        fun sizeText() { sizeLabel.text = "حجم الخط  " + subSize() + "%" }
        sizeText()
        box.addView(heading("الحجم"))
        val sizeRow = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        sizeRow.addView(TextView(this).apply { text = "ص"; setTextColor(Color.WHITE); textSize = 12f })
        sizeRow.addView(styledSeek(150).apply {
            progress = subSize() - 50
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, value: Int, fromUser: Boolean) {
                    if (!fromUser) return
                    subPrefs.edit().putInt("sub_size", 50 + value).apply(); applySubtitleStyle(); sizeText()
                }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        }, LinearLayout.LayoutParams(0, dp(30), 1f))
        sizeRow.addView(TextView(this).apply { text = "ص"; setTextColor(Color.WHITE); textSize = 20f })
        box.addView(sizeRow)
        box.addView(sizeLabel)

        // 3) timing (files only: embedded tracks follow the video's own timing)
        box.addView(heading("التوقيت"))
        val delayLabel = TextView(this).apply {
            setTextColor(Color.WHITE); textSize = 14f; typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER; minWidth = dp(76)
        }
        fun delayText() { delayLabel.text = (if (subDelay > 0) "+" else "") + String.format(java.util.Locale.US, "%.1f", subDelay / 1000f) + " ث" }
        delayText()
        fun nudge(by: Long) { if (!externalActive()) { showHud("التوقيت للملفات الخارجية فقط"); return }; subDelay += by; delayText() }
        val delayRow = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        delayRow.addView(pill("−0.5", false) { nudge(-500) })
        delayRow.addView(pill("−0.1", false) { nudge(-100) })
        delayRow.addView(delayLabel)
        delayRow.addView(pill("+0.1", false) { nudge(100) })
        delayRow.addView(pill("+0.5", false) { nudge(500) })
        delayRow.addView(pill("صفر", false) { if (externalActive()) { subDelay = 0; delayText() } })
        box.addView(delayRow)

        // 4) look
        box.addView(heading("الشكل"))
        val lookStyle = subStyle()
        val lookColor = subPrefs.getString("sub_color", "white")
        box.addView(pillRow(
            pill("ظل", lookStyle == "shadow") { subPrefs.edit().putString("sub_style", "shadow").apply(); applySubtitleStyle(); showSubtitlePanel() },
            pill("خلفية", lookStyle == "box") { subPrefs.edit().putString("sub_style", "box").apply(); applySubtitleStyle(); showSubtitlePanel() },
            pill("عادي", lookStyle == "plain") { subPrefs.edit().putString("sub_style", "plain").apply(); applySubtitleStyle(); showSubtitlePanel() },
            pill("أبيض", lookColor != "yellow") { subPrefs.edit().putString("sub_color", "white").apply(); applySubtitleStyle(); showSubtitlePanel() },
            pill("أصفر", lookColor == "yellow") { subPrefs.edit().putString("sub_color", "yellow").apply(); applySubtitleStyle(); showSubtitlePanel() }
        ))
        subPanel.removeAllViews()
        subPanel.addView(box)
        subScrim.visibility = View.VISIBLE
        subPanel.visibility = View.VISIBLE
    }

    private fun hideSubtitlePanel(reschedule: Boolean = true) {
        subScrim.visibility = View.GONE
        subPanel.visibility = View.GONE
        if (reschedule) scheduleHide()
    }

    private fun showHud(text: String, sticky: Boolean = false) {
        handler.removeCallbacks(hideHud)
        hud.animate().cancel()
        hud.text = text
        hud.alpha = 1f
        if (!sticky) handler.postDelayed(hideHud, 700)
    }

    private fun showControls(show: Boolean) {
        if (locked && show) return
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

    /** Shows the small unlock button and the hint for a moment (any touch on a locked screen does this). */
    private fun pokeLockHint() {
        unlockButton.visibility = View.VISIBLE
        lockHint.visibility = View.VISIBLE
        handler.removeCallbacks(hideUnlock)
        handler.postDelayed(hideUnlock, 2500)
    }

    /**
     * A locked screen ignores everything: no controls, no swipes, no back, no picture-in-picture, no edge
     * gestures (best effort, Android has no real kiosk mode for normal apps). Only a long press on the lock opens it.
     */
    private fun setLocked(value: Boolean) {
        locked = value
        handler.removeCallbacks(hideUnlock)
        if (value) {
            handler.removeCallbacks(autoHide)
            hideSubtitlePanel(reschedule = false)
            controls.animate().cancel()
            controls.alpha = 0f
            controls.visibility = View.GONE
            controlsShown = false
            handler.removeCallbacks(ticker)
            immersive(true)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            if (Build.VERSION.SDK_INT >= 29) {
                rootView.systemGestureExclusionRects = listOf(Rect(0, 0, rootView.width, rootView.height))
            }
            if (Build.VERSION.SDK_INT >= 33 && backCallback == null) {
                val cb = android.window.OnBackInvokedCallback { pokeLockHint() }
                backCallback = cb
                onBackInvokedDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY, cb)
            }
            pokeLockHint()
        } else {
            unlockButton.visibility = View.GONE
            lockHint.visibility = View.GONE
            if (Build.VERSION.SDK_INT >= 29) rootView.systemGestureExclusionRects = emptyList()
            if (Build.VERSION.SDK_INT >= 33) {
                (backCallback as? android.window.OnBackInvokedCallback)?.let { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it) }
                backCallback = null
            }
            showControls(true)
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (locked && (keyCode == KeyEvent.KEYCODE_BACK || keyCode == KeyEvent.KEYCODE_ESCAPE)) { pokeLockHint(); return true }
        return super.onKeyDown(keyCode, event)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean("locked", locked)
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
        if (locked) return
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
            lockHint.visibility = View.GONE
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
        if (!locked && videoOn && p.isPlaying && packageManager.hasSystemFeature("android.software.picture_in_picture")) enterPip()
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
