package com.vidora.vidora

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.BaseAdapter
import android.widget.ListView
import android.widget.PopupMenu
import androidx.media3.common.Timeline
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
import androidx.media3.common.VideoSize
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
private const val ACCENT_PURPLE = 0xFF8F83FF.toInt()

/** Two small glyphs the vector set does not have: three dots (more) and a list with a play mark (queue). */
private class GlyphDrawable(private val kind: Int) : Drawable() {
    var glyphColor = Color.WHITE
        set(value) { field = value; invalidateSelf() }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND }
    override fun draw(c: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        paint.color = glyphColor
        if (kind == 2) {
            // gear: eight teeth around a ring
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = w / 11f
            val cx = b.left + w / 2f
            val cy = b.top + h / 2f
            c.drawCircle(cx, cy, w * 0.2f, paint)
            for (i in 0 until 8) {
                val a = Math.toRadians(i * 45.0)
                val cs = Math.cos(a).toFloat()
                val sn = Math.sin(a).toFloat()
                c.drawLine(cx + cs * w * 0.31f, cy + sn * w * 0.31f, cx + cs * w * 0.43f, cy + sn * w * 0.43f, paint)
            }
        } else if (kind == 0) {
            paint.style = Paint.Style.FILL
            for (f in floatArrayOf(0.2f, 0.5f, 0.8f)) c.drawCircle(b.left + w * 0.5f, b.top + h * f, w * 0.085f, paint)
        } else {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = w / 11f
            for (f in floatArrayOf(0.27f, 0.5f, 0.73f)) {
                val end = if (f > 0.6f) 0.5f else 0.6f
                c.drawLine(b.left + w * 0.1f, b.top + h * f, b.left + w * end, b.top + h * f, paint)
            }
            paint.style = Paint.Style.FILL
            val t = Path().apply {
                moveTo(b.left + w * 0.68f, b.top + h * 0.5f)
                lineTo(b.left + w * 0.95f, b.top + h * 0.66f)
                lineTo(b.left + w * 0.68f, b.top + h * 0.82f)
                close()
            }
            c.drawPath(t, paint)
        }
    }
    override fun setAlpha(alpha: Int) { paint.alpha = alpha }
    override fun setColorFilter(filter: android.graphics.ColorFilter?) { paint.colorFilter = filter }
    @Deprecated("Deprecated in Java")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/**
 * Full-screen video player with its own controls and touch gestures:
 * tap = show/hide, double tap sides = 10 s, long press = 2x while held,
 * horizontal swipe = seek, vertical swipe left/right = brightness/volume.
 */
class PlaybackActivity : Activity() {
    private data class LocalTheme(val background: Int, val surface: Int, val text: Int, val secondary: Int,
        val border: Int, val primary: Int, val onPrimary: Int)

