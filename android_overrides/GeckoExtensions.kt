package com.vidora.vidora

import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.WebExtension
import org.mozilla.geckoview.WebExtensionController
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Extensions side: AdGuard AdBlocker (from AMO), the ibetoo helper (media sniffing + cookies) and the native-message plumbing. */
object GeckoExtensions {
    const val HELPER_URI = "resource://android/assets/ibetoo_helper/"
    const val HELPER_ID = "helper@ibetoo.app"
    const val ADGUARD_ID = "adguardadblocker@adguard.com"
    const val ADGUARD_URL = "https://addons.mozilla.org/firefox/downloads/latest/adguard-adblocker/latest.xpi"
    private const val APP = "ibetoo"

    private val ui = Handler(Looper.getMainLooper())
    private var rt: GeckoRuntime? = null
    private var started = false
    private var helper: WebExtension? = null
    private var helperDone = false
    private var bgPort: WebExtension.Port? = null
    private val waiters = ArrayList<() -> Unit>()
    private val pending = HashMap<Int, (Boolean, Any?) -> Unit>()
    private var nextId = 1
    var adguard: WebExtension? = null
    var adState = "idle"
    private var adBusy = false
    private val topPorts = HashMap<String, WebExtension.Port>()
    private val cache = HashMap<String, Pair<Long, Any?>>()

    private fun adEvent(state: String, error: String? = null) {
        adState = state
        val m = HashMap<String, Any?>(); m["type"] = "adblock"; m["state"] = state; if (error != null) m["error"] = error
        GeckoPlugin.emit(m)
    }

    private fun isOurs(e: WebExtension): Boolean {
        val n = e.metaData?.name ?: ""
        return e.id == HELPER_ID || e.id == ADGUARD_ID || n.contains("AdGuard", true)
    }

    fun setup(runtime: GeckoRuntime, adblock: Boolean) {
        rt = runtime
        val c = runtime.webExtensionController
        if (!started) {
            started = true
            c.setPromptDelegate(object : WebExtensionController.PromptDelegate {
                override fun onInstallPromptRequest(extension: WebExtension, permissions: Array<String>, origins: Array<String>, dataCollectionPermissions: Array<String>): GeckoResult<WebExtension.PermissionPromptResponse>? =
                    GeckoResult.fromValue(if (isOurs(extension)) WebExtension.PermissionPromptResponse(true, true, true) else WebExtension.PermissionPromptResponse(false, false, false))
                override fun onUpdatePrompt(extension: WebExtension, newPermissions: Array<String>, newOrigins: Array<String>, newDataCollectionPermissions: Array<String>): GeckoResult<AllowOrDeny>? =
                    GeckoResult.fromValue(if (isOurs(extension)) AllowOrDeny.ALLOW else AllowOrDeny.DENY)
                override fun onOptionalPrompt(extension: WebExtension, permissions: Array<String>, origins: Array<String>, dataCollectionPermissions: Array<String>): GeckoResult<AllowOrDeny>? =
                    GeckoResult.fromValue(if (isOurs(extension)) AllowOrDeny.ALLOW else AllowOrDeny.DENY)
            })
            ui.postDelayed({ finishWaiters() }, 5000)
            c.ensureBuiltIn(HELPER_URI, HELPER_ID).accept({ ext ->
                if (ext != null) {
                    helper = ext
                    ext.setMessageDelegate(bgDelegate, APP)
                    try { c.setAllowedInPrivateBrowsing(ext, true) } catch (_: Throwable) {}
                    GeckoPlugin.tabs.values.forEach { attachSession(it) }
                }
                finishWaiters()
            }, { e ->
                GeckoPlugin.emit(mapOf("type" to "helper", "state" to "failed", "error" to e.toString()))
                finishWaiters()
            })
        }
        ensureAdGuard(adblock)
    }

    private fun finishWaiters() {
        helperDone = true
        val l = ArrayList(waiters); waiters.clear()
        l.forEach { try { it() } catch (_: Throwable) {} }
    }

    /** Runs [cb] once the helper extension is installed (or failed / timed out), immediately if setup never ran. */
    fun whenReady(cb: () -> Unit) { if (!started || helperDone) cb() else waiters.add(cb) }

