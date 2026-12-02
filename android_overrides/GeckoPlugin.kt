package com.vidora.vidora

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.View
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoRuntimeSettings
import org.mozilla.geckoview.GeckoView
import java.io.File

/**
 * GeckoView (Firefox engine) bridge. The ONLY in-app browser engine.
 * MethodChannel 'ibetoo/gecko', EventChannel 'ibetoo/gecko/events', platform view type 'ibetoo/gecko_view'.
 * Everything runs on the main thread; cookie/download work hops to workers internally.
 */
object GeckoPlugin {
    const val VIEW_TYPE = "ibetoo/gecko_view"
    const val CHANNEL = "ibetoo/gecko"
    const val EVENTS = "ibetoo/gecko/events"
    private val ui = Handler(Looper.getMainLooper())

    lateinit var activity: Activity
    var sink: EventChannel.EventSink? = null
    var runtime: GeckoRuntime? = null
    var initError: String? = null
    val tabs = HashMap<String, GeckoTab>()
    private val backlog = ArrayList<Map<String, Any?>>()
    private var resultListener: ((Int, Int, android.content.Intent?) -> Boolean)? = null
    var activeTab: String? = null
    private var permListener: ((IntArray) -> Unit)? = null
    private var permCode = 0

    fun requestPermissions(perms: Array<String>, code: Int, cb: (IntArray) -> Unit) {
        permListener = cb; permCode = code
        try { activity.requestPermissions(perms, code) } catch (_: Throwable) { permListener = null; cb(IntArray(0)) }
    }

    /** Posts an event to Dart (any thread). Events sent before Dart listens are kept (max 200). */
    fun emit(m: Map<String, Any?>) = MainThread.post {
        val s = sink
        if (s != null) s.success(m) else { if (backlog.size < 200) backlog.add(m) }
    }

    fun ensureRuntime(): GeckoRuntime {
        runtime?.let { return it }
        val st = GeckoRuntimeSettings.Builder()
            .aboutConfigEnabled(false)
            .remoteDebuggingEnabled(false)
            .consoleOutput(false)
            .javaScriptEnabled(true)
            .webFontsEnabled(true)
            .loginAutofillEnabled(true)
            .build()
        val rt = GeckoRuntime.create(activity.applicationContext, st)
        try {
            val cb = rt.settings.contentBlocking
            cb.setAntiTracking(org.mozilla.geckoview.ContentBlocking.AntiTracking.DEFAULT)
            cb.setCookieBehavior(org.mozilla.geckoview.ContentBlocking.CookieBehavior.ACCEPT_NON_TRACKERS)
            cb.setSafeBrowsing(org.mozilla.geckoview.ContentBlocking.SafeBrowsing.DEFAULT)
        } catch (_: Throwable) {}
        try { rt.autocompleteStorageDelegate = GeckoLogins.delegate() } catch (_: Throwable) {}
        runtime = rt
        return rt
    }

    fun startActivityForResult(intent: android.content.Intent, code: Int, cb: (Int, android.content.Intent?) -> Unit) {
        resultListener = { rc, res, data -> if (rc == code) { cb(res, data); true } else false }
        try { activity.startActivityForResult(intent, code) } catch (e: Throwable) { resultListener = null; cb(Activity.RESULT_CANCELED, null) }
    }