    private val localTheme by lazy {
        val theme = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getString("flutter.theme_mode", "dark")
        val dark = theme == "dark" || theme == "system" &&
            (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val gold = accent == BRAND
        when {
            gold && dark -> LocalTheme(0xFF181A20.toInt(), 0xFF1E2329.toInt(), 0xFFEAECEF.toInt(),
                0xFFB7BDC6.toInt(), 0xFF363C45.toInt(), BRAND, INK)
            gold -> LocalTheme(Color.WHITE, 0xFFFAFAFA.toInt(), INK, 0xFF474D57.toInt(), 0xFFE6E8EA.toInt(), BRAND, INK)
            dark -> LocalTheme(0xFF0D0E13.toInt(), 0xFF171821.toInt(), 0xFFF2F3F8.toInt(),
                0xFFBDC0D0.toInt(), 0xFF262836.toInt(), ACCENT_PURPLE, 0xFF0D0E13.toInt())
            else -> LocalTheme(0xFFF6F6F9.toInt(), Color.WHITE, 0xFF12131A.toInt(),
                0xFF4A4D5C.toInt(), 0xFFE6E7EE.toInt(), 0xFF5B4BFF.toInt(), Color.WHITE)
        }
    }
    private val playerFont by lazy { playerFont("Regular") }
    private val playerBold by lazy { playerFont("Bold") }
    private lateinit var localHeader: LinearLayout
    private lateinit var localFooter: LinearLayout
    private lateinit var localCover: FrameLayout
    private lateinit var localThumb: ImageView
    private lateinit var localError: TextView
    private lateinit var localTitle: TextView
    private lateinit var localDetails: TextView
    private lateinit var localPosition: TextView
    private lateinit var localDuration: TextView
    private lateinit var localSeek: SeekBar
    private lateinit var localPlay: ImageView
    private lateinit var localPrevious: ImageView
    private lateinit var localNext: ImageView
    private lateinit var localMore: View
    private lateinit var localSpeed: LinearLayout
    private lateinit var queueScrim: View
    private var wideScreen = false
    private var videoRatio = 0f
    private var firstFrame = false
    private var playbackError: String? = null
    private var currentCover: String? = null
    private lateinit var view: PlayerView
    private lateinit var binding: ListenableFuture<MediaController>
    private lateinit var controls: FrameLayout
    private lateinit var gestureLayer: View
    private lateinit var titleView: TextView
    private lateinit var playButton: ImageView
    private lateinit var prevButton: ImageView
    private lateinit var nextButton: ImageView
    private lateinit var seekBar: SeekBar
    private var bottomBar: LinearLayout? = null
    private lateinit var positionView: TextView
    private lateinit var durationView: TextView
    private lateinit var speedView: TextView
    private lateinit var hud: TextView
    private lateinit var spinner: ProgressBar
    private lateinit var unlockButton: ImageView
    private lateinit var ccButton: ImageView
    private lateinit var gearButton: ImageView
    private lateinit var stage: FrameLayout
    private lateinit var listPanel: LinearLayout
    private lateinit var queueList: ListView
    private lateinit var queueTitle: TextView
    private lateinit var queueMeta: TextView
    private lateinit var autoNextPill: TextView
    private lateinit var lockShield: View
    private lateinit var queueButton: ImageView
    private lateinit var moreButton: ImageView
    private lateinit var replayButton: ImageView
    private lateinit var forwardButton: ImageView
    private var queueGlyph: GlyphDrawable? = null
    private var queuePanelOpen = false
    private var inPip = false
    private var statusInset = 0
    private var navInset = 0
    private val resolving = HashSet<String>()
    private val thumbCache = object : android.util.LruCache<String, Bitmap>(12 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }
    private val thumbPool = java.util.concurrent.Executors.newFixedThreadPool(3)
    private val accent: Int by lazy {
        val p = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        if (p.getString("flutter.palette", "purple") == "gold") BRAND else ACCENT_PURPLE
    }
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

    private val coverFallback = Runnable {
        val player = controller ?: return@Runnable
        if (player.playbackState == Player.STATE_READY && player.videoSize.width > 0) {
            firstFrame = true
            localCover.visibility = View.GONE
        }
    }

    private val listener = object : Player.Listener {
        override fun onRenderedFirstFrame() {
            firstFrame = true
            localCover.visibility = View.GONE
        }
        override fun onVideoSizeChanged(size: VideoSize) {
            if (size.width <= 0 || size.height <= 0) return
            videoRatio = size.width * size.pixelWidthHeightRatio / size.height
            if (localPortrait()) applyLayout()
        }
        override fun onEvents(player: Player, events: Player.Events) { refreshState() }
        override fun onTracksChanged(tracks: Tracks) { autoPickSubtitle(); refreshCc() }
        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            if (currentCover != mediaItem?.mediaId) {
                videoRatio = 0f
                firstFrame = false
                playbackError = null
                handler.removeCallbacks(coverFallback)
                val uri = mediaItem?.mediaId
                currentCover = uri
                bindThumb(localThumb, uri?.takeIf(::isLocal), null)
                if (localPortrait()) applyLayout()
            }
            resolveIfLazy(mediaItem)
            if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO && !autoNext()) controller?.pause()
            if (!localPortrait() || queuePanelOpen) {
                queueAdapter.notifyDataSetChanged()
                scrollQueueToCurrent()
            }
        }
        override fun onTimelineChanged(timeline: Timeline, reason: Int) {
            if (!localPortrait() || queuePanelOpen) queueAdapter.notifyDataSetChanged()
        }
        override fun onPlayerError(error: PlaybackException) {
            // An item whose stream is still being looked up fails first; the lookup then replaces it.
            if (resolving.isNotEmpty() || isLazy(controller?.currentMediaItem)) return
            if (localPortrait()) {
                playbackError = when (error.errorCode) {
                    PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND -> "الملف مش موجود"
                    PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> "مفيش صلاحية لفتح الملف"
                    else -> "تعذّر تشغيل الفيديو"
                }
                firstFrame = false
                handler.removeCallbacks(coverFallback)
                localError.text = playbackError + " · إعادة المحاولة"
                renderLocalVisibility()
            } else {
                Toast.makeText(this@PlaybackActivity, "تعذر تشغيل الفيديو (" + error.errorCodeName + ")", Toast.LENGTH_LONG).show()
            }
            if (!locked) showControls(true)
        }
    }

    // ------------------------------------------------------------------ view building

    private fun circle(color: Int) = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(color) }

    private fun icon(res: Int, description: String, size: Int = 34, padding: Int = 9, onClick: () -> Unit): ImageView =
        ImageView(this).apply {
            setImageResource(res)
            contentDescription = description
            setPadding(dp(padding), dp(padding), dp(padding), dp(padding))
            background = RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), circle(0x1FFFFFFF), circle(Color.WHITE))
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

    private fun isLocal(uri: String?) = uri != null &&
        (uri.startsWith("/") || uri.startsWith("file:") || uri.startsWith("content:"))

    private fun localPortrait() = isPortrait() && !inPip && !wideScreen && isLocal(intent.dataString)

    private fun rounded(color: Int, radius: Int, stroke: Int? = null) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
        if (stroke != null) setStroke(dp(1), stroke)
    }

    private fun localLabel(size: Float, bold: Boolean = false) = label(size).apply {
        setTextColor(localTheme.text)
        typeface = if (bold) playerBold else playerFont
        textDirection = View.TEXT_DIRECTION_FIRST_STRONG
    }

    private fun playerFont(weight: String) = runCatching {
        Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/IBMPlexSansArabic-$weight.ttf")
    }.getOrDefault(if (weight == "Bold") Typeface.DEFAULT_BOLD else Typeface.DEFAULT)

    private fun localButton(res: Int, description: String, handler: () -> Unit) =
        icon(res, description, 44, 11, handler).apply {
            imageTintList = ColorStateList.valueOf(localTheme.text)
            background = RippleDrawable(ColorStateList.valueOf(localTheme.border), null, circle(Color.WHITE))
        }

    private fun localTool(res: Int, title: String, action: () -> Unit) =
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            isClickable = true
            isFocusable = true
            contentDescription = title
            setOnClickListener { action() }
            background = RippleDrawable(ColorStateList.valueOf(localTheme.border), null, rounded(Color.WHITE, 12))
            addView(ImageView(context).apply {
                setImageResource(res)
                imageTintList = ColorStateList.valueOf(localTheme.text)
            }, LinearLayout.LayoutParams(dp(20), dp(20)))
            addView(localLabel(11f).apply {
                text = title
                setTextColor(localTheme.secondary)
                gravity = Gravity.CENTER
                maxLines = 1
            }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(3) })
        }

    private fun buildLocalPlayer() {
        localHeader = LinearLayout(this).apply {
            layoutDirection = View.LAYOUT_DIRECTION_RTL
            gravity = Gravity.CENTER_VERTICAL
            addView(localButton(R.drawable.ib_collapse, "تصغير") { finish() })
            addView(localLabel(13f).apply {
                text = "قيد التشغيل"
                gravity = Gravity.CENTER
                setTextColor(localTheme.secondary)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(localButton(R.drawable.ib_queue_music, "قائمة التشغيل") { toggleQueuePanel() })
        }
        localFooter = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutDirection = View.LAYOUT_DIRECTION_RTL

            localTitle = localLabel(19f, true).apply {
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
                gravity = Gravity.START
            }
            addView(localTitle, LinearLayout.LayoutParams(-1, -2))
            localDetails = localLabel(12f).apply {
                setTextColor(localTheme.secondary)
                gravity = Gravity.START
                maxLines = 1
            }
            addView(localDetails, LinearLayout.LayoutParams(-1, -2))

            localPosition = localLabel(11f).apply { setTextColor(localTheme.secondary); text = "00:00" }
            localDuration = localLabel(11f).apply { setTextColor(localTheme.secondary); text = "00:00" }
            localSeek = timeline(localPosition, localTheme.primary)
            addView(localSeek, LinearLayout.LayoutParams(-1, dp(26)).apply { topMargin = dp(6) })
            addView(LinearLayout(context).apply {
                layoutDirection = View.LAYOUT_DIRECTION_LTR
                setPadding(dp(4), 0, dp(4), 0)
                addView(localPosition)
                addView(View(context), LinearLayout.LayoutParams(0, 1, 1f))
                addView(localDuration)
            }, LinearLayout.LayoutParams(-1, -2))

            localPrevious = localButton(R.drawable.ib_prev, "السابق") { controller?.seekToPrevious() }
            localNext = localButton(R.drawable.ib_next, "التالي") { controller?.seekToNextMediaItem() }
            localPlay = icon(R.drawable.ib_play, "تشغيل", 56, 15) { togglePlay() }.apply {
                imageTintList = ColorStateList.valueOf(localTheme.onPrimary)
                background = RippleDrawable(ColorStateList.valueOf(0x33000000), circle(localTheme.primary), null)
            }
            addView(LinearLayout(context).apply {
                gravity = Gravity.CENTER
                layoutDirection = View.LAYOUT_DIRECTION_LTR
                addView(localButton(R.drawable.ib_replay, "رجوع 10 ثواني") { seekBy(-10000) })
                addView(localPrevious)
                addView(gap(localPlay, 5, 5))
                addView(localNext)
                addView(localButton(R.drawable.ib_forward, "تقدم 10 ثواني") { seekBy(10000) })
            }, LinearLayout.LayoutParams(-1, dp(60)).apply { topMargin = dp(6) })

            addView(LinearLayout(context).apply {
                layoutDirection = View.LAYOUT_DIRECTION_RTL
                setPadding(dp(4), 0, dp(4), 0)
                background = rounded(localTheme.surface, 17, localTheme.border)
                addView(localTool(R.drawable.ib_queue_music, "القائمة") { toggleQueuePanel() }, LinearLayout.LayoutParams(0, -1, 1f))
                localSpeed = localTool(R.drawable.ib_speed, "السرعة") { chooseSpeed() }
                addView(localSpeed, LinearLayout.LayoutParams(0, -1, 1f))
                addView(localTool(R.drawable.ib_aspect, "ملء الشاشة") { toggleWideScreen() }, LinearLayout.LayoutParams(0, -1, 1f))
                localMore = localTool(0, "المزيد") { showMore(localMore) }
                (localMore as LinearLayout).getChildAt(0).let { (it as ImageView).setImageDrawable(GlyphDrawable(0)) }
                addView(localMore, LinearLayout.LayoutParams(0, -1, 1f))
            }, LinearLayout.LayoutParams(-1, dp(58)).apply { topMargin = dp(14) })
        }
    }

    private fun chooseSpeed() {
        val player = controller ?: return
        val selected = speeds.indexOfFirst { it == player.playbackParameters.speed }
        android.app.AlertDialog.Builder(this).setTitle("سرعة التشغيل")
            .setSingleChoiceItems(speeds.map(::speedLabel).toTypedArray(), selected) { dialog, index ->
                player.setPlaybackSpeed(speeds[index])
                dialog.dismiss()
            }.show()
    }

    private fun toggleWideScreen() {
        wideScreen = isPortrait() && !wideScreen
        requestedOrientation = if (wideScreen) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        applyLayout()
        showControls(true)
    }

    private fun showMarkers() {
        val player = controller ?: return
        val uri = player.currentMediaItem?.mediaId ?: return
        val markers = PlaybackMarkers.read(this, uri)
        val items = markers.map { clock(it.position) + "  ·  " + it.label }.toTypedArray()
        android.app.AlertDialog.Builder(this).setTitle("علامات التشغيل")
            .setItems(items) { _, index ->
                if (player.currentMediaItem?.mediaId == uri) player.seekTo(markers[index].position)
            }
            .setPositiveButton("حفظ الثانية الحالية") { _, _ ->
                val at = player.currentPosition
                val name = android.widget.EditText(this).apply {
                    hint = "اسم العلامة"
                    setSingleLine(true)
                    maxLines = 1
                }
                android.app.AlertDialog.Builder(this).setTitle(clock(at)).setView(name)
                    .setPositiveButton("حفظ") { _, _ ->
                        if (player.currentMediaItem?.mediaId == uri) {
                            PlaybackMarkers.add(this, uri, at, name.text.toString().trim().ifEmpty { clock(at) })
                        }
                    }.setNegativeButton("إلغاء", null).show()
            }.setNeutralButton("إغلاق", null)
            .apply {
                if (markers.isNotEmpty()) setNegativeButton("حذف علامة") { _, _ ->
                    android.app.AlertDialog.Builder(this@PlaybackActivity).setTitle("حذف علامة")
                        .setItems(items) { _, index ->
                            PlaybackMarkers.remove(this@PlaybackActivity, uri, markers[index].position)
                        }.show()
                }
            }.show()
    }

    private fun layoutLocalStage(sp: FrameLayout.LayoutParams) {
        val dm = resources.displayMetrics
        val width = rootView.width.takeIf { it > 0 } ?: dm.widthPixels
        val height = rootView.height.takeIf { it > 0 } ?: dm.heightPixels
        val edge = dp(24)
        val headerBottom = statusInset + dp(48)
        val footerTop = height - navInset - dp(16) - localFooter.measuredHeight.coerceAtLeast(dp(204))
        val availableWidth = (width - edge * 2).coerceAtLeast(1)
        val availableHeight = (footerTop - headerBottom - dp(16)).coerceAtLeast(1)
        val aspect = videoRatio.takeIf { it > 0f } ?: (16f / 9f)
        sp.height = minOf(availableHeight, (availableWidth / aspect).toInt()).coerceAtLeast(1)
        sp.width = minOf(availableWidth, (sp.height * aspect).toInt()).coerceAtLeast(1)
        sp.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        sp.topMargin = headerBottom + (availableHeight - sp.height) / 2
    }

    private fun renderLocalVisibility() {
        val portrait = localPortrait()
        val show = portrait && !locked
        localHeader.visibility = if (show) View.VISIBLE else View.GONE
        localFooter.visibility = if (show) View.VISIBLE else View.GONE
        val fullscreenControls = !portrait && !locked && controlsShown && !inPip
        controls.visibility = if (fullscreenControls) View.VISIBLE else View.GONE
        controls.alpha = if (fullscreenControls) 1f else 0f
        val bg = if (portrait) localTheme.background else Color.BLACK
        rootView.setBackgroundColor(bg)
        window.statusBarColor = bg
        window.navigationBarColor = bg
        stage.clipToOutline = portrait
        if (portrait) stage.background = rounded(Color.BLACK, 20)
        else stage.setBackgroundColor(Color.BLACK)
        localCover.visibility = if (portrait && !firstFrame) View.VISIBLE else View.GONE
        localError.visibility = if (portrait && playbackError != null) View.VISIBLE else View.GONE
    }

    private fun timeline(position: TextView, color: Int) = styledSeek(1000, color).apply {
        setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar, value: Int, fromUser: Boolean) {
                val duration = controller?.duration ?: return
                if (fromUser && duration > 0) {
                    position.text = clock(duration * value / 1000)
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

    private fun buildControls(): FrameLayout {
        val layer = FrameLayout(this)
        layer.layoutDirection = View.LAYOUT_DIRECTION_LTR
        layer.addView(scrim(true), FrameLayout.LayoutParams(-1, dp(96), Gravity.TOP))
        layer.addView(scrim(false), FrameLayout.LayoutParams(-1, dp(150), Gravity.BOTTOM))

        // top: back, title, subtitles, background audio, more
        val top = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(12), dp(10), dp(12), 0) }
        top.addView(icon(R.drawable.ib_back, "رجوع", 30, 8) { finish() })
        titleView = label(14f, true).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
        }
        top.addView(titleView, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(10); marginEnd = dp(10) })
        ccButton = icon(R.drawable.ib_cc, "الترجمة", 30, 7) { showSubtitlePanel() }
        top.addView(ccButton)
        gearButton = icon(0, "الجودة واللغة الصوتية", 30, 7) { showQualityPanel() }.apply { setImageDrawable(GlyphDrawable(2)) }
        top.addView(gap(gearButton, 8))
        top.addView(gap(icon(R.drawable.ib_headphones, "تشغيل كصوت في الخلفية", 30, 7) {
            playInBackground()
        }, 8))
        moreButton = icon(0, "المزيد", 30, 7) { showMore(moreButton) }.apply { setImageDrawable(GlyphDrawable(0)) }
        top.addView(gap(moreButton, 8))
        layer.addView(top, FrameLayout.LayoutParams(-1, -2, Gravity.TOP))

        // centre: back 10 s, previous, one 46dp white play button, next, forward 10 s
        val center = LinearLayout(this).apply { gravity = Gravity.CENTER }
        replayButton = icon(R.drawable.ib_replay, "رجوع 10 ثواني", 32, 8) { seekBy(-10000); showHud("« 10 ثواني") }
        prevButton = icon(R.drawable.ib_prev, "السابق", 32, 9) { controller?.seekToPrevious() }
        nextButton = icon(R.drawable.ib_next, "التالي", 32, 9) { controller?.seekToNextMediaItem() }
        forwardButton = icon(R.drawable.ib_forward, "تقدم 10 ثواني", 32, 8) { seekBy(10000); showHud("10 ثواني »") }
        playButton = icon(R.drawable.ib_play, "تشغيل", 46, 13) { togglePlay() }.apply {
            imageTintList = ColorStateList.valueOf(INK)
            background = RippleDrawable(ColorStateList.valueOf(0x33000000), circle(Color.WHITE), null)
        }
        center.addView(replayButton)
        center.addView(gap(prevButton, 14, 14))
        center.addView(playButton)
        center.addView(gap(nextButton, 14, 14))
        center.addView(forwardButton)
        layer.addView(center, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))

        // bottom: times around a thin seek line, then lock / rotate / pip ... speed / size / queue
        val bottom = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), 0, dp(16), dp(10)) }
        bottomBar = bottom
        positionView = label(11f).apply { alpha = 0.9f; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        durationView = label(11f).apply { alpha = 0.7f; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        seekBar = timeline(positionView, Color.WHITE)
        val seekRow = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        seekRow.addView(positionView)
        seekRow.addView(seekBar, LinearLayout.LayoutParams(0, dp(28), 1f))
        seekRow.addView(durationView)
        bottom.addView(seekRow, LinearLayout.LayoutParams(-1, -2))

        val actions = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; layoutDirection = View.LAYOUT_DIRECTION_LTR }
        actions.addView(icon(R.drawable.ib_lock, "قفل الشاشة", 30, 7) { setLocked(true) })
        actions.addView(gap(icon(R.drawable.ib_rotate, "تدوير الشاشة", 30, 7) {
            requestedOrientation = if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE)
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        }, 10))
        if (packageManager.hasSystemFeature("android.software.picture_in_picture")) {
            actions.addView(gap(icon(R.drawable.ib_pip, "نافذة عائمة", 30, 7) { enterPip() }, 10))
        }
        actions.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        speedView = label(12f, true).apply {
            gravity = Gravity.CENTER
            minWidth = dp(44)
            background = GradientDrawable().apply { setColor(0x1FFFFFFF); cornerRadius = dp(17).toFloat() }
            contentDescription = "سرعة التشغيل"
            text = "1x"
            setPadding(dp(12), 0, dp(12), 0)
            setOnClickListener { cycleSpeed(); scheduleHide() }
        }
        actions.addView(speedView, LinearLayout.LayoutParams(-2, dp(34)))
        actions.addView(gap(icon(R.drawable.ib_aspect, "مقاس الصورة", 30, 7) { cycleResize() }, 10))
        queueGlyph = GlyphDrawable(1)
        queueButton = icon(0, "قائمة التشغيل", 30, 7) { toggleQueuePanel() }.apply { setImageDrawable(queueGlyph) }
        actions.addView(gap(queueButton, 10))
        bottom.addView(actions, LinearLayout.LayoutParams(-1, -2))
        layer.addView(bottom, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        // keep the controls clear of a notch and (in landscape) the side bars
        layer.setOnApplyWindowInsetsListener { _, insets ->
            val (l, r) = sideInsets(insets)
            top.setPadding(dp(12) + l, dp(10), dp(12) + r, 0)
            bottom.setPadding(dp(16) + l, 0, dp(16) + r, dp(10))
            insets
        }
        return layer
    }

    /** Left / right system bar or cutout insets (the WindowInsets.Type API only exists from Android 11). */
    @Suppress("DEPRECATION")
    private fun sideInsets(insets: WindowInsets): Pair<Int, Int> {
        val cut = insets.displayCutout
        return if (Build.VERSION.SDK_INT >= 30) {
            val bars = insets.getInsets(WindowInsets.Type.systemBars())
            maxOf(cut?.safeInsetLeft ?: 0, bars.left) to maxOf(cut?.safeInsetRight ?: 0, bars.right)
        } else {
            maxOf(cut?.safeInsetLeft ?: 0, insets.systemWindowInsetLeft) to maxOf(cut?.safeInsetRight ?: 0, insets.systemWindowInsetRight)
        }
    }

    @Suppress("DEPRECATION")
    private fun readInsets(i: WindowInsets) {
        if (Build.VERSION.SDK_INT >= 30) {
            statusInset = i.getInsetsIgnoringVisibility(WindowInsets.Type.statusBars()).top
            navInset = i.getInsetsIgnoringVisibility(WindowInsets.Type.navigationBars()).bottom
        } else {
            statusInset = i.systemWindowInsetTop
            navInset = i.systemWindowInsetBottom
        }
    }

    private fun playInBackground() {
        setVideoEnabled(false)
        Toast.makeText(this, "الصوت مستمر في الخلفية. تحكم من الإشعار أو شاشة القفل", Toast.LENGTH_SHORT).show()
        moveTaskToBack(true)
    }

    private fun showMore(anchor: View) {
        val p = controller ?: return
        handler.removeCallbacks(autoHide)
        val menu = PopupMenu(this, anchor)
        val repeat = when (p.repeatMode) {
            Player.REPEAT_MODE_ONE -> "تكرار الفيديو الحالي"
            Player.REPEAT_MODE_ALL -> "تكرار القائمة"
            else -> "بدون تكرار"
        }
        menu.menu.add(0, 1, 0, "التكرار: $repeat")
        menu.menu.add(0, 2, 1, "تشغيل التالي تلقائيا: " + (if (autoNext()) "مفعل" else "متوقف"))
        menu.menu.add(0, 3, 2, "قائمة التشغيل")
        menu.menu.add(0, 5, 4, "علامات التشغيل")
        if (localPortrait()) {
            menu.menu.add(0, 6, 5, "الترجمة")
            menu.menu.add(0, 7, 6, "قفل الشاشة")
            menu.menu.add(0, 8, 7, "تشغيل كصوت في الخلفية")
            menu.menu.add(0, 9, 8, "ملاءمة حجم الفيديو")
        } else if (isLocal(intent.dataString)) {
            menu.menu.add(0, 10, 5, "الرجوع لمشغّل الفيديو")
        }
        if (packageManager.hasSystemFeature("android.software.picture_in_picture")) menu.menu.add(0, 4, 3, "نافذة عائمة")
        menu.setOnMenuItemClickListener {
            when (it.itemId) {
                1 -> cycleRepeat()
                2 -> toggleAutoNext()
                3 -> toggleQueuePanel()
                4 -> enterPip()
                5 -> showMarkers()
                6 -> showSubtitlePanel()
                7 -> setLocked(true)
                8 -> playInBackground()
                9 -> cycleResize()
                10 -> toggleWideScreen()
            }
            true
        }
        menu.setOnDismissListener { scheduleHide() }
        menu.show()
    }

    // ------------------------------------------------------------------ queue panel (next videos)

    private fun autoNext() = subPrefs.getBoolean("auto_next", true)

    private fun toggleAutoNext() {
        subPrefs.edit().putBoolean("auto_next", !autoNext()).apply()
        refreshQueueHeader()
        showHud(if (autoNext()) "التشغيل التلقائي للتالي: مفعل" else "التشغيل التلقائي للتالي: متوقف")
    }

    private fun isPortrait() = resources.displayMetrics.let { it.heightPixels > it.widthPixels }

    private fun toggleQueuePanel() {
        if (isPortrait() && !inPip && !localPortrait()) { scrollQueueToCurrent(); return }
        queueScrim.visibility = if (queuePanelOpen) View.GONE else View.VISIBLE
        queuePanelOpen = !queuePanelOpen
        queueGlyph?.glyphColor = if (queuePanelOpen) accent else Color.WHITE
        if (queuePanelOpen) {
            queueAdapter.notifyDataSetChanged()
            listPanel.visibility = View.VISIBLE
            listPanel.translationY = listPanel.height.toFloat().coerceAtLeast(dp(300).toFloat())
            listPanel.animate().translationY(0f).setDuration(200).start()
            scrollQueueToCurrent()
            handler.removeCallbacks(autoHide)
        } else {
            listPanel.animate().translationY(listPanel.height.toFloat()).setDuration(180)
                .withEndAction { if (!queuePanelOpen) listPanel.visibility = View.GONE }.start()
            scheduleHide()
        }
    }

    private fun scrollQueueToCurrent() {
        val idx = controller?.currentMediaItemIndex ?: return
        if (idx < 0) return
        queueList.post { queueList.setSelectionFromTop(idx, dp(8)) }
    }

    private fun refreshQueueHeader() {
        val p = controller ?: return
        val count = p.mediaItemCount
        queueTitle.text = p.currentMediaItem?.mediaMetadata?.title ?: ""
        queueMeta.text = if (count > 1) "${p.currentMediaItemIndex + 1} من $count في القائمة" else "فيديو واحد"
        val on = autoNext()
        autoNextPill.text = if (on) "تلقائي: مفعل" else "تلقائي: متوقف"
        autoNextPill.setTextColor(if (on) INK else Color.WHITE)
        (autoNextPill.background as GradientDrawable).setColor(if (on) accent else 0x24FFFFFF)
    }

    private class RowHolder(val thumb: ImageView, val title: TextView, val meta: TextView, val index: TextView)

    private fun buildRow(): LinearLayout {
        val row = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(16), dp(7), dp(16), dp(7)) }
        val frame = FrameLayout(this).apply {
            background = GradientDrawable().apply { setColor(0xFF1B1A29.toInt()); cornerRadius = dp(8).toFloat() }
            outlineProvider = ViewOutlineProvider.BACKGROUND
            clipToOutline = true
        }
        val img = ImageView(this).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
        frame.addView(img, FrameLayout.LayoutParams(-1, -1))
        val idx = label(10f, true).apply {
            gravity = Gravity.CENTER
            setPadding(dp(6), dp(1), dp(6), dp(1))
            background = GradientDrawable().apply { setColor(0xB3000000.toInt()); cornerRadius = dp(5).toFloat() }
        }
        frame.addView(idx, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.LEFT).apply { leftMargin = dp(5); bottomMargin = dp(5) })
        row.addView(frame, LinearLayout.LayoutParams(dp(112), dp(63)))
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val title = label(13f, true).apply { maxLines = 2; ellipsize = TextUtils.TruncateAt.END; textDirection = View.TEXT_DIRECTION_FIRST_STRONG }
        val meta = label(11f).apply { alpha = 0.6f; maxLines = 1; ellipsize = TextUtils.TruncateAt.END; textDirection = View.TEXT_DIRECTION_FIRST_STRONG }
        col.addView(title)
        col.addView(meta)
        row.addView(col, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(12) })
        row.tag = RowHolder(img, title, meta, idx)
        return row
    }

    private val queueAdapter = object : BaseAdapter() {
        override fun getCount() = controller?.mediaItemCount ?: 0
        override fun getItem(position: Int): Any = position
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
            val row = (convertView as? LinearLayout) ?: buildRow()
            val h = row.tag as RowHolder
            val p = controller
            if (p == null || position >= p.mediaItemCount) return row
            val item = p.getMediaItemAt(position)
            val current = position == p.currentMediaItemIndex
            h.title.text = item.mediaMetadata.title?.takeIf { it.isNotBlank() }
                ?: item.mediaId.substringAfterLast('/').substringBeforeLast('.')
            h.title.setTextColor(if (current) accent else Color.WHITE)
            val who = item.mediaMetadata.artist?.toString().orEmpty()
            h.meta.text = if (current) (if (who.isEmpty()) "يُشغَّل الآن" else "$who · يُشغَّل الآن") else who
            h.index.text = (position + 1).toString()
            row.setBackgroundColor(if (current) 0x228F83FF else Color.TRANSPARENT)
            bindThumb(h.thumb, item)
            row.setOnClickListener {
                val c = controller ?: return@setOnClickListener
                c.seekToDefaultPosition(position)
                if (c.playbackState == Player.STATE_IDLE) c.prepare()
                c.play()
                if (queuePanelOpen) toggleQueuePanel()
            }
            return row
        }
    }

    private fun bindThumb(img: ImageView, item: MediaItem) {
        bindThumb(img, item.mediaId.takeIf(::isLocal), item.mediaMetadata.artworkUri?.toString())
    }

    private fun bindThumb(img: ImageView, local: String?, artwork: String?) {
        val key = local ?: artwork
        if (img.tag == key) return
        img.tag = key
        img.setImageDrawable(null)
        if (key == null) return
        thumbCache.get(key)?.let { img.setImageBitmap(it); return }
        thumbPool.execute {
            val bmp = runCatching {
                if (local != null) {
                    val r = MediaMetadataRetriever()
                    try {
                        if (local.startsWith("/")) r.setDataSource(local)
                        else r.setDataSource(applicationContext, Uri.parse(local))
                        val width = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 16
                        val height = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 9
                        val ratio = width.toFloat() / height.coerceAtLeast(1)
                        val w = if (ratio >= 1) 720 else (720 * ratio).toInt().coerceAtLeast(1)
                        val h = if (ratio >= 1) (720 / ratio).toInt().coerceAtLeast(1) else 720
                        r.getScaledFrameAtTime(1_000_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, w, h)
                    } finally { r.release() }
                } else {
                    val connection = java.net.URL(key).openConnection().apply { connectTimeout = 3500; readTimeout = 5000 }
                    connection.getInputStream().use {
                        BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 2 })
                    }
                }
            }.getOrNull()
            if (bmp != null) {
                thumbCache.put(key, bmp)
                runOnUiThread { if (!isDestroyed && img.tag == key) img.setImageBitmap(bmp) }
            }
        }
    }

    private fun buildQueuePanel(): LinearLayout {
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutDirection = View.LAYOUT_DIRECTION_RTL
            setBackgroundColor(0xFF0B0B10.toInt())
        }
        val head = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(16), dp(12), dp(16), dp(10)) }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        queueTitle = label(15f, true).apply { maxLines = 2; ellipsize = TextUtils.TruncateAt.END; textDirection = View.TEXT_DIRECTION_FIRST_STRONG }
        queueMeta = label(11.5f).apply { alpha = 0.6f; setPadding(0, dp(2), 0, 0) }
        col.addView(queueTitle)
        col.addView(queueMeta)
        head.addView(col, LinearLayout.LayoutParams(0, -2, 1f))
        autoNextPill = label(11.5f, true).apply {
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(6), dp(12), dp(6))
            background = GradientDrawable().apply { setColor(0x24FFFFFF); cornerRadius = dp(16).toFloat() }
            setOnClickListener { toggleAutoNext() }
        }
        head.addView(autoNextPill, LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(8) })
        panel.addView(head, LinearLayout.LayoutParams(-1, -2))
        panel.addView(View(this).apply { setBackgroundColor(0x1AFFFFFF) }, LinearLayout.LayoutParams(-1, 1))
        queueList = ListView(this).apply {
            divider = null
            dividerHeight = 0
            selector = ColorDrawable(Color.TRANSPARENT)
            overScrollMode = View.OVER_SCROLL_NEVER
            adapter = queueAdapter
        }
        panel.addView(queueList, LinearLayout.LayoutParams(-1, 0, 1f))
        return panel
    }

    private fun applyLayout() {
        val dm = resources.displayMetrics
        val portrait = isPortrait() && !inPip && !wideScreen
        val local = localPortrait()
        val sp = stage.layoutParams as FrameLayout.LayoutParams
        val lp = listPanel.layoutParams as FrameLayout.LayoutParams
        val ub = unlockButton.layoutParams as FrameLayout.LayoutParams
        (localHeader.layoutParams as FrameLayout.LayoutParams).let {
            if (it.topMargin != statusInset) {
                it.topMargin = statusInset
                localHeader.layoutParams = it
            }
        }
        (localFooter.layoutParams as FrameLayout.LayoutParams).let {
            val bottom = navInset + dp(16)
            if (it.bottomMargin != bottom) {
                it.bottomMargin = bottom
                localFooter.layoutParams = it
            }
        }
        sp.gravity = Gravity.TOP
        sp.width = -1
        sp.height = -1
        sp.topMargin = 0
        if (local) layoutLocalStage(sp)
        else if (portrait) {
            sp.height = dm.widthPixels * 9 / 16
            sp.topMargin = statusInset
        }

        if (portrait && !local) {
            lp.width = -1
            lp.height = -1
            lp.topMargin = sp.topMargin + sp.height
            lp.gravity = Gravity.TOP
            listPanel.setPadding(0, 0, 0, navInset)
            listPanel.translationY = 0f
            listPanel.visibility = View.VISIBLE
            ub.gravity = Gravity.TOP or Gravity.LEFT
            ub.topMargin = sp.topMargin + sp.height - dp(60)
            ub.bottomMargin = 0
        } else {
            lp.width = minOf(dm.widthPixels, dp(480))
            lp.height = (rootView.height.takeIf { it > 0 } ?: dm.heightPixels) * 60 / 100
            lp.topMargin = 0
            lp.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            listPanel.setPadding(0, 0, 0, navInset)
            if (!queuePanelOpen) listPanel.translationY = 0f
            listPanel.visibility = if (queuePanelOpen && !inPip) View.VISIBLE else View.GONE
            ub.gravity = Gravity.BOTTOM or Gravity.LEFT
            ub.topMargin = 0
            ub.bottomMargin = navInset + dp(24)
        }
        if (local) listPanel.background = rounded(localTheme.surface, 22, localTheme.border)
        else listPanel.setBackgroundColor(0xFF0B0B10.toInt())
        queueScrim.visibility = if (queuePanelOpen && !inPip && (local || !portrait)) View.VISIBLE else View.GONE
        stage.layoutParams = sp
        listPanel.layoutParams = lp
        unlockButton.layoutParams = ub
        renderLocalVisibility()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (locked) { pokeLockHint(); return }
        if (queuePanelOpen) { toggleQueuePanel(); return }
        if (wideScreen) { toggleWideScreen(); return }
        if (subPanel.visibility == View.VISIBLE) hideSubtitlePanel() else {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
    }

    @Suppress("DEPRECATION")
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        wideScreen = state?.getBoolean("wideScreen") == true
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // Solid black everywhere: the white band under the picture was Android's translucent
        // "contrast" scrim on the navigation bar (it turns light over a bright video).
        window.setBackgroundDrawable(ColorDrawable(Color.BLACK))
        window.statusBarColor = Color.BLACK
        window.navigationBarColor = Color.BLACK
        if (Build.VERSION.SDK_INT >= 29) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= 28) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        rootView = root
        root.addOnLayoutChangeListener { v, l, t, r, b, oldL, oldT, oldR, oldB ->
            if (r - l != oldR - oldL || b - t != oldB - oldT) applyLayout()
            if (locked && Build.VERSION.SDK_INT >= 29) v.systemGestureExclusionRects = listOf(Rect(0, 0, r - l, b - t))
        }
        root.setOnApplyWindowInsetsListener { _, insets ->
            val oldStatus = statusInset
            val oldNav = navInset
            readInsets(insets)
            if (oldStatus != statusInset || oldNav != navInset) applyLayout()
            insets
        }
        // Local files put the video between the header and the controls.
        stage = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        view = if (isLocal(intent.dataString)) {
            layoutInflater.inflate(R.layout.ibetoo_player_view, stage, false) as PlayerView
        } else PlayerView(this)
        view.useController = false
        view.setShutterBackgroundColor(Color.BLACK)
        view.setBackgroundColor(Color.BLACK)
        view.setKeepContentOnPlayerReset(true)
        stage.addView(view, FrameLayout.LayoutParams(-1, -1))
        localCover = FrameLayout(this).apply { setBackgroundColor(0xFF171821.toInt()) }
        localCover.addView(ImageView(this).apply {
            setImageResource(R.drawable.ib_video)
            imageTintList = ColorStateList.valueOf(accent)
        }, FrameLayout.LayoutParams(dp(40), dp(40), Gravity.CENTER))
        localThumb = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER }
        localCover.addView(localThumb, FrameLayout.LayoutParams(-1, -1))
        stage.addView(localCover, FrameLayout.LayoutParams(-1, -1))
        gestureLayer = View(this)
        stage.addView(gestureLayer, FrameLayout.LayoutParams(-1, -1))
        spinner = ProgressBar(this).apply { indeterminateTintList = ColorStateList.valueOf(accent); visibility = View.GONE }
        controls = buildControls()
        stage.addView(controls, FrameLayout.LayoutParams(-1, -1))
        stage.addView(spinner, FrameLayout.LayoutParams(dp(44), dp(44), Gravity.CENTER))
        hud = label(16f, true).apply {
            alpha = 0f
            gravity = Gravity.CENTER
            setPadding(dp(18), dp(10), dp(18), dp(10))
            background = GradientDrawable().apply { setColor(0xCC000000.toInt()); cornerRadius = dp(22).toFloat() }
        }
        stage.addView(hud, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.TOP).apply { topMargin = dp(64) })
        extSub = TextView(this).apply {
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(10), dp(4), dp(10), dp(4))
            layoutDirection = View.LAYOUT_DIRECTION_LTR
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
        }
        stage.addView(extSub, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM).apply {
            bottomMargin = dp(46); marginStart = dp(48); marginEnd = dp(48)
        })
        localError = label(13f, true).apply {
            gravity = Gravity.CENTER
            background = rounded(0xDD171821.toInt(), 12)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            isFocusable = true
            setOnClickListener {
                playbackError = null
                visibility = View.GONE
                controller?.prepare()
                controller?.play()
            }
        }
        stage.addView(localError, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        root.addView(stage, FrameLayout.LayoutParams(-1, -1))
        buildLocalPlayer()
        root.addView(localHeader, FrameLayout.LayoutParams(-1, dp(44), Gravity.TOP).apply {
            leftMargin = dp(20); rightMargin = dp(20)
        })
        root.addView(localFooter, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            leftMargin = dp(24); rightMargin = dp(24)
        })
        localFooter.addOnLayoutChangeListener { _, _, top, _, bottom, _, oldTop, _, oldBottom ->
            if (localPortrait() && bottom - top != oldBottom - oldTop) applyLayout()
        }
        queueScrim = View(this).apply {
            setBackgroundColor(0x99000000.toInt())
            visibility = View.GONE
            setOnClickListener { if (queuePanelOpen) toggleQueuePanel() }
        }
        root.addView(queueScrim, FrameLayout.LayoutParams(-1, -1))
        listPanel = buildQueuePanel()
        root.addView(listPanel, FrameLayout.LayoutParams(-1, -1))
        // while locked nothing under this layer (video, controls, the list) receives a touch
        lockShield = View(this).apply {
            visibility = View.GONE
            setOnTouchListener { _, e -> if (e.actionMasked == MotionEvent.ACTION_DOWN) pokeLockHint(); true }
        }
        root.addView(lockShield, FrameLayout.LayoutParams(-1, -1))
        unlockButton = icon(R.drawable.ib_lock, "فتح القفل (ضغطة مطولة)", 38, 11) {}.apply {
            background = circle(0x99000000.toInt())
            imageTintList = ColorStateList.valueOf(accent)
            visibility = View.GONE
            setOnClickListener { pokeLockHint() }
            setOnLongClickListener {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                setLocked(false)
                true
            }
        }
        root.addView(unlockButton, FrameLayout.LayoutParams(dp(38), dp(38), Gravity.BOTTOM or Gravity.LEFT).apply { leftMargin = dp(24); bottomMargin = dp(24) })
        lockHint = label(12f).apply {
            text = "المشغل مقفول. اضغط مطولا على القفل للفتح"
            alpha = 0.85f
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(16), dp(8), dp(16), dp(8))
            background = GradientDrawable().apply { setColor(0x99000000.toInt()); cornerRadius = dp(18).toFloat() }
        }
        root.addView(lockHint, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM).apply { bottomMargin = dp(30) })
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
        val requested = intent.dataString
        if (isLocal(requested)) {
            currentCover = requested
            localTitle.text = intent.getStringExtra("title") ?: requested?.substringAfterLast('/')
            localDetails.text = "فيديو محمّل"
            bindThumb(localThumb, requested, null)
        }
        applyLayout()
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
            resolveIfLazy(p.currentMediaItem)
            scheduleHide()
        }, mainExecutor)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyLayout()
        immersive(!controlsShown)
    }

    private fun isLazy(item: MediaItem?) = item?.mediaMetadata?.extras?.getBoolean("lazy", false) == true

    /**
     * A queue entry that only knows its page address (related / next videos) gets its playable stream the moment
     * it becomes current: the lookup runs off the main thread and the entry is swapped in place.
     */
    private fun resolveIfLazy(item: MediaItem?) {
        val p = controller ?: return
        if (item == null || !isLazy(item) || !resolving.add(item.mediaId)) return
        spinner.visibility = View.VISIBLE
        p.pause()
        val page = item.mediaId
        Thread {
            val result = runCatching { DownloadRuntime.get(applicationContext).streamInfo("vwatch:${QualityControl.savedHeight(this@PlaybackActivity)}:$page", false) }
            runOnUiThread {
                resolving.remove(page)
                val c = controller
                if (c == null || isDestroyed) return@runOnUiThread
                val info = result.getOrNull()
                val stream = info?.get("stream") as? String
                val index = (0 until c.mediaItemCount).firstOrNull { c.getMediaItemAt(it).mediaId == page }
                if (index == null) return@runOnUiThread
                if (stream == null) {
                    Toast.makeText(this, "تعذر تجهيز الفيديو: " + (result.exceptionOrNull()?.message ?: ""), Toast.LENGTH_LONG).show()
                    if (index == c.currentMediaItemIndex && c.hasNextMediaItem()) c.seekToNextMediaItem()
                    return@runOnUiThread
                }
                val old = c.getMediaItemAt(index)
                val baseMeta = old.mediaMetadata.buildUpon().apply {
                    if (old.mediaMetadata.title.isNullOrBlank()) setTitle(info?.get("title")?.toString())
                }.setExtras(Bundle()).build()
                val fresh = StreamResolver.item(page, info, baseMeta, "video")
                val wasCurrent = index == c.currentMediaItemIndex
                c.replaceMediaItem(index, fresh)
                if (wasCurrent) { c.prepare(); c.play() }
            }
        }.start()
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
                    if (localPortrait()) togglePlay() else showControls(!controlsShown)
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
    private fun styledSeek(maxValue: Int, tint: Int = Color.WHITE) = SeekBar(this).apply {
        max = maxValue
        splitTrack = false
        setPadding(dp(10), 0, dp(10), 0)
        progressDrawable = LayerDrawable(arrayOf(
            bar(0x33FFFFFF),
            ClipDrawable(bar(0x73FFFFFF), Gravity.START, ClipDrawable.HORIZONTAL),
            ClipDrawable(bar(tint), Gravity.START, ClipDrawable.HORIZONTAL)
        )).apply {
            setId(0, android.R.id.background)
            setId(1, android.R.id.secondaryProgress)
            setId(2, android.R.id.progress)
            // the layers used to stretch over the whole 26dp control; pin each one to a 3dp line in the middle
            for (i in 0..2) { setLayerHeight(i, dp(3)); setLayerGravity(i, Gravity.CENTER_VERTICAL) }
        }
        thumb = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(tint); setSize(dp(12), dp(12)) }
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
        ccButton.imageTintList = ColorStateList.valueOf(if (on) accent else Color.WHITE)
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
        background = GradientDrawable().apply { setColor(if (selected) accent else 0x26FFFFFF); cornerRadius = dp(18).toFloat() }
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

    private var qualityToken = 0

    /** Quality + dubbing language sheet for YouTube videos; other items just say it is not available. */
    private fun showQualityPanel() {
        val p = controller ?: return
        val page = p.currentMediaItem?.mediaId ?: return
        hideSubtitlePanel(false)
        handler.removeCallbacks(autoHide)
        val token = ++qualityToken
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(20))
            layoutDirection = View.LAYOUT_DIRECTION_RTL
        }
        val head = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        head.addView(TextView(this).apply {
            text = "الجودة والصوت"
            setTextColor(Color.WHITE); textSize = 17f; typeface = Typeface.DEFAULT_BOLD
        }, LinearLayout.LayoutParams(0, -2, 1f))
        head.addView(icon(R.drawable.ib_close, "إغلاق", 36, 9) { hideSubtitlePanel() })
        box.addView(head)
        val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(TextView(this).apply {
            text = "بجهز الخيارات…"; setTextColor(0x99FFFFFF.toInt()); textSize = 12f; setPadding(0, dp(12), 0, 0)
        })
        box.addView(body)
        subPanel.removeAllViews(); subPanel.addView(box)
        subScrim.visibility = View.VISIBLE; subPanel.visibility = View.VISIBLE
        Thread {
            val opts = runCatching { QualityControl.load(page) }.getOrNull()
            runOnUiThread {
                if (isDestroyed || token != qualityToken || subPanel.visibility != View.VISIBLE) return@runOnUiThread
                body.removeAllViews()
                if (opts == null) {
                    body.addView(TextView(this).apply {
                        text = "الجودة واللغة متاحة لفيديوهات يوتيوب فقط."
                        setTextColor(0x99FFFFFF.toInt()); textSize = 12f; setPadding(0, dp(12), 0, 0)
                    })
                    return@runOnUiThread
                }
                val curTrack = p.currentMediaItem?.mediaMetadata?.extras?.getString("track").orEmpty()
                val saved = QualityControl.savedHeight(this)
                fun choose(h: Int, t: String?) {
                    QualityControl.saveHeight(this, h)
                    controller?.let { QualityControl.apply(it, page, opts, h, t ?: curTrack) }
                    hideSubtitlePanel()
                    showHud(if (h == 0) "جودة تلقائية" else h.toString() + "p")
                }
                val pills = ArrayList<View>()
                pills.add(pill("تلقائي", saved == 0) { choose(0, null) })
                opts.heights.sortedByDescending { it.first }.forEach { (h, _) ->
                    pills.add(pill(h.toString() + "p" + if (h >= 1080) " HD" else "", saved == h) { choose(h, null) })
                }
                body.addView(heading("الجودة"))
                body.addView(pillRow(*pills.toTypedArray()))
                if (opts.tracks.isNotEmpty()) {
                    val defaultId = opts.tracks.firstOrNull { it.trackDefault }?.trackId ?: opts.tracks.first().trackId
                    val tp = opts.tracks.map { t ->
                        val on = (curTrack.ifEmpty { defaultId }) == t.trackId
                        pill(t.trackName.ifBlank { t.trackId }, on) { choose(saved, t.trackId) }
                    }
                    body.addView(heading("الدبلجة / لغة الصوت"))
                    body.addView(pillRow(*tp.toTypedArray()))
                }
            }
        }.start()
    }

    private fun hideSubtitlePanel(reschedule: Boolean = true) {
        qualityToken++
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
        if (localPortrait()) {
            renderLocalVisibility()
            if (show) {
                handler.removeCallbacks(ticker)
                handler.post(ticker)
            }
            immersive(locked)
            return
        }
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
        if (!localPortrait() && !queuePanelOpen) handler.postDelayed(autoHide, 3500)
    }

    @Suppress("DEPRECATION")
    private fun immersive(on: Boolean) {
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            (if (on && (!isPortrait() || locked)) View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY else 0)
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
            lockShield.visibility = View.VISIBLE
            if (queuePanelOpen) toggleQueuePanel()
            renderLocalVisibility()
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
            lockShield.visibility = View.GONE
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
        outState.putBoolean("wideScreen", wideScreen)
    }

    private fun togglePlay() {
        val p = controller ?: return
        if (p.isPlaying) p.pause() else {
            playbackError = null
            if (localPortrait()) renderLocalVisibility()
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
        val durationText = clock(duration)
        durationView.text = durationText
        localDuration.text = durationText
        if (scrubbing) return
        val position = clock(p.currentPosition)
        positionView.text = position
        localPosition.text = position
        val progress = if (duration > 0) (p.currentPosition * 1000 / duration).toInt() else 0
        val buffered = if (duration > 0) (p.bufferedPosition * 1000 / duration).toInt() else 0
        seekBar.progress = progress
        localSeek.progress = progress
        seekBar.secondaryProgress = buffered
        localSeek.secondaryProgress = buffered
    }

    private fun refreshState() {
        val p = controller ?: return
        val playIcon = if (p.isPlaying) R.drawable.ib_pause else R.drawable.ib_play
        val playLabel = if (p.isPlaying) "إيقاف مؤقت" else "تشغيل"
        playButton.setImageResource(playIcon)
        localPlay.setImageResource(playIcon)
        playButton.contentDescription = playLabel
        localPlay.contentDescription = playLabel
        val buffering = p.playbackState == Player.STATE_BUFFERING
        spinner.visibility = if (buffering) View.VISIBLE else View.GONE
        playButton.alpha = if (buffering) 0f else 1f
        val item = p.currentMediaItem
        val title = item?.mediaMetadata?.title ?: item?.mediaId?.substringAfterLast('/') ?: ""
        titleView.text = title
        if (localTitle.text != title) localTitle.text = title
        val format = p.videoSize.height.takeIf { it > 0 }?.let { "فيديو محمّل · " + it + "p" } ?: "فيديو محمّل"
        if (localDetails.text != format) localDetails.text = format
        val speed = p.playbackParameters.speed
        speedView.text = speedLabel(speed)
        val speedText = localSpeed.getChildAt(1) as TextView
        val visibleSpeed = if (speed == 1f) "السرعة" else speedLabel(speed)
        if (speedText.text != visibleSpeed) speedText.text = visibleSpeed
        prevButton.alpha = if (p.hasPreviousMediaItem()) 1f else 0.45f
        localPrevious.alpha = if (p.hasPreviousMediaItem() || p.currentPosition >= 3000L) 1f else 0.45f
        nextButton.isEnabled = p.hasNextMediaItem()
        localNext.isEnabled = p.hasNextMediaItem()
        nextButton.alpha = if (p.hasNextMediaItem()) 1f else 0.35f
        localNext.alpha = nextButton.alpha
        if (localPortrait() && !firstFrame && p.playbackState == Player.STATE_READY) {
            handler.removeCallbacks(coverFallback)
            handler.postDelayed(coverFallback, 250)
        }
        refreshQueueHeader()
        refreshProgress()
    }

    /** Starts the requested item (with an optional ordered queue and start position) unless it is already playing. */
    private fun load(p: MediaController) {
        val uri = intent.dataString ?: return
        if (intent.getBooleanExtra("resumePlayer", false)) {
            if (p.currentMediaItem?.mediaId != uri) finish()
            return
        }
        val pending = PlayerBridge.takePendingVideoQueue()
        if (p.currentMediaItem?.mediaId != uri || !pending.isNullOrEmpty()) {
            val uris = intent.getStringArrayExtra("uris")
            val titles = intent.getStringArrayExtra("titles")
            val prefs = getSharedPreferences("playback", MODE_PRIVATE)
            val list: List<MediaItem>
            val index: Int
            if (!pending.isNullOrEmpty()) {
                // a queue built by the app (related videos, a playlist): entries marked lazy get their stream when they come up
                list = pending.map { q ->
                    val id = q["uri"].orEmpty()
                    val meta = MediaMetadata.Builder().setTitle(q["title"].orEmpty())
                    q["channel"]?.takeIf { it.isNotBlank() }?.let { meta.setArtist(it) }
                    q["thumb"]?.takeIf { it.startsWith("https://") }?.let { meta.setArtworkUri(android.net.Uri.parse(it)) }
                    meta.setExtras(Bundle().apply {
                        putString("kind", "video")
                        if (q["lazy"] == "1") putBoolean("lazy", true)
                    })
                    MediaItem.Builder().setMediaId(id).setUri(q["video"] ?: id).setMediaMetadata(meta.build()).build()
                }
                index = list.indexOfFirst { it.mediaId == uri }
            } else if (uris != null && uris.isNotEmpty()) {
                list = uris.mapIndexed { i, u ->
                    MediaItem.Builder().setMediaId(u).setUri(u)
                        .setMediaMetadata(MediaMetadata.Builder().setTitle(titles?.getOrNull(i)).setExtras(videoKind()).build()).build()
                }
                index = list.indexOfFirst { it.mediaId == uri }
            } else {
                val items = DownloadRuntime.get(this).playlist(intent.getBooleanExtra("audio", false))
                index = items.indexOfFirst { it.mediaId == uri }
                list = if (index < 0) listOf(MediaItem.Builder().setMediaId(uri).setUri(uri).setMediaMetadata(MediaMetadata.Builder().setExtras(videoKind()).build()).build()) else items
            }
            val start = intent.getLongExtra("start", -1L)
            p.setMediaItems(list, index.coerceAtLeast(0), if (start >= 0) start else prefs.getLong(uri, 0))
            val quality = pending?.getOrNull(index)
            if (quality != null && !quality["audio"].isNullOrEmpty() && !quality["video"].isNullOrEmpty()) {
                val args = Bundle().apply {
                    putString("page", uri); putString("video", quality["video"]); putString("audio", quality["audio"])
                    putInt("height", quality["height"]?.toIntOrNull() ?: 0); putLong("pos", start.coerceAtLeast(0))
                }
                p.sendCustomCommand(androidx.media3.session.SessionCommand(CMD_MERGE, Bundle.EMPTY), args)
            }
            p.prepare()
        }
        p.play()
    }

    private fun videoKind() = Bundle().apply { putString("kind", "video") }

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
        inPip = isInPictureInPictureMode
        applyLayout()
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
        applyLayout()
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
        thumbCache.evictAll()
        thumbPool.shutdownNow()
        MediaController.releaseFuture(binding)
        super.onDestroy()
    }
}