    private fun ensureAdGuard(on: Boolean) {
        val c = rt?.webExtensionController ?: return
        if (adBusy) return
        adBusy = true
        adEvent("checking")
        c.list().accept({ all ->
            val found = all?.firstOrNull { it.id == ADGUARD_ID || (it.metaData?.name ?: "").contains("AdGuard", true) }
            if (found != null) {
                adguard = found
                try { c.setAllowedInPrivateBrowsing(found, true) } catch (_: Throwable) {}
                try {
                    val enabled = found.metaData?.enabled ?: true
                    if (on && !enabled) c.enable(found, WebExtensionController.EnableSource.USER)
                    if (!on && enabled) c.disable(found, WebExtensionController.EnableSource.USER)
                } catch (_: Throwable) {}
                adBusy = false
                adEvent(if (on) "ready" else "off")
            } else if (!on) {
                adBusy = false; adEvent("off")
            } else {
                adEvent("installing")
                c.install(ADGUARD_URL, WebExtensionController.INSTALLATION_METHOD_MANAGER).accept({ ext ->
                    adguard = ext
                    if (ext != null) try { c.setAllowedInPrivateBrowsing(ext, true) } catch (_: Throwable) {}
                    adBusy = false; adEvent("ready")
                }, { e -> adBusy = false; adEvent("failed", e.toString()) })
            }
        }, { e -> adBusy = false; adEvent("failed", e.toString()) })
    }

    // ---- messaging -------------------------------------------------------------------------------------------
    private val bgDelegate = object : WebExtension.MessageDelegate {
        override fun onConnect(port: WebExtension.Port) {
            bgPort = port
            port.setDelegate(object : WebExtension.PortDelegate {
                override fun onPortMessage(message: Any, p: WebExtension.Port) { (message as? JSONObject)?.let { fromBackground(it) } }
                override fun onDisconnect(p: WebExtension.Port) {
                    if (bgPort === p) bgPort = null
                    val l = ArrayList(pending.values); pending.clear()
                    l.forEach { it(false, "انقطع الاتصال بالإضافة") }
                }
            })
        }
    }

    fun attachSession(tab: GeckoTab) {
        val ext = helper ?: return
        try {
            tab.session.webExtensionController.setMessageDelegate(ext, object : WebExtension.MessageDelegate {
                override fun onConnect(port: WebExtension.Port) {
                    port.setDelegate(object : WebExtension.PortDelegate {
                        override fun onPortMessage(message: Any, p: WebExtension.Port) {
                            val m = message as? JSONObject ?: return
                            when (m.optString("type")) {
                                "hello" -> if (m.optBoolean("top", false)) topPorts[tab.id] = p
                                "jsmsg" -> GeckoPlugin.emit(mapOf("type" to "jsmsg", "tabId" to tab.id, "channel" to m.optString("channel"), "data" to m.optString("data")))
                                "evalReply" -> pending.remove(m.optInt("id"))?.invoke(m.optBoolean("ok"), if (m.isNull("data")) null else m.optString("data"))
                            }
                            if (m.optString("type") == "dommedia") {
                                GeckoPlugin.emit(mapOf("type" to "media", "tabId" to tab.id, "url" to m.optString("url"), "pageUrl" to m.optString("page"), "mime" to "", "size" to 0, "source" to "dom"))
                            }
                        }
                        override fun onDisconnect(p: WebExtension.Port) { if (topPorts[tab.id] === p) topPorts.remove(tab.id) }
                    })
                }
            }, APP)
        } catch (_: Throwable) {}
    }

    private fun tabFor(docUrl: String): String? {
        val t = GeckoPlugin.tabs
        return t.values.firstOrNull { docUrl.isNotEmpty() && it.url == docUrl }?.id
            ?: GeckoPlugin.activeTab?.takeIf { t.containsKey(it) } ?: t.keys.firstOrNull()
    }

    private fun fromBackground(m: JSONObject) {
        when (m.optString("type")) {
            "reply" -> pending.remove(m.optInt("id"))?.invoke(m.optBoolean("ok"), if (m.optBoolean("ok")) m.opt("data") else m.optString("error"))
            "media" -> {
                val id = tabFor(m.optString("tabUrl")) ?: return
                GeckoPlugin.emit(mapOf("type" to "media", "tabId" to id, "url" to m.optString("url"), "pageUrl" to m.optString("tabUrl"),
                    "mime" to m.optString("mime"), "size" to m.optLong("size"), "source" to "net"))
            }
        }
    }

    private fun request(op: JSONObject, cb: (Boolean, Any?) -> Unit) {
        MainThread.post {
            val port = bgPort
            if (port == null) { cb(false, "الإضافة المساعدة غير جاهزة"); return@post }
            val id = nextId++
            pending[id] = cb
            try { op.put("id", id); port.postMessage(op) } catch (e: Throwable) { pending.remove(id); cb(false, e.toString()); return@post }
            ui.postDelayed({ pending.remove(id)?.invoke(false, "انتهت مهلة الإضافة") }, 8000)
        }
    }

    private fun toMaps(a: Any?): List<Map<String, Any?>> {
        val arr = a as? JSONArray ?: return emptyList()
        return (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }.map {
            mapOf("name" to it.optString("name"), "value" to it.optString("value"), "domain" to it.optString("domain"),
                "path" to it.optString("path", "/"), "secure" to it.optBoolean("secure"), "httpOnly" to it.optBoolean("httpOnly"))
        }
    }

