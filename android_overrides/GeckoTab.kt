package com.vidora.vidora

import android.content.Intent
import android.net.Uri
import android.view.View
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.ContentBlocking
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSessionSettings
import org.mozilla.geckoview.GeckoView
import org.mozilla.geckoview.WebRequestError
import org.mozilla.geckoview.WebResponse

/** One browser tab = one retained GeckoSession (survives platform-view dispose/re-create). */
class GeckoTab(val id: String, private val rt: GeckoRuntime, private val priv: Boolean, desktop: Boolean) {
    var url = ""
    var title = ""
    var canBack = false
    var canForward = false
    var progress = 0
    var loading = false
    var desktop = desktop
        private set
    private var blocked = 0
    private var blockedPosted = false
    private var attached: GeckoView? = null
    private var lastExternal = ""
    private var lastExternalAt = 0L

    val session: GeckoSession = GeckoSession(
        GeckoSessionSettings.Builder()
            .usePrivateMode(priv)
            .userAgentMode(if (desktop) GeckoSessionSettings.USER_AGENT_MODE_DESKTOP else GeckoSessionSettings.USER_AGENT_MODE_MOBILE)
            .viewportMode(if (desktop) GeckoSessionSettings.VIEWPORT_MODE_DESKTOP else GeckoSessionSettings.VIEWPORT_MODE_MOBILE)
            .build()
    )

    private fun ev(type: String, vararg kv: Pair<String, Any?>) {
        val m = HashMap<String, Any?>(); m["type"] = type; m["tabId"] = id
        kv.forEach { m[it.first] = it.second }
        GeckoPlugin.emit(m)
    }

    fun stateMap(): Map<String, Any?> = mapOf(
        "url" to url, "title" to title, "canGoBack" to canBack, "canGoForward" to canForward,
        "progress" to progress, "loading" to loading, "desktop" to desktop, "private" to priv)

