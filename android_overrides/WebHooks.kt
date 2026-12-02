package com.vidora.vidora

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebSettings
import android.webkit.WebView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * Makes the in-app browser behave like a normal browser. webview_flutter creates the WebView objects, so they are
 * found in the view tree and configured once: cookies (also third-party ones, needed by "sign in with Google"
 * buttons and embedded logins), DOM storage, no scroll bars, and a download listener that reports every file the
 * page tries to download on the 'ibetoo/webdl' event channel. The cookie jar is the one global Android store, so
 * the Google account signed in on the profile page is the same one every page sees.
 */
object WebHooks {
    @Volatile var sink: EventChannel.EventSink? = null
    private val seen: MutableSet<WebView> = java.util.Collections.newSetFromMap(java.util.WeakHashMap<WebView, Boolean>())
    private val handler = Handler(Looper.getMainLooper())
    private var lastPass = 0L
    private var flushing = false

    fun register(messenger: BinaryMessenger) {
        EventChannel(messenger, "ibetoo/webdl").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(arguments: Any?) { sink = null }
        })
    }

    /** Starts watching the activity's view tree (throttled: a pass costs a walk over the views). */
    fun start(activity: Activity) {
        activity.window.decorView.viewTreeObserver.addOnGlobalLayoutListener {
            val now = SystemClock.uptimeMillis()
            if (now - lastPass > 700) { lastPass = now; scan(activity.window.decorView) }
        }
    }

    /** Writes the cookie jar to disk so a sign-in survives the app being killed. */
    fun flush() {
        runCatching { CookieManager.getInstance().flush() }
    }

    private fun startFlushLoop() {
        if (flushing) return
        flushing = true
        handler.postDelayed(object : Runnable {
            override fun run() { flush(); handler.postDelayed(this, 15000) }
        }, 15000)
    }

    private fun scan(view: View) {
        if (view is WebView) { configure(view); return }
        if (view is ViewGroup) for (i in 0 until view.childCount) scan(view.getChildAt(i))
    }

    private fun configure(web: WebView) {
        if (seen.add(web)) {
            runCatching { CookieManager.getInstance().setAcceptCookie(true) }
            runCatching { CookieManager.getInstance().setAcceptThirdPartyCookies(web, true) }
            runCatching {
                web.settings.domStorageEnabled = true
                web.settings.javaScriptCanOpenWindowsAutomatically = true
                web.settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            }
            web.isVerticalScrollBarEnabled = false
            web.isHorizontalScrollBarEnabled = false
            web.overScrollMode = View.OVER_SCROLL_NEVER
            startFlushLoop()
        }
        // Set on every pass: the plugin installs its own listener whenever its navigation delegate is (re)set.
        web.setDownloadListener { url, userAgent, contentDisposition, mimeType, contentLength ->
            sink?.success(
                mapOf(
                    "url" to url,
                    "userAgent" to (userAgent ?: ""),
                    "contentDisposition" to (contentDisposition ?: ""),
                    "mimeType" to (mimeType ?: ""),
                    "contentLength" to contentLength,
                    "referer" to (web.url ?: ""),
                ),
            )
        }
    }
}