    private fun cached(key: String): Any? { val e = cache[key]; return if (e != null && System.currentTimeMillis() - e.first < 3000) e.second else null }

    /** Cookie request header ("a=1; b=2") for [url]; cb(true, header) or cb(false, error). */
    fun getCookieHeader(url: String, cb: (Boolean, String?) -> Unit) {
        (cached("h:$url") as? String)?.let { cb(true, it); return }
        request(JSONObject().put("op", "getCookies").put("url", url)) { ok, d ->
            if (!ok) { cb(false, d as? String); return@request }
            val h = toMaps(d).joinToString("; ") { "${it["name"]}=${it["value"]}" }
            cache["h:$url"] = System.currentTimeMillis() to h
            cb(true, h)
        }
    }

    fun getAllCookies(host: String, cb: (Boolean, Any?) -> Unit) {
        @Suppress("UNCHECKED_CAST")
        (cached("a:$host") as? List<Map<String, Any?>>)?.let { cb(true, it); return }
        request(JSONObject().put("op", "getAllCookies").put("host", host)) { ok, d ->
            if (!ok) { cb(false, d); return@request }
            val l = toMaps(d); cache["a:$host"] = System.currentTimeMillis() to l; cb(true, l)
        }
    }

    fun setCookies(url: String, list: List<Map<String, Any?>>, cb: (Boolean, Any?) -> Unit) {
        cache.clear()
        val arr = JSONArray(); list.forEach { arr.put(JSONObject(it)) }
        request(JSONObject().put("op", "setCookies").put("url", url).put("cookies", arr)) { ok, d -> cb(ok, if (ok) true else d) }
    }

    fun registerScripts(list: List<Map<String, Any?>>, cb: (Boolean, Any?) -> Unit) {
        val arr = JSONArray()
        for (s in list) {
            val o = JSONObject()
            o.put("id", s["id"]?.toString() ?: "")
            o.put("js", s["js"]?.toString() ?: "")
            o.put("runAt", (s["runAt"] ?: "document_start").toString().replace('-', '_'))
            o.put("world", (s["world"] ?: "ISOLATED").toString().uppercase())
            if (s["allFrames"] is Boolean) o.put("allFrames", s["allFrames"])
            val m = JSONArray(); (s["matches"] as? List<*>)?.forEach { m.put(it.toString()) }
            o.put("matches", m)
            arr.put(o)
        }
        request(JSONObject().put("op", "registerScripts").put("scripts", arr)) { ok, d -> cb(ok, if (ok) true else d) }
    }

    fun unregisterScript(id: String, cb: (Boolean, Any?) -> Unit) =
        request(JSONObject().put("op", "unregisterScript").put("scriptId", id)) { ok, d -> cb(ok, if (ok) true else d) }

    fun removeCookies(domains: List<String>) {
        cache.clear()
        val a = JSONArray(); domains.forEach { a.put(it) }
        request(JSONObject().put("op", "removeCookies").put("domains", a)) { _, _ -> }
    }

    /** Evaluates [js] in the page's main world (top frame) of [tabId]; cb(true, resultString-or-null). */
    fun evalJs(tabId: String, js: String, cb: (Boolean, Any?) -> Unit) {
        MainThread.post {
            val port = topPorts[tabId]
            if (port == null) { cb(false, "الصفحة غير جاهزة"); return@post }
            val id = nextId++
            pending[id] = cb
            try { port.postMessage(JSONObject().put("op", "eval").put("id", id).put("js", js)) } catch (e: Throwable) { pending.remove(id); cb(false, e.toString()); return@post }
            ui.postDelayed({ pending.remove(id)?.invoke(false, "انتهت مهلة التنفيذ") }, 8000)
        }
    }

    fun clearCookies(done: () -> Unit) {
        cache.clear()
        request(JSONObject().put("op", "clearCookies")) { _, _ -> done() }
    }

    /**
     * For Kotlin callers on a worker thread (FileSaver, YoutubeFeed, DownloadRuntime...): replacement for
     * android.webkit.CookieManager.getCookie(url). Returns "" when unavailable. Never call from the main thread.
     */
    @JvmStatic
    fun cookieHeaderBlocking(url: String): String {
        if (Looper.myLooper() == Looper.getMainLooper()) return ""
        val out = AtomicReference("")
        val latch = CountDownLatch(1)
        getCookieHeader(url) { ok, v -> if (ok) out.set(v ?: ""); latch.countDown() }
        latch.await(9, TimeUnit.SECONDS)
        return out.get()
    }
}
