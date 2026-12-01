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

import android.content.ContextWrapper
import org.json.JSONArray
import org.json.JSONObject
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Point
import android.media.MediaMetadataRetriever
import android.provider.DocumentsContract
class DownloadRuntime private constructor(ctx:Context): ContextWrapper(ctx) {
    val pool = Executors.newFixedThreadPool(8)
    private val ui = Handler(Looper.getMainLooper())
    var sink: EventChannel.EventSink? = null
    @Volatile private var ready = false

    private val processIds=ConcurrentHashMap<String,String>()
    private val stopped = ConcurrentHashMap.newKeySet<String>()
    private val progressMap = ConcurrentHashMap<String, Int>()
    private val progressTime=ConcurrentHashMap<String,Long>()
    private val active = AtomicInteger(0)
    private val inflight = AtomicInteger(0)
    @Volatile private var lastNotifPct = -2
    private val engineLock = ReentrantReadWriteLock()


    companion object {
        @Volatile private var instance: DownloadRuntime? = null
        fun get(ctx: Context): DownloadRuntime = instance ?: synchronized(this) {
            instance ?: DownloadRuntime(ctx.applicationContext).also { instance = it }
        }
    }
    private val db = openOrCreateDatabase("downloads.db", MODE_PRIVATE, null)
    private val rows = linkedMapOf<String, JSONObject>()
    private val running = mutableSetOf<String>()
    var service: DownloadService? = null
    private val prefs = getSharedPreferences("queue", MODE_PRIVATE)
    init {
        db.execSQL("CREATE TABLE IF NOT EXISTS jobs(id TEXT PRIMARY KEY, data TEXT NOT NULL)")
        db.execSQL("CREATE TABLE IF NOT EXISTS publications(id TEXT PRIMARY KEY, uri TEXT NOT NULL, copied INTEGER NOT NULL, source TEXT NOT NULL)")
        db.rawQuery("SELECT data FROM jobs ORDER BY id",null).use { c ->
            while(c.moveToNext()) {
                val j = JSONObject(c.getString(0))
                if(j.optString("status")=="running") j.put("status","queued")
                rows[j.getString("id")] = j
            }
        }
    }
    fun playlist(audio:Boolean)=rows.values.filter { it.optString("status")=="done" && it.optBoolean("audio")==audio }.map {
        androidx.media3.common.MediaItem.Builder().setMediaId(it.getString("path")).setUri(it.getString("path"))
          .setMediaMetadata(androidx.media3.common.MediaMetadata.Builder().setTitle(it.getString("title")).build()).build()
    }
    fun inspectFiles():Map<String,Long> {
        val sizes=mutableMapOf<String,Long>()
        val snapshot=synchronizedIds()
        snapshot.forEach { (id,path) ->
            try {
                contentResolver.openAssetFileDescriptor(Uri.parse(path),"r")?.use { sizes[id]=it.length.coerceAtLeast(0) }
            } catch(_:java.io.FileNotFoundException){ sizes[id]=-1L }
            catch(_:SecurityException){ /* A disconnected document provider may become available again. */ }
        }
        return sizes
    }
    private fun synchronizedIds():List<Pair<String,String>> {
        val result=mutableListOf<Pair<String,String>>()
        db.rawQuery("SELECT data FROM jobs",null).use { c ->
            while(c.moveToNext()) { val j=JSONObject(c.getString(0)); if(j.optString("status")=="done") result.add(j.getString("id") to j.getString("path")) }
        }
        return result
    }
    fun snapshot() = rows.values.map { it.toString() }
    private fun save(row: JSONObject) {
        db.execSQL("INSERT OR REPLACE INTO jobs VALUES(?,?)",arrayOf(row.getString("id"),row.toString()))
    }
    fun insert(batch: List<String>, migration: Boolean): Int {
        val added = mutableListOf<JSONObject>()
        db.beginTransaction()
        try {
            for (raw in batch) {
                val j = JSONObject(raw)
                val id = j.getString("id")
                if (rows.containsKey(id) || added.any { it.getString("id")==id }) continue
                if (!migration && (rows.values + added).any { it.optString("url")==j.optString("url") && it.optString("selector")==j.optString("selector") && it.optBoolean("audio")==j.optBoolean("audio") && it.optInt("item")==j.optInt("item") && it.optString("afmt")==j.optString("afmt") && it.optInt("abr")==j.optInt("abr") && it.optString("status")!="error" }) continue
                if(migration && j.optString("status") in listOf("queued","running")) j.put("status","paused")
                save(j)
                added.add(j)
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
        for(j in added) rows[j.getString("id")] = j
        if(added.isNotEmpty()) sink?.success(added.map { it.toString() })
        if(!migration) wake()
        return added.size
    }
    fun retitle(id:String,title:String,thumb:String?) {
        val j=rows[id] ?: return
        j.put("title",title)
        if(!thumb.isNullOrEmpty()) j.put("thumbnail",thumb)
        save(j)
        sink?.success(j.toString())
    }
    fun limits(max:Int, wifi:Boolean) {
        prefs.edit().putInt("max",max.coerceIn(1,4)).putBoolean("wifi",wifi).apply()
        networkChanged()
        if(service == null && rows.values.any { it.optString("status")=="queued" }) wake()
    }
    private fun publication(id:String):String? {
        val info=db.rawQuery("SELECT uri,copied,source FROM publications WHERE id=?",arrayOf(id)).use {
            if(!it.moveToFirst()) null else Triple(Uri.parse(it.getString(0)),it.getInt(1)==1,File(it.getString(2)))
        } ?: return null
        val uri=info.first
        val document=android.provider.DocumentsContract.isDocumentUri(this,uri)
        if(info.second || !info.third.exists()) {
            if(!document) check(contentResolver.update(uri,ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)==1)
            return uri.toString()
        }
        if(document) android.provider.DocumentsContract.deleteDocument(contentResolver,uri) else contentResolver.delete(uri,null,null)
        db.delete("publications","id=?",arrayOf(id))
        return null
    }
    private fun recordTarget(id:String?,uri:Uri,file:File) {
        if(id!=null) db.execSQL("INSERT OR REPLACE INTO publications VALUES(?,?,0,?)",arrayOf(id,uri.toString(),file.path))
    }
    private fun copied(id:String?) {
        if(id!=null) db.execSQL("UPDATE publications SET copied=1 WHERE id=?",arrayOf(id))
    }
    fun cleanOrphans() {
        val keep=rows.keys.toSet()+running
        val dir=File(getExternalFilesDir(null),"dl")
        val stale=dir.listFiles()?.filter { it.isDirectory && it.name !in keep && System.currentTimeMillis()-it.lastModified()>86400000 } ?: emptyList()
        pool.execute { stale.forEach { it.deleteRecursively() } }
    }
    fun wake() {
        if(service != null) { pump(); return }
        if(rows.values.none { it.optString("status")=="queued" }) return
        try { DownloadService.start(this,"جارٍ التحميل…",-1) }
        catch(e:Exception) {
            rows.values.filter { it.optString("status")=="queued" }.forEach { change(it,"error",describe(e)) }
        }
    }
    private fun change(j:JSONObject,status:String, error:String?=null) {
        j.put("status",status).put("error",error)
        save(j)
        sink?.success(j.toString())
    }
    fun pause(id:String) {
        val j=rows[id] ?: return
        if(j.optString("status") !in listOf("queued","running")) return
        change(j,"paused")
        stopWorker(id)
    }
    private fun stopWorker(id:String) {
        val process=processIds[id] ?: return
        if(id in running && stopped.add(id)) pool.execute { YoutubeDL.getInstance().destroyProcessById(process) }
    }
    fun cancelAll() {
        rows.values.filter { it.optString("status") in listOf("queued","running") }.toList().forEach {
            val id=it.getString("id")
            forget(id)
            sink?.success(mapOf("removed" to id))
        }
        pump()
    }
    fun pauseAll() { rows.keys.toList().forEach { pause(it) }; pump() }
    fun resume(id:String) { val j=rows[id] ?: return; if(j.optString("status") in listOf("paused","error")) { change(j,"queued"); wake() } }
    fun forget(id:String) {
        pause(id)
        db.delete("jobs","id=?",arrayOf(id))
        rows.remove(id)
        if(id !in running) File(getExternalFilesDir(null),"dl/$id").deleteRecursively()
        pump()
    }
    fun networkChanged() {
        if(prefs.getBoolean("wifi",false) && !isWifi()) {
            running.forEach { id -> rows[id]?.takeIf { it.optString("status")=="running" }?.let { change(it,"queued"); stopWorker(id) } }
        }
        pump()
    }
    fun pump() {
        val host=service ?: return
        val queued=rows.values.filter { it.optString("status")=="queued" }
        if(queued.isEmpty() && running.isEmpty()) { service=null; host.stopSelf(); return }
        val next=QueuePolicy.next(queued.map { it.getString("id") },running,prefs.getInt("max",2),prefs.getBoolean("wifi",false),isWifi())
        for(id in next) {
            val j=rows.getValue(id)
            if(!running.add(id)) continue
            change(j,"running")
            startDownload(id,j)
        }
    }
    fun <T> background(result: MethodChannel.Result, block: () -> T) {
        pool.execute {
            try {
                val v = block()
                ui.post { result.success(v) }
            } catch (e: Throwable) {
                ui.post { result.error("ENGINE", describe(e), null) }
            }
        }
    }

    fun describe(e: Throwable): String {
        val sb = StringBuilder()
        var t: Throwable? = e
        var depth = 0
        while (t != null && depth < 4) {
            if (depth > 0) sb.append(" <- ")
            sb.append(t.javaClass.simpleName).append(": ").append((t.message ?: "").takeLast(700))
            t = t.cause
            depth++
        }
        return sb.toString()
    }

    @Synchronized
    fun ensureInit() {
        if (ready) return
        YoutubeDL.getInstance().init(applicationContext)
        FFmpeg.getInstance().init(applicationContext)
        ready = true
    }

    fun updateNow(): String {
        check(engineLock.writeLock().tryLock(20, java.util.concurrent.TimeUnit.SECONDS)) { "المحرك مشغول، جرّب بعد انتهاء التحميل" }
        try {
            val r = YoutubeDL.getInstance().updateYoutubeDL(applicationContext)
            getSharedPreferences("vidora", Context.MODE_PRIVATE).edit()
                .putLong("last_update", System.currentTimeMillis()).apply()
            return r?.toString() ?: "محدّث"
        } finally {
            engineLock.writeLock().unlock()
        }
    }

    /** Keeps yt-dlp fresh without ever blocking searches: waits until the app is idle first. */
    fun autoUpdate() {
        try {
            val prefs = getSharedPreferences("vidora", Context.MODE_PRIVATE)
            val last = prefs.getLong("last_update", 0L)
            if (System.currentTimeMillis() - last <= 12L * 3600 * 1000) return
            Thread.sleep(60_000)
            var waits = 0
            while ((active.get() > 0 || inflight.get() > 0) && waits < 20) { Thread.sleep(30_000); waits++ }
            if (active.get() == 0 && inflight.get() == 0) updateNow()
        } catch (e: Throwable) {
        }
    }

    private fun <T> reading(block: () -> T): T {
        inflight.incrementAndGet()
        engineLock.readLock().lock()
        try {
            return block()
        } finally {
            engineLock.readLock().unlock()
            inflight.decrementAndGet()
        }
    }

    private fun emit(m: Map<String, Any?>) { ui.post {
        val id = m["id"] as String
        val row = rows[id] ?: return@post
        when (m["type"]) {
            "progress" -> if (row.optString("status") == "running") {
                row.put("progress", m["progress"]).put("eta", m["eta"])
            } else return@post
            "done" -> {
                row.put("status","done").put("progress",1).put("path",m["path"])
                save(row)
                db.delete("publications","id=?",arrayOf(id))
                pool.execute { File(getExternalFilesDir(null),"dl/$id").deleteRecursively() }
            }
            "error" -> {
                row.put("status","error").put("error",m["message"])
                save(row)
                Notifier.done(this, row.optString("title"), true)
            }
        }
        sink?.success(row.toString())
    } }

    fun isWifi(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
    }

    fun dumpJson(target: String, flat: Boolean): String {
        val req = YoutubeDLRequest(target)
        cookieOption(req)
        req.addOption("-J")
        req.addOption("--no-warnings")
        req.addOption("--skip-download")
        req.addOption("--socket-timeout","15")
        if (!flat) req.addOption("--extractor-args","youtube:skip=translated_subs")
        if (flat) req.addOption("--flat-playlist") else req.addOption("--no-playlist")
        return reading { YoutubeDL.getInstance().execute(req).out }
    }

    @Synchronized private fun refreshNotification() {
        if (progressMap.isEmpty()) return
        val values = progressMap.values.toList()
        if (values.isEmpty()) return
        val avg = values.sum() / values.size
        if (avg == lastNotifPct) return
        lastNotifPct = avg
        Notifier.update(this, "جارٍ تحميل ${active.get()} ملف · $avg%", avg)
    }

    private fun cookieOption(request:YoutubeDLRequest) {
        val f=File(filesDir,"cookies.txt")
        if(f.isFile) request.addOption("--cookies",f.path)
    }
    private fun startDownload(id: String, row: JSONObject) {
        val url=row.getString("url"); val selector=row.getString("selector"); val audio=row.getBoolean("audio"); val title=row.getString("title")
        val itemIndex=row.optInt("item",0)
        val afmt=row.optString("afmt","mp3").ifEmpty { "mp3" }
        val abr=row.optInt("abr",0)
        val power = requireNotNull(getSystemService(android.os.PowerManager::class.java))
        val wakeLock = power.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "ibetoo:download")
        val process=java.util.UUID.randomUUID().toString()
        processIds[id]=process
        stopped.remove(id)
        active.incrementAndGet()
        pool.execute {
            try {
                wakeLock.acquire(6L * 60 * 60 * 1000)
                val previous=publication(id)
                if(previous!=null) {
                    emit(mapOf("id" to id,"type" to "done","path" to previous))
                    return@execute
                }
                ensureInit()
                val dir = File(getExternalFilesDir(null), "dl/$id").apply { mkdirs() }
                val req = YoutubeDLRequest(url)
                cookieOption(req)
                val rate=prefs.getInt("rate",0)
                if(rate>0) req.addOption("--limit-rate","${rate}K")
                if(!audio && prefs.getBoolean("subs",false)) {
                    req.addOption("--write-subs"); req.addOption("--sub-langs","ar.*,en.*"); req.addOption("--embed-subs")
                }
                if(itemIndex>0) { req.addOption("--yes-playlist"); req.addOption("--playlist-items",itemIndex.toString()) }
                else req.addOption("--no-playlist")
                req.addOption("--no-mtime")
                req.addOption("--retries", "10")
                req.addOption("--fragment-retries", "10")
                req.addOption("-N", if(rate>0) "1" else "8")
                req.addOption("-o", File(dir, if(itemIndex>0) "%(title).60B_${itemIndex}.%(ext)s" else "%(title).80B.%(ext)s").absolutePath)
                req.addOption("-f", selector)
                if (audio) {
                    req.addOption("-x")
                    req.addOption("--audio-format", if(afmt=="m4a") "m4a" else "mp3")
                    req.addOption("--audio-quality", if(abr>0) "${abr}K" else "0")
                    req.addOption("--embed-thumbnail")
                    req.addOption("--embed-metadata")
                } else {
                    req.addOption("-S", "res,vcodec:h264,acodec:m4a")
                    req.addOption("--merge-output-format", "mp4")
                }
                reading {
                    check(!stopped.contains(id))
                    YoutubeDL.getInstance().execute(req, process) progressEvent@ { progress, eta, _ ->
                        val pct = progress.toInt().coerceIn(0, 100)
                        if (stopped.contains(id)) throw InterruptedException()
                        val now=android.os.SystemClock.elapsedRealtime()
                        if(progressMap[id]==pct || (pct!=100 && now-(progressTime[id] ?: 0L)<250L)) return@progressEvent
                        progressMap[id]=pct
                        progressTime[id]=now
                        emit(mapOf("id" to id, "type" to "progress", "progress" to (pct / 100.0), "eta" to eta))
                        refreshNotification()
                    }
                }
                val out = dir.listFiles()
                    ?.filter { it.isFile && it.extension.lowercase() in setOf("mp3","m4a","mp4","mkv","webm","opus","ogg","mov","avi","flv","wav","m4v","ts","aac","flac","3gp","jpg","jpeg","png","webp","gif") }
                    ?.maxByOrNull { it.length() }
                    ?: throw IllegalStateException("لم يتم العثور على الملف الناتج")
                check(!stopped.contains(id))
                val published = publish(out, false,job=id)
                emit(mapOf("id" to id, "type" to "done", "path" to published))
                Notifier.done(this, title.ifEmpty { out.name })
            } catch (e: Throwable) {
                if (!stopped.contains(id)) {
                    emit(mapOf("id" to id, "type" to "error", "message" to describe(e)))
                }
            } finally {
                if (wakeLock.isHeld) wakeLock.release()
                processIds.remove(id,process)
                progressTime.remove(id)
                progressMap.remove(id)
                active.decrementAndGet()
                ui.post { running.remove(id); if(id !in rows) File(getExternalFilesDir(null),"dl/$id").deleteRecursively(); pump() }
            }
        }
    }

    /** Copies a finished file into the public Music/Movies folder (visible in gallery/music apps). */
    fun publish(file: File, removeParentDir: Boolean, vault:Boolean=false, job:String?=null): String {
        val ext = file.extension.lowercase()
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: when(ext) { "opus","ogg" -> "audio/ogg"; "m4a" -> "audio/mp4"; "mp3" -> "audio/mpeg"; else -> "application/octet-stream" }
        val isAudio = mime.startsWith("audio")
        val isImage = mime.startsWith("image")
        val tree=prefs.getString("tree",null)
        if(tree!=null || Build.VERSION.SDK_INT<29) {
            check(tree!=null) { "اختار مجلد التحميل من الإعدادات الأول" }
            val root=Uri.parse(tree)
            val parent=android.provider.DocumentsContract.buildDocumentUriUsingTree(root,android.provider.DocumentsContract.getTreeDocumentId(root))
            val uri=requireNotNull(android.provider.DocumentsContract.createDocument(contentResolver,parent,mime,file.name))
            try { recordTarget(job,uri,file); requireNotNull(contentResolver.openOutputStream(uri)).use { out -> copyMedia(file,vault,out) }; copied(job) }
            catch(e:Throwable){ android.provider.DocumentsContract.deleteDocument(contentResolver,uri); if(job!=null) db.delete("publications","id=?",arrayOf(job)); throw e }
            return uri.toString()
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.IS_PENDING, 1)
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                (if (isAudio) Environment.DIRECTORY_MUSIC else if (isImage) Environment.DIRECTORY_PICTURES else Environment.DIRECTORY_MOVIES) + "/ibetoo"
            )
        }
        val collection = if (isAudio)
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        else if (isImage)
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        else
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = contentResolver.insert(collection, values) ?: error("تعذر إنشاء ملف المعرض")
        try {
            recordTarget(job,uri,file)
            // Some volumes permit an atomic rename to the app-owned pending media path.
            val moved=job!=null && Build.VERSION.SDK_INT>=30 && runCatching {
                val path=contentResolver.query(uri,arrayOf(MediaStore.MediaColumns.DATA),null,null,null)?.use { c -> if(c.moveToFirst()) c.getString(0) else null }
                require(!path.isNullOrBlank())
                java.nio.file.Files.move(file.toPath(),File(path).toPath(),java.nio.file.StandardCopyOption.ATOMIC_MOVE,java.nio.file.StandardCopyOption.REPLACE_EXISTING)
            }.isSuccess
            if(!moved) requireNotNull(contentResolver.openOutputStream(uri)).use { out -> copyMedia(file,vault,out) }
            copied(job)
            check(contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)==1)
        } catch(e: Throwable) {
            if(file.exists() || job==null) {
                contentResolver.delete(uri,null,null)
                if(job!=null) db.delete("publications","id=?",arrayOf(job))
            }
            throw e
        }
        if (removeParentDir) file.parentFile?.deleteRecursively()
        return uri.toString()
    }

    private fun copyMedia(file:File,vault:Boolean,out:java.io.OutputStream) {
        if(vault) {
                    val reader=VaultFiles.Reader(VaultFiles.migrate(file))
                    try {
                        val buf=ByteArray(65536); var offset=0L
                        while(offset<reader.onGetSize()) { val n=reader.onRead(offset,buf.size,buf); out.write(buf,0,n); offset+=n }
                    } finally { reader.onRelease() }
                } else file.inputStream().use { it.copyTo(out) }
    }
    /** Moves a public file into the app-private vault folder and removes it from the gallery. */
    fun vaultAdd(uriStr: String, baseName: String): String {
        val uri = Uri.parse(uriStr)
        val mime = contentResolver.getType(uri) ?: "video/mp4"
        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "mp4"
        val safe = baseName.replace(Regex("[^\\p{L}\\p{N}._ -]"), "_").take(60).ifEmpty { "file" }
        val dir = File(filesDir, "vault").apply { mkdirs() }
        val out = File(dir, "${System.currentTimeMillis()}_$safe.$ext")
        contentResolver.openAssetFileDescriptor(uri,"r")?.use { fd -> fd.createInputStream().use { VaultFiles.encrypt(it,fd.length,out) } }
            ?: throw IllegalStateException("تعذر قراءة الملف")
        try { check(if(android.provider.DocumentsContract.isDocumentUri(this,uri)) android.provider.DocumentsContract.deleteDocument(contentResolver,uri) else contentResolver.delete(uri, null, null) == 1) { "تعذر حذف الأصل من المعرض" } } catch (e: Exception) { File(out.path+".sealed").delete(); throw e }
        return out.absolutePath
    }

    // ------------------------------------------------------------------ fast search
    private fun parseLength(t:String?):Int {
        if(t.isNullOrBlank()) return 0
        var total=0
        for(part in t.split(":")) total=total*60+(part.trim().toIntOrNull() ?: return 0)
        return total
    }
    /** YouTube search over plain HTTP (no Python start-up): returns JSON array, throws on any problem so Dart falls back to yt-dlp. */
    fun fastSearch(query:String):String {
        val client=JSONObject().put("clientName","WEB").put("clientVersion","2.20250101.01.00").put("hl","ar").put("gl","EG")
        val body=JSONObject().put("query",query).put("context",JSONObject().put("client",client))
        val conn=(java.net.URL("https://www.youtube.com/youtubei/v1/search?prettyPrint=false").openConnection() as java.net.HttpURLConnection).apply {
            requestMethod="POST"; connectTimeout=6000; readTimeout=8000; doOutput=true
            setRequestProperty("Content-Type","application/json")
            setRequestProperty("User-Agent","Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36")
            setRequestProperty("Accept-Language","ar,en;q=0.8")
            setRequestProperty("Origin","https://www.youtube.com")
        }
        try {
            conn.outputStream.use { it.write(body.toString().toByteArray()) }
            check(conn.responseCode==200) { "HTTP "+conn.responseCode }
            val root=JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            val sections=root.getJSONObject("contents").getJSONObject("twoColumnSearchResultsRenderer")
                .getJSONObject("primaryContents").getJSONObject("sectionListRenderer").getJSONArray("contents")
            val out=JSONArray()
            for(i in 0 until sections.length()) {
                val items=sections.getJSONObject(i).optJSONObject("itemSectionRenderer")?.optJSONArray("contents") ?: continue
                for(k in 0 until items.length()) {
                    val v=items.getJSONObject(k).optJSONObject("videoRenderer") ?: continue
                    val id=v.optString("videoId")
                    if(id.isEmpty()) continue
                    val runs=v.optJSONObject("title")?.optJSONArray("runs")
                    val title=if(runs==null) "" else (0 until runs.length()).joinToString("") { runs.getJSONObject(it).optString("text") }
                    val owner=v.optJSONObject("ownerText")?.optJSONArray("runs")?.optJSONObject(0)?.optString("text") ?: ""
                    val len=v.optJSONObject("lengthText")?.optString("simpleText")
                    out.put(JSONObject().put("id",id).put("title",title).put("uploader",owner).put("duration",parseLength(len))
                        .put("thumbnail","https://i.ytimg.com/vi/$id/mqdefault.jpg"))
                }
            }
            check(out.length()>0) { "empty" }
            return out.toString()
        } finally { conn.disconnect() }
    }

    // ------------------------------------------------------------------ WhatsApp statuses
    private fun statusKey(business:Boolean)=if(business) "wab_tree" else "wa_tree"
    fun statusInfo(business:Boolean):Map<String,Any?> {
        val pkg=if(business) "com.whatsapp.w4b" else "com.whatsapp"
        // Package visibility (Android 11+) can hide an installed app: also try the launch intent and the saved folder grant.
        val installed=try { packageManager.getPackageInfo(pkg,0); true } catch(e:Exception) { false } ||
            packageManager.getLaunchIntentForPackage(pkg)!=null || prefs.getString(statusKey(business),null)!=null
        return mapOf("installed" to installed,"access" to (prefs.getString(statusKey(business),null)!=null),"sdk" to Build.VERSION.SDK_INT)
    }
    fun statusReset(business:Boolean) { prefs.edit().remove(statusKey(business)).apply() }
    private fun collectStatuses(root:Uri,docId:String,depth:Int,out:MutableList<Map<String,Any?>>) {
        val children=DocumentsContract.buildChildDocumentsUriUsingTree(root,docId)
        val cols=arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,DocumentsContract.Document.COLUMN_LAST_MODIFIED,DocumentsContract.Document.COLUMN_SIZE)
        val dirs=mutableListOf<String>()
        contentResolver.query(children,cols,null,null,null)?.use { c ->
            while(c.moveToNext()) {
                val id=c.getString(0); val name=c.getString(1) ?: ""; val mime=c.getString(2) ?: ""
                if(mime==DocumentsContract.Document.MIME_TYPE_DIR) {
                    if(depth<4 && name in setOf(".Statuses","WhatsApp","WhatsApp Business","Media","com.whatsapp","com.whatsapp.w4b")) dirs.add(id)
                } else if(mime.startsWith("image/") || mime.startsWith("video/")) {
                    out.add(mapOf("uri" to DocumentsContract.buildDocumentUriUsingTree(root,id).toString(),"name" to name,"mime" to mime,
                        "modified" to c.getLong(3),"size" to c.getLong(4)))
                }
            }
        }
        if(out.isEmpty()) dirs.forEach { collectStatuses(root,it,depth+1,out) }
    }
    fun statusList(business:Boolean):List<Map<String,Any?>> {
        val tree=prefs.getString(statusKey(business),null) ?: throw IllegalStateException("NO_ACCESS")
        val root=Uri.parse(tree)
        val out=mutableListOf<Map<String,Any?>>()
        try { collectStatuses(root,DocumentsContract.getTreeDocumentId(root),0,out) }
        catch(e:SecurityException) { throw IllegalStateException("NO_ACCESS") }
        catch(e:IllegalArgumentException) { throw IllegalStateException("NO_ACCESS") }
        return out.sortedByDescending { it["modified"] as Long }
    }
    fun statusThumb(uriStr:String,video:Boolean):ByteArray? {
        val uri=Uri.parse(uriStr)
        var bmp:Bitmap?=try { DocumentsContract.getDocumentThumbnail(contentResolver,uri,Point(360,360),null) } catch(e:Exception) { null }
        if(bmp==null && video) {
            val r=MediaMetadataRetriever()
            try { r.setDataSource(this,uri); bmp=r.getFrameAtTime(0) } catch(e:Exception) { } finally { try { r.release() } catch(e:Exception) { } }
        }
        if(bmp==null && !video) {
            val opts=BitmapFactory.Options().apply { inSampleSize=4 }
            bmp=contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it,null,opts) }
        }
        val b=bmp ?: return null
        val out=java.io.ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG,80,out)
        return out.toByteArray()
    }
    fun statusBytes(uriStr:String):ByteArray {
        val bytes=requireNotNull(contentResolver.openInputStream(Uri.parse(uriStr))).use { it.readBytes() }
        check(bytes.size<25*1024*1024) { "الملف كبير" }
        return bytes
    }
    /** Copies a status into the gallery (Pictures/Movies/ibetoo/Status, or the chosen download folder). */
    fun statusSave(uriStr:String,name:String,mime:String):String {
        val src=Uri.parse(uriStr)
        val video=mime.startsWith("video")
        val tree=prefs.getString("tree",null)
        if(tree!=null || Build.VERSION.SDK_INT<29) {
            check(tree!=null) { "اختار مجلد التحميل من الإعدادات الأول" }
            val root=Uri.parse(tree)
            val parent=DocumentsContract.buildDocumentUriUsingTree(root,DocumentsContract.getTreeDocumentId(root))
            val out=requireNotNull(DocumentsContract.createDocument(contentResolver,parent,mime,name))
            try {
                requireNotNull(contentResolver.openInputStream(src)).use { i -> requireNotNull(contentResolver.openOutputStream(out)).use { o -> i.copyTo(o) } }
            } catch(e:Throwable) { DocumentsContract.deleteDocument(contentResolver,out); throw e }
            return out.toString()
        }
        val values=ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,name)
            put(MediaStore.MediaColumns.MIME_TYPE,mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH,(if(video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES)+"/ibetoo/Status")
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val collection=if(video) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY) else MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri=contentResolver.insert(collection,values) ?: error("تعذر إنشاء ملف المعرض")
        try {
            requireNotNull(contentResolver.openInputStream(src)).use { i -> requireNotNull(contentResolver.openOutputStream(uri)).use { o -> i.copyTo(o) } }
            contentResolver.update(uri,ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)
        } catch(e:Throwable) { contentResolver.delete(uri,null,null); throw e }
        return uri.toString()
    }
}
