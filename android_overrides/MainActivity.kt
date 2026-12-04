package com.vidora.vidora

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.locks.ReentrantReadWriteLock

class MainActivity : FlutterActivity() {
    private val runtime by lazy { DownloadRuntime.get(this) }
    private var picker:MethodChannel.Result?=null
    private val prefs by lazy { getSharedPreferences("queue",MODE_PRIVATE) }
    override fun onCreate(savedInstanceState:android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        WebHooks.start(this)
        preferSmoothDisplay()
        UpdateWatch.schedule(this)
    }
    /** Asks for the highest refresh rate at the current resolution (90/120 Hz screens scroll much smoother). */
    @Suppress("DEPRECATION")
    private fun preferSmoothDisplay() {
        runCatching {
            val display=windowManager.defaultDisplay
            val current=display.mode
            val best=display.supportedModes.filter { it.physicalWidth==current.physicalWidth && it.physicalHeight==current.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            window.attributes=window.attributes.apply { preferredDisplayModeId=best.modeId }
        }
    }
    override fun onResume() { super.onResume(); Updater.foreground = true; miniVideo?.setForeground(true); runtime.resumeFromVisibleApp() }
    override fun onPause() { miniVideo?.setForeground(false); Updater.foreground = false; WebHooks.flush(); super.onPause() }
    override fun onStop() { WebHooks.flush(); super.onStop() }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(MediaTools.onActivityResult(this,requestCode,resultCode,data)) return
        if(DeviceMedia.onActivityResult(requestCode,resultCode)) return
        if(requestCode !in 5701..5704) return
        val result=picker ?: return
        picker=null
        val uri=data?.data
        if(resultCode!=RESULT_OK || uri==null){result.success(false); return}
        if(requestCode==5703 || requestCode==5704) {
            try {
                contentResolver.takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION)
                prefs.edit().putString(if(requestCode==5704) "wab_tree" else "wa_tree",uri.toString()).apply()
                result.success(true)
            } catch(e:Exception){ result.error("FOLDER",e.message,null) }
        } else if(requestCode==5701) {
            try {
                contentResolver.takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                prefs.edit().putString("tree",uri.toString()).apply()
                result.success(true)
            } catch(e:Exception){ result.error("FOLDER",e.message,null) }
        } else runtime.background(result) {
            val tmp=File.createTempFile("cookies-",".tmp",filesDir)
            try {
                requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use { reader ->
                    tmp.bufferedWriter().use { writer ->
                        val header=reader.readLine() ?: error("Empty cookie file")
                        require(header.contains("HTTP Cookie File") || header.contains("Netscape")) { "استخدم ملف Netscape cookies.txt" }
                        writer.appendLine(header); reader.copyTo(writer)
                    }
                }
                check(tmp.renameTo(File(filesDir,"cookies.txt")))
            } finally { tmp.delete() }
            true
        }
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        MediaTools.onRequestPermissionsResult(requestCode,grantResults)
        DeviceMedia.onRequestPermissionsResult(requestCode,grantResults)
    }
    private var watch: WatchPlayer? = null
    private var miniVideo: MiniVideo? = null
    override fun cleanUpFlutterEngine(flutterEngine:FlutterEngine) {
        runtime.sink=null
        WebHooks.sink=null
        share?.setMethodCallHandler(null)
        watch?.close(); watch = null
        miniVideo?.close(); miniVideo = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
    private var share:MethodChannel?=null
    override fun onNewIntent(intent:Intent) { super.onNewIntent(intent); setIntent(intent); if(ShareIntake.isShare(intent)) share?.invokeMethod("available",null) }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        PlayerBridge.connect(this)
        super.configureFlutterEngine(flutterEngine)
        watch = WatchPlayer(this, flutterEngine)
        miniVideo = MiniVideo(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SecurityTools.register(this,messenger)
        WebHooks.register(messenger)
        PasswordStore.register(this,messenger)
        SecurityTools.applySavedSecure(this)

        share=MethodChannel(messenger,"ibetoo/share").also { channel -> channel.setMethodCallHandler { _,res ->
            val text=ShareIntake.textOf(intent)
            ShareIntake.clear(intent)
            res.success(text)
        } }
        EventChannel(messenger, "vidora/progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { runtime.sink = events }
            override fun onCancel(arguments: Any?) { runtime.sink = null }
        })

        MethodChannel(messenger, "vidora/engine").setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> runtime.background(result) {
                    runtime.ensureInit()
                    runtime.pool.execute { runtime.autoUpdate() }
                    true
                }
                "info" -> runtime.background(result) { runtime.ensureInit(); runtime.dumpJson(call.argument<String>("url")!!, false) }
                "search" -> runtime.searchBackground(call.argument<String>("searchId"), result, fast = false) {
                    runtime.searchJson(call.argument<String>("query")!!, it)
                }
                "cancelSearch" -> { runtime.cancelSearch(call.arguments as String); result.success(null) }
                "secure" -> { val flag=android.view.WindowManager.LayoutParams.FLAG_SECURE
                    if(call.arguments==true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                "bio" -> {
                    val prompt=android.hardware.biometrics.BiometricPrompt.Builder(this)
                        .setTitle("فتح خزنة ibetoo").setNegativeButton("إلغاء",mainExecutor) { _,_ -> result.success(false) }.build()
                    prompt.authenticate(android.os.CancellationSignal(),mainExecutor,object:android.hardware.biometrics.BiometricPrompt.AuthenticationCallback(){
                        override fun onAuthenticationSucceeded(r:android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) { result.success(true) }
                        override fun onAuthenticationError(code:Int,msg:CharSequence?) { if(code!=13) result.success(false) }
                    })
                }
                "derive" -> runtime.background(result) {
                    val salt=android.util.Base64.decode(call.argument<String>("salt")!!,0)
                    val spec=javax.crypto.spec.PBEKeySpec(call.argument<String>("pin")!!.toCharArray(),salt,210000,256)
                    try { android.util.Base64.encodeToString(javax.crypto.SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded,2) } finally { spec.clearPassword() }
                }
                "vaultPaths" -> runtime.background(result) {
                    File(filesDir,"vault").listFiles()?.filter { it.isFile && !it.name.endsWith(".part") }?.map { it.path.removeSuffix(".sealed") }?.distinct() ?: emptyList<String>()
                }
                "migrateVault" -> runtime.background(result) {
                    val dir=File(filesDir,"vault")
                    dir.listFiles()?.filter { it.isFile && !it.name.endsWith(".sealed") && !it.name.endsWith(".part") }?.forEach { VaultFiles.migrate(it) }
                    true
                }
                "play" -> {
                    val uri=Uri.parse(call.argument<String>("uri")!!)
                    val intent=Intent(this,PlaybackActivity::class.java).setData(uri).putExtra("audio",call.argument<Boolean>("audio")==true)
                    intent.putExtra("resumePlayer", call.argument<Boolean>("resumePlayer") == true)
                    call.argument<Number>("start")?.let { intent.putExtra("start",it.toLong()) }
                    call.argument<List<Map<String,Any?>>>("queue")?.let { q ->
                        intent.putExtra("uris",q.map { it["uri"].toString() }.toTypedArray())
                        intent.putExtra("titles",q.map { (it["title"] ?: "").toString() }.toTypedArray())
                    }
                    miniVideo?.setForeground(false)
                    startActivity(intent); result.success(null)
                }
                "player" -> result.success(PlayerBridge.handle(call.argument<String>("op")!!,call))
                "playAudio" -> {
                    PlayerBridge.load(this,call.argument<String>("uri")!!,call.argument<List<Map<String,Any?>>>("queue"),
                        call.argument<Number>("start")?.toLong() ?: -1L)
                    result.success(null)
                }
                "playbackLookup" -> runtime.playbackLookup(call.argument<String>("id")!!, call.argument<String>("url")!!,
                    call.argument<Int>("height") ?: 0, call.argument<Boolean>("fallback") == true, result)
                "cancelPlaybackLookup" -> { runtime.cancelPlaybackLookup(call.arguments as String); result.success(null) }
                "streamInfo" -> runtime.background(result, true) { runtime.streamInfo(call.argument<String>("url")!!,call.argument<Boolean>("saver")==true) }
                "scheduleList" -> result.success(Scheduler.list(this))
                "scheduleAdd" -> {
                    val ids=call.argument<List<String>>("ids")!!
                    val at=(call.argument<Number>("at")!!).toLong()
                    runtime.background(result) { Scheduler.add(this,ids,at) }
                }
                "scheduleCancel" -> { Scheduler.cancel(this,call.argument<String>("sid")!!,call.argument<Boolean>("resume")==true); result.success(null) }
                "autoList" -> result.success(AutoDownload.list(this))
                "autoAdd" -> {
                    val a=call.arguments as Map<*,*>
                    runtime.background(result) { AutoDownload.add(this,a["url"] as String,(a["selector"] as? String) ?: "bv*+ba/b",(a["label"] as? String) ?: "",
                        a["audio"]==true,(a["afmt"] as? String) ?: "mp3",((a["abr"] as? Number)?.toInt()) ?: 0,a["wifiOnly"]!=false,((a["latest"] as? Number)?.toInt()) ?: 0) }
                }
                "autoRemove" -> { AutoDownload.remove(this,call.argument<String>("sid")!!); result.success(null) }
                "autoPause" -> { AutoDownload.setPaused(this,call.argument<String>("sid")!!,call.argument<Boolean>("paused")==true); result.success(null) }
                "autoWifi" -> { AutoDownload.setWifiOnly(this,call.argument<String>("sid")!!,call.argument<Boolean>("wifiOnly")==true); result.success(null) }
                "autoCheck" -> runtime.background(result) { AutoDownload.checkAll(this).also { AutoDownload.rearm(this) } }
                "bulk" -> { runtime.bulk(call.argument<List<String>>("ids")!!,call.argument<String>("op")!!); result.success(null) }
                "prioritize" -> { runtime.prioritize(call.argument<String>("id")!!); result.success(null) }
                "fileDownload" -> try {
                    result.success(runtime.fileDownload(call.argument<String>("url")!!,call.argument<String>("filename"),call.argument<String>("userAgent"),
                        call.argument<String>("referer"),call.argument<String>("mime")))
                } catch(e:Exception) { result.error("FILE",runtime.describe(e),null) }
                "saveBytes" -> runtime.background(result) {
                    runtime.saveBytes(call.argument<String>("name") ?: "download",call.argument<String>("mime") ?: "",call.argument<String>("base64") ?: "",
                        call.argument<Boolean>("append")==true,call.argument<Boolean>("done")==true)
                }
                "saveImage" -> runtime.background(result) { runtime.saveImage(call.argument<String>("url")!!,call.argument<String>("referer") ?: "") }
                "storageUsage" -> { val ids=runtime.jobIds(); runtime.background(result) { runtime.storageUsage(ids) } }
                "cleanStorage" -> { val ids=runtime.jobIds(); runtime.background(result) { runtime.cleanStorage(ids) } }
                "connections" -> { prefs.edit().putInt("connections",(call.arguments as Int).coerceIn(1,16)).apply(); result.success(true) }
                "autoRetry" -> { prefs.edit().putBoolean("autoRetry",call.arguments as Boolean).apply(); result.success(true) }
                "permissions" -> {
                    val power=getSystemService(android.os.PowerManager::class.java)
                    val notifications=Build.VERSION.SDK_INT<33 || checkSelfPermission("android.permission.POST_NOTIFICATIONS")==PackageManager.PERMISSION_GRANTED
                    result.success(mapOf("notifications" to notifications,"battery" to (power?.isIgnoringBatteryOptimizations(packageName)==true),
                        "install" to packageManager.canRequestPackageInstalls()))
                }
                "openSettings" -> {
                    val own=Uri.parse("package:"+packageName)
                    val intent=when(call.arguments as String) {
                        "battery" -> Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                        "notifications" -> Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,packageName)
                        "install" -> Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,own)
                        else -> Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,own)
                    }
                    runCatching { startActivity(intent) }.onFailure { startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,own)) }
                    result.success(null)
                }
                "shareText" -> {
                    val send=Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,call.arguments as String)
                    startActivity(Intent.createChooser(send,null)); result.success(null)
                }
                "storage" -> {
                    val st=android.os.StatFs(android.os.Environment.getExternalStorageDirectory().path)
                    result.success(mapOf("free" to st.availableBytes,"total" to st.totalBytes))
                }
                "playbackState" -> {
                    val key=call.argument<String>("uri")!!
                    val pp=getSharedPreferences("playback",MODE_PRIVATE)
                    result.success(mapOf("pos" to pp.getLong(key,0L),"dur" to pp.getLong("d:"+key,0L)))
                }
                "web" -> {
                    val uri=Uri.parse(call.arguments as String)
                    require(uri.scheme=="https")
                    startActivity(Intent(Intent.ACTION_VIEW,uri)); result.success(null)
                }
                "updateStart" -> {
                    Updater.start(this, call.argument<String>("url")!!, (call.argument<Number>("size") ?: 0).toLong(), call.argument<String>("sha"))
                    result.success(true)
                }
                "updateStatus" -> result.success(Updater.status(this))
                "updateInstall" -> runtime.background(result) { Updater.install(this) }
                "updateCancel" -> { Updater.cancel(this); result.success(true) }
                "updateConfirm" -> result.success(Updater.openConfirm(this))
                "updateFallback" -> runtime.background(result) { Updater.installFallback(this) }
                "updateReset" -> { Updater.reset(this); result.success(true) }
                "options" -> result.success(mapOf("connections" to prefs.getInt("connections",8),"autoRetry" to prefs.getBoolean("autoRetry",true),"abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: ""),"rate" to prefs.getInt("rate",0),"subs" to prefs.getBoolean("subs",false),"tree" to prefs.getString("tree",null),"cookies" to File(filesDir,"cookies.txt").isFile))
                "rate" -> { prefs.edit().putInt("rate",(call.arguments as Int).coerceIn(0,100000)).apply(); result.success(true) }
                "subs" -> { prefs.edit().putBoolean("subs",call.arguments as Boolean).apply(); result.success(true) }
                "clearCookies" -> { File(filesDir,"cookies.txt").delete(); result.success(true) }
                "clearFolder" -> { prefs.edit().remove("tree").apply(); result.success(true) }
                "folder","cookies" -> {
                    if(picker!=null) result.error("BUSY","اختيار مفتوح بالفعل",null)
                    else {
                        picker=result
                        val folder=call.method=="folder"
                        val pick=if(folder) Intent(Intent.ACTION_OPEN_DOCUMENT_TREE) else Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE)
                        startActivityForResult(pick,if(folder)5701 else 5702)
                    }
                }
                "ytFeed" -> runtime.searchBackground(call.argument<String>("searchId"), result) {
                    YoutubeFeed.fetch(this, call.argument<String>("kind") ?: "home", call.argument<String>("query"), call.argument<String>("continuation"), it)
                }
                "ytRaw" -> runtime.background(result, true) { YoutubeChannelNative.post(this, call.argument<String>("endpoint") ?: "browse", call.argument<String>("body") ?: "{}", call.argument<Boolean>("auth") == true) }
                "ytPlayer" -> runtime.background(result, true) { YoutubeChannelNative.playerStream(this, call.argument<String>("id") ?: "") }
                "ytOpenLink" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url") ?: "")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) { result.success(false) }
                }
                "ytSaveCookies" -> result.success(YoutubeFeed.saveCookies(this))
                "ytSignedIn" -> result.success(YoutubeFeed.signedIn(this))
                "ytSignOut" -> { YoutubeFeed.signOut(this); result.success(null) }
                "fastSearch" -> runtime.searchBackground(call.argument<String>("searchId"), result) {
                    runtime.fastSearch(call.argument<String>("query")!!, it)
                }
                "retitle" -> { runtime.retitle(call.argument<String>("id")!!,call.argument<String>("title") ?: "",call.argument<String>("thumbnail")); result.success(null) }
                "statusInfo" -> result.success(runtime.statusInfo(call.argument<Boolean>("business")==true))
                "statusReset" -> { runtime.statusReset(call.argument<Boolean>("business")==true); result.success(null) }
                "statusList" -> runtime.background(result, true) { runtime.statusList(call.argument<Boolean>("business")==true) }
                "statusThumb" -> runtime.background(result, true) { runtime.statusThumb(call.argument<String>("uri")!!,call.argument<Boolean>("video")==true) }
                "statusBytes" -> runtime.background(result) { runtime.statusBytes(call.argument<String>("uri")!!) }
                "statusSave" -> runtime.background(result) { runtime.statusSave(call.argument<String>("uri")!!,call.argument<String>("name") ?: "status",call.argument<String>("mime") ?: "image/jpeg") }
                "statusPick" -> {
                    if(picker!=null) result.error("BUSY","اختيار مفتوح بالفعل",null)
                    else {
                        val business=call.argument<Boolean>("business")==true
                        val folder=if(business) "WhatsApp Business" else "WhatsApp"
                        val pkg=if(business) "com.whatsapp.w4b" else "com.whatsapp"
                        val path=if(Build.VERSION.SDK_INT>=30) "Android/media/$pkg/$folder/Media/.Statuses" else "$folder/Media/.Statuses"
                        val intent=Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        intent.putExtra(android.provider.DocumentsContract.EXTRA_INITIAL_URI,android.provider.DocumentsContract.buildDocumentUri("com.android.externalstorage.documents","primary:$path"))
                        picker=result
                        startActivityForResult(intent,if(business) 5704 else 5703)
                    }
                }
                "inspect" -> runtime.background(result) { runtime.inspectFiles() }
                "clean" -> { runtime.cleanOrphans(); result.success(null) }
                "snapshot" -> result.success(runtime.snapshot())
                "insert" -> { result.success(runtime.insert(call.argument<List<String>>("rows")!!,call.argument<Boolean>("migration")==true)) }
                "powerGet" -> result.success(PowerRules.get(this))
                "powerSet" -> { PowerRules.set(this,call.argument<Map<String,Any>>("rules")!!); runtime.pump(); result.success(null) }
                "powerStatus" -> result.success(runtime.heldReason ?: "")
                "limits" -> { runtime.limits(call.argument<Int>("max")!!,call.argument<Boolean>("wifi")!!); result.success(null) }
                "cancel" -> { runtime.pause(call.argument<String>("id")!!); runtime.pump(); result.success(null) }
                "resume" -> { runtime.resume(call.argument<String>("id")!!); result.success(null) }
                "discard" -> { runtime.forget(call.argument<String>("id")!!); result.success(null) }
                "open" -> {
                    try {
                        val uri = Uri.parse(call.argument<String>("uri"))
                        val mime = contentResolver.getType(uri) ?: "*/*"
                        val apk = mime == "application/vnd.android.package-archive" || (uri.lastPathSegment ?: "").endsWith(".apk", true)
                        if (apk && Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                            // First time: the person must allow installs from ibetoo, then press open again.
                            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        startActivity(
                            Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN", runtime.describe(e), null)
                    }
                }
                "delete" -> runtime.background(result) {
                    val uri=Uri.parse(call.argument<String>("uri"))
                    check(if(android.provider.DocumentsContract.isDocumentUri(this,uri)) android.provider.DocumentsContract.deleteDocument(contentResolver,uri) else contentResolver.delete(uri,null,null)>0) { "تعذر حذف الملف" }; true
                }
                "shareApps" -> runtime.background(result) { ShareTools.apps(this,call.argument<String>("path")!!,call.argument<Boolean>("audio")==true) }
                "shareSend" -> runtime.background(result) {
                    ShareTools.send(this,call.argument<List<String>>("paths")!!,call.argument<Boolean>("audio")==true,call.argument<String>("pkg"),call.argument<String>("cls"),call.argument<String>("title") ?: ""); true
                }
                "renameFile" -> runtime.background(result) {
                    val id=call.argument<String>("id")
                    val uri=ShareTools.rename(this,call.argument<String>("uri")!!,call.argument<String>("name")!!)
                    if(id!=null) MainThread.call { runtime.renameRow(id,uri,call.argument<String>("name")!!) }
                    uri
                }
                "saveCopy" -> runtime.background(result) { ShareTools.saveCopy(this,call.argument<String>("uri")!!,call.argument<Boolean>("audio")==true) }
                "vaultAdd" -> runtime.background(result) { runtime.vaultAdd(call.argument<String>("uri")!!, call.argument<String>("name") ?: "file") }
                "vaultRestore" -> runtime.background(result) {
                    val f = VaultFiles.file(this,call.argument<String>("path")!!)
                    val u = runtime.publish(f, false,true)
                    check(File(f.path+".sealed").delete())
                    u
                }
                "vaultDelete" -> runtime.background(result) { check(VaultFiles.migrate(VaultFiles.file(this,call.argument<String>("path")!!)).delete()); true }
                "isWifi" -> result.success(runtime.isWifi(call.argument<Boolean>("unmetered") == true))
                "requestNotif" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1001)
                    }
                    result.success(true)
                }
                "mediaTools" -> MediaTools.handle(this,runtime,call,result)
                "mediaMarkers" -> result.success(PlaybackMarkers.handle(this,call))
                "mediaConvert" -> MediaConvert.handle(this,runtime,call,result)
                "deviceMedia" -> DeviceMedia.handle(this,runtime,call,result)
                "engineStatus" -> runtime.background(result) { runtime.engineStatus() }
                "updateEngine" -> runtime.background(result) { runtime.updateNow() }
                else -> result.notImplemented()
            }
        }
    }

}