    fun register(engine: FlutterEngine, act: Activity) {
        activity = act
        engine.plugins.add(object : FlutterPlugin, ActivityAware {
            override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {}
            override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {}
            override fun onAttachedToActivity(b: ActivityPluginBinding) {
                b.addActivityResultListener { rc, res, data -> resultListener?.invoke(rc, res, data) ?: false }
                b.addRequestPermissionsResultListener { rc, _, grants ->
                    if (rc == permCode && permListener != null) { val l = permListener; permListener = null; l?.invoke(grants); true } else false
                }
            }
            override fun onDetachedFromActivityForConfigChanges() {}
            override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) {}
            override fun onDetachedFromActivity() {}
        })
        val messenger = engine.dartExecutor.binaryMessenger
        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(a: Any?, s: EventChannel.EventSink?) {
                sink = s
                val copy = ArrayList(backlog); backlog.clear()
                copy.forEach { s?.success(it) }
            }
            override fun onCancel(a: Any?) { sink = null }
        })
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, res ->
            try { handle(call, res) } catch (e: Throwable) { res.error("GECKO", e.message ?: e.toString(), null) }
        }
        engine.platformViewsController.registry.registerViewFactory(VIEW_TYPE, object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                val id = ((args as? Map<*, *>)?.get("tabId") as? String) ?: ""
                return GeckoViewHolder(context, id)
            }
        })
    }

    private class GeckoViewHolder(ctx: Context, private val tabId: String) : PlatformView {
        private val view = GeckoView(ctx)
        init { tabs[tabId]?.attach(view) }
        override fun getView(): View = view
        override fun dispose() { try { val t = tabs[tabId]; if (t != null) t.detach(view) else view.releaseSession() } catch (_: Throwable) {} }
    }

    private fun applySettings(call: MethodCall) {
        val rt = ensureRuntime()
        call.argument<String>("trackingProtection")?.let { lvl ->
            try {
                val strict = lvl == "strict"
                val cb = rt.settings.contentBlocking
                cb.setAntiTracking(if (strict) org.mozilla.geckoview.ContentBlocking.AntiTracking.STRICT else org.mozilla.geckoview.ContentBlocking.AntiTracking.DEFAULT)
                cb.setEnhancedTrackingProtectionLevel(if (strict) org.mozilla.geckoview.ContentBlocking.EtpLevel.STRICT else org.mozilla.geckoview.ContentBlocking.EtpLevel.DEFAULT)
            } catch (_: Throwable) {}
        }
        call.argument<Boolean>("httpsOnly")?.let { on ->
            try { rt.settings.setAllowInsecureConnections(if (on) GeckoRuntimeSettings.HTTPS_ONLY else GeckoRuntimeSettings.ALLOW_ALL) } catch (_: Throwable) {}
        }
        call.argument<Boolean>("javaScript")?.let { on -> try { rt.settings.javaScriptEnabled = on } catch (_: Throwable) {} }
    }

    private fun tab(call: MethodCall): GeckoTab {
        val id = call.argument<String>("tabId") ?: error("tabId")
        return tabs[id] ?: error("no such tab")
    }

    private fun handle(call: MethodCall, res: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                val adblock = call.argument<Boolean>("adblock") ?: true
                try {
                    val rt = ensureRuntime()
                    GeckoExtensions.setup(rt, adblock)
                    res.success(mapOf("ok" to true, "version" to GECKO_VERSION, "adblock" to adblock))
                } catch (t: Throwable) {
                    initError = t.toString()
                    res.success(mapOf("ok" to false, "error" to (t.message ?: t.toString())))
                }
            }
            "createTab" -> {
                val id = call.argument<String>("tabId") ?: error("tabId")
                tabs.remove(id)?.close()
                val t = GeckoTab(id, ensureRuntime(), call.argument<Boolean>("private") ?: false, call.argument<Boolean>("desktop") ?: false)
                tabs[id] = t
                t.open(call.argument<String>("url"))
                res.success(true)
            }
            "loadUrl" -> { tab(call).load(call.argument<String>("url") ?: ""); res.success(true) }
            "goBack" -> { tab(call).session.goBack(); res.success(true) }
            "goForward" -> { tab(call).session.goForward(); res.success(true) }
            "reload" -> { tab(call).session.reload(); res.success(true) }
            "stop" -> { tab(call).session.stop(); res.success(true) }
            "setDesktop" -> { tab(call).setDesktop(call.argument<Boolean>("desktop") ?: false); res.success(true) }
            "setActive" -> {
                val id = call.argument<String>("tabId"); activeTab = id
                tabs.forEach { (k, t) -> t.session.setActive(k == id) }
                res.success(true)
            }
            "closeTab" -> { tabs.remove(call.argument<String>("tabId"))?.close(); res.success(true) }
            "find" -> { tab(call).find(call.argument<String>("text") ?: "", call.argument<Boolean>("backwards") ?: false); res.success(true) }
            "clearFind" -> { tab(call).session.finder.clear(); res.success(true) }
            "setZoom", "setTextZoom" -> { tab(call).setTextZoom(call.argument<Number>("percent")?.toInt() ?: 100); res.success(true) }
            "exitFullscreen" -> { tab(call).session.exitFullScreen(); res.success(true) }
            "getState" -> res.success(tab(call).stateMap())
            "getCookies" -> GeckoExtensions.getCookieHeader(call.argument<String>("url") ?: "") { ok, v -> if (ok) res.success(v) else res.error("COOKIES", v, null) }
            "getAllCookies" -> GeckoExtensions.getAllCookies(call.argument<String>("host") ?: "") { ok, v -> if (ok) res.success(v) else res.error("COOKIES", v as? String, null) }
            "setCookies" -> {
                @Suppress("UNCHECKED_CAST")
                val list = (call.argument<List<Map<String, Any?>>>("cookies")) ?: emptyList()
                GeckoExtensions.setCookies(call.argument<String>("url") ?: "", list) { ok, v -> if (ok) res.success(true) else res.error("COOKIES", v as? String, null) }
            }
            "clearData" -> {
                GeckoExtensions.clearCookies {
                    try {
                        val rt = ensureRuntime()
                        rt.storageController.clearData(org.mozilla.geckoview.StorageController.ClearFlags.ALL)
                            .accept({ res.success(true) }, { res.success(true) })
                    } catch (t: Throwable) { res.success(true) }
                }
            }
            "registerScripts" -> {
                @Suppress("UNCHECKED_CAST")
                val list = (call.argument<List<Map<String, Any?>>>("scripts")) ?: emptyList()
                GeckoExtensions.registerScripts(list) { ok, v -> if (ok) res.success(true) else res.error("SCRIPTS", v as? String, null) }
            }
            "unregisterScript" -> GeckoExtensions.unregisterScript(call.argument<String>("id") ?: "") { ok, v -> if (ok) res.success(true) else res.error("SCRIPTS", v as? String, null) }
            "evalJs" -> GeckoExtensions.evalJs(call.argument<String>("tabId") ?: "", call.argument<String>("js") ?: "") { ok, v -> if (ok) res.success(v as? String) else res.error("EVAL", v as? String, null) }
            "setSettings" -> { applySettings(call); res.success(true) }
            "acceptDownload" -> {
                res.success(GeckoDownloads.accept(call.argument<String>("downloadId") ?: "", call.argument<String>("filename")))
            }
            "rejectDownload" -> { GeckoDownloads.reject(call.argument<String>("downloadId") ?: ""); res.success(true) }
            "dispose" -> {
                tabs.values.toList().forEach { it.close() }; tabs.clear(); res.success(true)
            }
            else -> res.notImplemented()
        }
    }

    const val GECKO_VERSION = "161.0.20261118180411"
}