    fun open(initial: String?) {
        session.contentDelegate = content
        session.navigationDelegate = nav
        session.progressDelegate = prog
        session.permissionDelegate = GeckoPrompts.permissions(this)
        session.promptDelegate = GeckoPrompts.prompts(this)
        session.contentBlockingDelegate = object : ContentBlocking.Delegate {
            override fun onContentBlocked(s: GeckoSession, e: ContentBlocking.BlockEvent) {
                blocked++
                if (!blockedPosted) {
                    blockedPosted = true
                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ blockedPosted = false; ev("blocked", "count" to blocked) }, 700)
                }
            }
        }
        session.open(rt)
        session.setActive(GeckoPlugin.activeTab == null || GeckoPlugin.activeTab == id)
        if (!initial.isNullOrEmpty()) {
            GeckoExtensions.whenReady { GeckoExtensions.attachSession(this); load(initial) }
        } else GeckoExtensions.whenReady { GeckoExtensions.attachSession(this) }
    }

    fun attach(v: GeckoView) {
        attached?.let { if (it !== v) try { it.releaseSession() } catch (_: Throwable) {} }
        try { v.setSession(session) } catch (_: Throwable) {}
        attached = v
    }

    fun detach(v: GeckoView) {
        if (attached === v) { try { v.releaseSession() } catch (_: Throwable) {}; attached = null }
        else try { v.releaseSession() } catch (_: Throwable) {}
    }

    fun load(raw: String) {
        var u = raw.trim()
        if (u.isEmpty()) return
        if (!Regex("^[a-zA-Z][a-zA-Z0-9+.-]*:").containsMatchIn(u)) u = "https://$u"
        session.loadUri(u)
    }

    fun setDesktop(on: Boolean) {
        desktop = on
        session.settings.userAgentMode = if (on) GeckoSessionSettings.USER_AGENT_MODE_DESKTOP else GeckoSessionSettings.USER_AGENT_MODE_MOBILE
        session.settings.viewportMode = if (on) GeckoSessionSettings.VIEWPORT_MODE_DESKTOP else GeckoSessionSettings.VIEWPORT_MODE_MOBILE
        session.reload()
    }

    fun setTextZoom(percent: Int) {
        try { rt.settings.fontSizeFactor = (percent.coerceIn(50, 300)) / 100f } catch (_: Throwable) {}
    }

    fun find(text: String, backwards: Boolean) {
        if (text.isEmpty()) { session.finder.clear(); ev("find", "current" to 0, "total" to 0); return }
        var flags = 0
        if (backwards) flags = flags or GeckoSession.FINDER_FIND_BACKWARDS
        session.finder.displayFlags = GeckoSession.FINDER_DISPLAY_HIGHLIGHT_ALL
        session.finder.find(text, flags).accept({ r ->
            if (r != null) ev("find", "current" to r.current, "total" to r.total, "found" to r.found)
        }, { })
    }

    fun close() {
        try { attached?.releaseSession() } catch (_: Throwable) {}
        attached = null
        GeckoDownloads.dropTab(id)
        try { session.close() } catch (_: Throwable) {}
    }

    private val content = object : GeckoSession.ContentDelegate {
        override fun onTitleChange(s: GeckoSession, t: String?) { title = t ?: ""; ev("title", "title" to title) }
        override fun onCloseRequest(s: GeckoSession) { ev("close") }
        override fun onCrash(s: GeckoSession) { ev("crash"); s.close(); s.open(rt); GeckoExtensions.attachSession(this@GeckoTab); attached?.let { try { it.setSession(s) } catch (_: Throwable) {} }; if (url.isNotEmpty()) s.loadUri(url) }
        override fun onKill(s: GeckoSession) { onCrash(s) }
        override fun onFullScreen(s: GeckoSession, full: Boolean) {
            val w = GeckoPlugin.activity.window
            @Suppress("DEPRECATION")
            w.decorView.systemUiVisibility = if (full) (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE) else View.SYSTEM_UI_FLAG_VISIBLE
            ev("fullscreen", "on" to full)
        }
        override fun onContextMenu(s: GeckoSession, x: Int, y: Int, e: GeckoSession.ContentDelegate.ContextElement) {
            ev("contextmenu", "x" to x, "y" to y, "link" to e.linkUri, "src" to e.srcUri, "title" to e.title, "alt" to e.altText, "kind" to e.type)
        }
        override fun onExternalResponse(s: GeckoSession, r: WebResponse) { GeckoDownloads.offer(id, r) }
    }

    private val nav = object : GeckoSession.NavigationDelegate {
        override fun onLocationChange(s: GeckoSession, u: String?, perms: MutableList<GeckoSession.PermissionDelegate.ContentPermission>, userGesture: Boolean) {
            url = u ?: ""; ev("url", "url" to url, "secure" to url.startsWith("https://"))
        }
        override fun onCanGoBack(s: GeckoSession, v: Boolean) { canBack = v; ev("nav", "canGoBack" to canBack, "canGoForward" to canForward) }
        override fun onCanGoForward(s: GeckoSession, v: Boolean) { canForward = v; ev("nav", "canGoBack" to canBack, "canGoForward" to canForward) }
        override fun onLoadRequest(s: GeckoSession, r: GeckoSession.NavigationDelegate.LoadRequest): GeckoResult<AllowOrDeny>? {
            val uri = r.uri
            val scheme = uri.substringBefore(':', "").lowercase()
            if (scheme in SAFE) return GeckoResult.fromValue(AllowOrDeny.ALLOW)
            return GeckoResult.fromValue(if (external(uri, scheme)) AllowOrDeny.DENY else AllowOrDeny.ALLOW)
        }
        override fun onNewSession(s: GeckoSession, uri: String): GeckoResult<GeckoSession>? {
            ev("newtab", "url" to uri, "opener" to id); return GeckoResult.fromValue(null)
        }
        override fun onLoadError(s: GeckoSession, uri: String?, e: WebRequestError): GeckoResult<String>? {
            ev("error", "url" to uri, "code" to e.code, "category" to e.category); return null
        }
    }

    private val prog = object : GeckoSession.ProgressDelegate {
        override fun onPageStart(s: GeckoSession, u: String) { loading = true; progress = 0; blocked = 0; ev("loading", "loading" to true, "url" to u) }
        override fun onPageStop(s: GeckoSession, ok: Boolean) { loading = false; progress = 100; ev("loading", "loading" to false, "success" to ok) }
        override fun onProgressChange(s: GeckoSession, p: Int) { progress = p; ev("progress", "progress" to p) }
    }

    /** Handles non-web schemes. Returns true when the app consumed the navigation. */
    private fun external(uri: String, scheme: String): Boolean {
        val now = System.currentTimeMillis()
        if (uri == lastExternal && now - lastExternalAt < 1500) return true
        lastExternal = uri; lastExternalAt = now
        val act = GeckoPlugin.activity
        return try {
            if (scheme == "intent") {
                val i = Intent.parseUri(uri, Intent.URI_INTENT_SCHEME)
                i.addCategory(Intent.CATEGORY_BROWSABLE); i.component = null; i.selector = null
                val fb = i.getStringExtra("browser_fallback_url")
                if (i.resolveActivity(act.packageManager) != null) { act.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); ev("external", "url" to uri) }
                else if (!fb.isNullOrEmpty()) MainThread.post { session.loadUri(fb) }
                true
            } else {
                val i = Intent(Intent.ACTION_VIEW, Uri.parse(uri)).addCategory(Intent.CATEGORY_BROWSABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (i.resolveActivity(act.packageManager) != null) { act.startActivity(i); ev("external", "url" to uri); true } else false
            }
        } catch (_: Throwable) { false }
    }

    companion object {
        private val SAFE = setOf("http", "https", "about", "blob", "data", "javascript", "file", "resource", "moz-extension", "view-source", "ws", "wss", "")
    }
}
