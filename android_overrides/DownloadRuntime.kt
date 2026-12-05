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
    val pool = Executors.newFixedThreadPool(6)
    /** Downloads run on their own threads so that many of them never starve search or analysis. */
    private val workers = Executors.newCachedThreadPool()
    /** Jobs waiting out a short back-off before an automatic retry. */
    private val holding = mutableMapOf<String, Long>()
    private val savedProgressAt = mutableMapOf<String, Long>()
    private val diskLock = Any()
    private val reservedBytes = mutableMapOf<String, Long>()
    private val committing = ConcurrentHashMap.newKeySet<String>()
    private var lastDefaultNetwork: Long? = null
    private var serviceRequested = false
    private val ui = Handler(Looper.getMainLooper())
    var sink: EventChannel.EventSink? = null
    /** EventChannel sinks must only be touched on the main thread. */
    private fun emitSink(v: Any?) { MainThread.post { sink?.success(v) } }
    @Volatile private var ready = false

    private val processIds=ConcurrentHashMap<String,String>()
    private val stopped = ConcurrentHashMap.newKeySet<String>()
    /** Live connections of direct file downloads, so a pause can close a blocked read. */
    private val fileConns = ConcurrentHashMap<String, java.net.HttpURLConnection>()
    private val fileSeq = java.util.concurrent.atomic.AtomicLong(0)
    private val progressMap = ConcurrentHashMap<String, Int>()
    private val progressTime=ConcurrentHashMap<String,Long>()
    private val active = AtomicInteger(0)
    private val inflight = AtomicInteger(0)
    @Volatile private var lastNotifPct = -2
    private val engineLock = ReentrantReadWriteLock()


    companion object {
        const val MAX_PARALLEL = 8
        const val MAX_AUTO_RETRIES = 3
        /** Marks the worker of a direct file download in [processIds] (there is no yt-dlp process to kill). */
        const val FILE_PROCESS = "file-download"
        const val BROWSER_UA = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"
        const val INFO_TTL = 25L * 60 * 1000
        private val MEDIA_EXT = setOf("mp3","m4a","mp4","mkv","webm","opus","ogg","mov","avi","flv","wav","m4v","ts","aac","flac","3gp","jpg","jpeg","png","webp","gif")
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
        db.execSQL("CREATE TABLE IF NOT EXISTS publications(id TEXT PRIMARY KEY, uri TEXT NOT NULL, copied INTEGER NOT NULL, source TEXT NOT NULL, bytes INTEGER NOT NULL DEFAULT -1)")
        val hasBytes = db.rawQuery("PRAGMA table_info(publications)", null).use { cursor ->
            var found = false
            while(cursor.moveToNext()) if(cursor.getString(1) == "bytes") found = true
            found
        }
        if(!hasBytes) db.execSQL("ALTER TABLE publications ADD COLUMN bytes INTEGER NOT NULL DEFAULT -1")
        db.rawQuery("SELECT data FROM jobs ORDER BY id",null).use { c ->
            while(c.moveToNext()) {
                val j = JSONObject(c.getString(0))
                j.put("status", QueuePolicy.restoredStatus(j.optString("status")))
                if(j.optString("status")=="queued") j.put("stage","").put("speed","").put("eta",0)
                rows[j.getString("id")] = j
            }
        }
    }
    fun playlist(audio:Boolean)=rows.values.filter { it.optString("status")=="done" && it.optBoolean("audio")==audio && it.optString("kind")!="file" }.map {
        val meta=androidx.media3.common.MediaMetadata.Builder().setTitle(it.getString("title"))
        val art=it.optString("thumbnail")
        if(art.startsWith("https://")) meta.setArtworkUri(Uri.parse(art))
        androidx.media3.common.MediaItem.Builder().setMediaId(it.getString("path")).setUri(it.getString("path"))
          .setMediaMetadata(meta.build()).build()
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
        if(added.isNotEmpty()) emitSink(added.map { it.toString() })
        if(!migration) wake()
        return added.size
    }
    fun retitle(id:String,title:String,thumb:String?) {
        val j=rows[id] ?: return
        j.put("title",title)
        if(!thumb.isNullOrEmpty()) j.put("thumbnail",thumb)
        save(j)
        emitSink(j.toString())
    }
    /** After a rename: the finished file keeps its row, with the new uri and title. */
    fun renameRow(id:String,path:String,title:String) {
        val j=rows[id] ?: return
        j.put("path",path).put("title",title)
        save(j)
        db.execSQL("UPDATE publications SET uri=? WHERE id=?",arrayOf(path,id))
        emitSink(j.toString())
    }
    fun limits(max:Int, wifi:Boolean) {
        prefs.edit().putInt("max",max.coerceIn(1,MAX_PARALLEL)).putBoolean("wifi",wifi).apply()
        networkChanged()
        if(service == null && rows.values.any { it.optString("status")=="queued" }) wake()
    }
    private data class Publication(val uri:Uri,val copied:Boolean,val source:File,val bytes:Long)
    private fun publication(id:String):String? {
        val info=db.rawQuery("SELECT uri,copied,source,bytes FROM publications WHERE id=?",arrayOf(id)).use {
            if(!it.moveToFirst()) null else Publication(Uri.parse(it.getString(0)),it.getInt(1)==1,File(it.getString(2)),it.getLong(3))
        } ?: return null
        val uri=info.uri
        val document=DocumentsContract.isDocumentUri(this,uri)
        // Process death can land between an atomic move and the SQLite update. Check
        // the pending destination itself rather than assuming any missing source moved.
        val moved=!document && !info.source.exists() && info.bytes >= 0L && runCatching {
            contentResolver.openFileDescriptor(uri,"r")?.use { it.statSize == info.bytes } == true
        }.getOrDefault(false)
        if(info.copied || moved) {
            if(!document) check(contentResolver.update(uri,ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)==1)
            return uri.toString()
        }
        // Don't create a second destination if the provider refuses to discard the
        // unfinished one. The original receipt remains available for a manual retry.
        if(document) check(DocumentsContract.deleteDocument(contentResolver,uri)) { "تعذّر تنظيف محاولة الحفظ السابقة" }
        else contentResolver.delete(uri,null,null)
        db.delete("publications","id=?",arrayOf(id))
        return null
    }
    private fun recordTarget(id:String?,uri:Uri,file:File) {
        if(id!=null) db.execSQL("INSERT OR REPLACE INTO publications(id,uri,copied,source,bytes) VALUES(?,?,0,?,?)",arrayOf(id,uri.toString(),file.path,file.length()))
    }
    private fun copied(id:String?) {
        if(id!=null) db.execSQL("UPDATE publications SET copied=1 WHERE id=?",arrayOf(id))
    }
    fun cleanOrphans() {
        val keep=rows.keys.toSet()+running
        val dir=File(getExternalFilesDir(null),"dl")
        val stale=dir.listFiles()?.filter { it.isDirectory && it.name !in keep && System.currentTimeMillis()-it.lastModified()>86400000 } ?: emptyList()
        pool.execute {
            stale.forEach { it.deleteRecursively() }
            dropInstalledUpdate()
            File(cacheDir,"info").listFiles()?.filter { System.currentTimeMillis()-it.lastModified()>INFO_TTL }?.forEach { it.delete() }
        }
    }
    /** The downloaded update APK is dead weight (often 100 MB) once that version is installed. */
    private fun dropInstalledUpdate() {
        runCatching {
            val dir=File(cacheDir,"updates")
            File(dir,"incoming.apk").takeIf { System.currentTimeMillis()-it.lastModified()>3600000 }?.delete()
            val apk=File(dir,"ibetoo.apk")
            if(!apk.isFile) return
            val info=packageManager.getPackageArchiveInfo(apk.path,0)
            val installed=packageManager.getPackageInfo(packageName,0)
            if(info==null || info.longVersionCode<=installed.longVersionCode) apk.delete()
        }
    }
    private fun sizeOf(f:File?):Long {
        if(f==null || !f.exists()) return 0L
        return runCatching { f.walkBottomUp().filter { it.isFile }.sumOf { it.length() } }.getOrDefault(0L)
    }
    fun storageUsage(ids:Set<String>):Map<String,Long> {
        val dl=File(getExternalFilesDir(null),"dl")
        var partial=0L; var orphan=0L
        dl.listFiles()?.forEach { if(it.name in ids) partial+=sizeOf(it) else orphan+=sizeOf(it) }
        val updates=sizeOf(File(cacheDir,"updates"))
        val cache=(sizeOf(cacheDir)-updates).coerceAtLeast(0)+sizeOf(externalCacheDir)
        val app = applicationInfo
        val archives = listOf(app.sourceDir) + (app.splitSourceDirs?.toList() ?: emptyList())
        val footprint = runCatching {
            val manager = getSystemService(android.app.usage.StorageStatsManager::class.java)
            manager?.queryStatsForPackage(app.storageUuid ?: android.os.storage.StorageManager.UUID_DEFAULT, packageName, android.os.Process.myUserHandle())
        }.getOrNull()
        val native = sizeOf(File(app.nativeLibraryDir))
        return mapOf("engine" to sizeOf(File(noBackupFilesDir,"youtubedl-android")),"updates" to updates,
            "cache" to cache,"partial" to partial,"orphan" to orphan,"vault" to sizeOf(File(filesDir,"vault")),
            "apk" to archives.sumOf { File(it).length() }, "native" to native,
            "appBytes" to (footprint?.appBytes ?: -1L), "dataBytes" to (footprint?.dataBytes ?: -1L),
            "freeBytes" to filesDir.usableSpace)
    }
    /** Removes only data that can be recreated: caches, update packages and abandoned temp folders. */
    fun cleanStorage(ids:Set<String>):Boolean {
        File(getExternalFilesDir(null),"dl").listFiles()?.filter { it.name !in ids }?.forEach { it.deleteRecursively() }
        cacheDir.listFiles()?.filter { it.name!="WebView" }?.forEach { it.deleteRecursively() }
        externalCacheDir?.listFiles()?.forEach { it.deleteRecursively() }
        return true
    }
    fun jobIds():Set<String> = rows.keys.toSet()+running

    fun wake() {
        if(service != null) { pump(); return }
        if(serviceRequested || rows.values.none { it.optString("status")=="queued" }) return
        try {
            DownloadService.start(this,"جارٍ التحميل…",-1)
            serviceRequested = true
            // Do not wedge wakeups if the OS accepts the start but never delivers it.
            ui.postDelayed({ if(service == null) serviceRequested = false }, 10_000L)
        } catch(e:Exception) {
            serviceRequested = false
            val deferred = e is IllegalStateException && (e.javaClass.simpleName == "ForegroundServiceStartNotAllowedException" || Build.VERSION.SDK_INT < 31)
            rows.values.filter { it.optString("status")=="queued" }.forEach {
                if(deferred) { it.put("stage","waiting_app"); change(it,"queued") }
                else change(it,"error",describe(e))
            }
        }
    }

    fun resumeFromVisibleApp() { wake() }
    fun serviceStarted(host: DownloadService) { serviceRequested = false; service = host }

    private fun deferForForeground() {
        lastDefaultNetwork = null
        running.toList().forEach { restartForQueue(it, "waiting_app") }
        rows.values.filter { it.optString("status")=="queued" }.forEach {
            it.put("stage", "waiting_app").put("speed", "").put("eta", 0)
            change(it, "queued")
        }
    }

    fun serviceGone(host: DownloadService) {
        if(service !== host) return
        service = null
        serviceRequested = false
        deferForForeground()
    }
    private fun change(j:JSONObject,status:String, error:String?=null) {
        j.put("status",status).put("error",error)
        save(j)
        emitSink(j.toString())
    }
    fun pause(id:String) {
        val j=rows[id] ?: return
        if(j.optString("status") !in listOf("queued","running")) return
        j.put("stage","").put("speed","").put("eta",0)
        holding.remove(id)
        change(j,"paused")
        stopWorker(id)
    }
    private fun stopWorker(id:String) {
        val process=processIds[id] ?: return
        if(id in running && stopped.add(id)) {
            if(process==FILE_PROCESS) {
                val connection = fileConns[id]
                if(connection != null) pool.execute { runCatching { connection.disconnect() } }
            } else pool.execute { YoutubeDL.getInstance().destroyProcessById(process) }
        }
    }
    fun cancelAll() {
        bulk(rows.values.filter { it.optString("status") in listOf("queued","running") }
            .map { it.getString("id") }.filterNot(committing::contains), "remove")
    }
    fun pauseAll() { rows.keys.toList().forEach { pause(it) }; pump() }
    fun resume(id:String) {
        val j=rows[id] ?: return
        if(j.optString("status") in listOf("paused","error")) {
            holding.remove(id); j.put("tries",0); change(j,"queued"); wake()
        }
    }
    /** Applies one operation to many jobs and dispatches only once, so pausing a playlist never starts its next item. */
    fun bulk(ids:List<String>,op:String) {
        when(op) {
            "pause" -> { ids.forEach { pause(it) }; pump() }
            "resume" -> {
                ids.forEach { id ->
                    val j=rows[id] ?: return@forEach
                    if(j.optString("status") in listOf("paused","error")) { holding.remove(id); j.put("tries",0); change(j,"queued") }
                }
                wake()
            }
            "remove" -> {
                ids.forEach { pause(it) }
                ids.forEach { id -> db.delete("jobs","id=?",arrayOf(id)); rows.remove(id)
                    holding.remove(id)
                    if(id !in running) workspaceDir(id).deleteRecursively()
                    emitSink(mapOf("removed" to id)) }
                pump()
            }
        }
    }
    /** Moves a waiting job to the front of the queue. */
    fun prioritize(id:String) {
        val j=rows[id] ?: return
        j.put("prio",System.currentTimeMillis())
        if(j.optString("status") in listOf("paused","error")) { j.put("tries",0); j.put("status","queued").put("error",null as String?) }
        holding.remove(id)
        save(j); emitSink(j.toString()); wake()
    }
    fun forget(id:String) {
        pause(id)
        db.delete("jobs","id=?",arrayOf(id))
        rows.remove(id)
        holding.remove(id)
        if(id !in running) workspaceDir(id).deleteRecursively()
        pump()
    }
    fun networkChanged() {
        pump()
    }
    /** Why queued jobs are waiting for a connection or scheduling rule. */
    @Volatile var heldReason:String?=null
    private var lastRate=-1
    private fun restartForQueue(id: String, stage: String) {
        if(id in committing) return
        val row = rows[id]?.takeIf { it.optString("status") == "running" } ?: return
        row.put("stage", stage).put("speed", "").put("eta", 0)
        change(row, "queued")
        stopWorker(id)
    }

    fun pump() {
        val host=service ?: return
        val queued=rows.values.filter { it.optString("status")=="queued" }
        if(queued.isEmpty() && running.isEmpty()) { heldReason=null; service=null; host.stopSelf(); return }
        val hold=PowerRules.holdReason(this)
        val cm = getSystemService(ConnectivityManager::class.java)
        val network = cm?.activeNetwork
        val caps = network?.let { cm?.getNetworkCapabilities(it) }
        val wifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        val online = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        val networkHandle = network?.networkHandle
        val previousNetwork = lastDefaultNetwork
        lastDefaultNetwork = networkHandle
        val wait = QueuePolicy.networkWait(online, prefs.getBoolean("wifi", false), wifi)
            ?: hold?.let { "waiting_rule" }
        val reason = when (wait) {
            "waiting_network" -> "في انتظار الاتصال بالإنترنت"
            "waiting_wifi" -> "في انتظار الواي فاي"
            else -> hold
        }
        if (heldReason != reason) {
            lastNotifPct = -2
            if (reason != null) Notifier.update(this, reason, -1)
        }
        heldReason = reason
        for (row in queued) {
            val stage = QueuePolicy.nextStage(wait, row.getString("id") in holding)
            if (row.optString("stage") != stage) {
                row.put("stage", stage).put("speed", "").put("eta", 0)
                change(row, "queued")
            }
        }
        if (wait != null) {
            running.toList().forEach { restartForQueue(it, wait) }
            return
        }
        // The network changed while Wi-Fi-only was off: reconnect using the new
        // default route, and reuse the same partial bytes instead of duplicating jobs.
        if(QueuePolicy.switchRequiresResume(previousNetwork, networkHandle, wait)) {
            running.toList().forEach { restartForQueue(it, "resume") }
        }
        // the speed schedule changed: restart running downloads so they pick up the new limit
        val rateNow=PowerRules.rateKb(this,prefs.getInt("rate",0))
        if(lastRate>=0 && rateNow!=lastRate && running.isNotEmpty()) {
            lastRate=rateNow
            running.toList().forEach { restartForQueue(it, "") }
        }
        val ready=queued.filter { it.getString("id") !in holding }.sortedByDescending { it.optLong("prio") }
        val next=QueuePolicy.next(ready.map { it.getString("id") },running,prefs.getInt("max",3),prefs.getBoolean("wifi",false),wifi)
        for(id in next) {
            val j=rows.getValue(id)
            if(!running.add(id)) continue
            val hasProgress = j.optDouble("progress", 0.0) > 0
            j.put("stage", if (hasProgress) "resume" else "prepare").put("speed", "").put("eta", 0)
            change(j,"running")
            startDownload(id,j)
        }
    }
    private fun transient(message:String):Boolean {
        val l=message.lowercase()
        return listOf("timed out","connection reset","connection aborted","connection abort","unable to resolve host","failed to resolve",
            "temporary failure","network is unreachable","remote end closed","incompleteread","http error 5","read error",
            "unexpected end of stream","unexpected end of file","no address associated","unknownhostexception").any { it in l }
    }
    /** Returns true when the failure was turned into a delayed automatic retry. */
    private fun scheduleRetry(row:JSONObject,message:String):Boolean {
        if(!prefs.getBoolean("autoRetry",true) || !transient(message)) return false
        val tries=row.optInt("tries",0)
        if(tries>=MAX_AUTO_RETRIES) return false
        val id=row.getString("id")
        row.put("tries",tries+1).put("stage","retry").put("speed", "").put("eta", 0)
        val delay = 5000L * (tries + 1)
        val due = android.os.SystemClock.elapsedRealtime() + delay
        holding[id] = due
        change(row,"queued")
        ui.postDelayed({
            if (holding[id] == due) {
                holding.remove(id)
                pump()
            }
        }, delay)
        return true
    }
    /** Quick calls (YouTube's JSON API, stream links, status checks) run here, so slow yt-dlp jobs on [pool] never delay them. */
    private val fastPool = Executors.newCachedThreadPool()

    private val playbackJobs = ConcurrentHashMap<String, java.util.concurrent.FutureTask<Map<String, Any?>>>()

    fun playbackLookup(id: String, page: String, height: Int, fallback: Boolean, result: MethodChannel.Result) {
        val task = object : java.util.concurrent.FutureTask<Map<String, Any?>>(java.util.concurrent.Callable {
            val videoId = StreamResolver.videoId(page)
            if (videoId != null && !fallback) {
                val fast = fastPool.submit<Map<String, Any?>> { StreamResolver.videoMap(page, videoId, height) }
                try {
                    return@Callable fast.get(7, java.util.concurrent.TimeUnit.SECONDS)
                } catch (e: InterruptedException) {
                    throw e
                } catch (_: java.util.concurrent.ExecutionException) {
                    // Try the extractor once for videos without a usable direct format.
                } catch (_: java.util.concurrent.TimeoutException) {
                } finally {
                    fast.cancel(true)
                }
            }
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            videoPreview(page, id, height, fallback)
        }) {
            override fun done() {
                playbackJobs.remove(id, this)
                ui.post {
                    try {
                        result.success(get())
                    } catch (e: Exception) {
                        result.error("PLAYBACK", describe(e.cause ?: e), null)
                    }
                }
            }
        }
        playbackJobs[id] = task
        fastPool.execute(task)
    }

    fun cancelPlaybackLookup(id: String) {
        if (playbackJobs.remove(id)?.cancel(true) == true) {
            fastPool.execute { runCatching { YoutubeDL.getInstance().destroyProcessById(id) } }
        }
    }

    private val searches = ConcurrentHashMap<String, SearchJob>()

    internal fun searchBackground(id: String?, result: MethodChannel.Result, fast: Boolean = true, block: (SearchJob?) -> String) {
        if (id == null) {
            background(result, fast) { block(null) }
            return
        }
        val job = SearchJob(id)
        searches[id] = job
        background(result, fast) {
            try {
                job.checkActive()
                val value = block(job)
                job.checkActive()
                value
            } finally {
                searches.remove(id, job)
            }
        }
    }

    fun cancelSearch(id: String) {
        val job = searches[id] ?: return
        job.cancel()
        fastPool.execute { runCatching { YoutubeDL.getInstance().destroyProcessById(id) } }
    }

    fun <T> background(result: MethodChannel.Result, fast: Boolean = false, block: () -> T) {
        (if (fast) fastPool else pool).execute {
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

    private val engineRelease by lazy { EngineRelease(applicationContext) }
    private val checkingUpdate = java.util.concurrent.atomic.AtomicBoolean()

    fun engineStatus(): Map<String, Any?> {
        ensureInit()
        return reading { engineRelease.status() }
    }

    fun updateNow(): String {
        check(checkingUpdate.compareAndSet(false, true)) { "engine update busy" }
        try {
            ensureInit()
            return engineRelease.update { replace ->
                val lock = engineLock.writeLock()
                check(lock.tryLock(2, java.util.concurrent.TimeUnit.SECONDS)) { "engine update busy" }
                try { replace() } finally { lock.unlock() }
            }
        } finally {
            checkingUpdate.set(false)
        }
    }

    /** Keeps yt-dlp fresh without ever blocking searches: waits until the app is idle first. */
    fun autoUpdate() {
        try {
            val prefs = getSharedPreferences("vidora", Context.MODE_PRIVATE)
            val last = prefs.getLong("last_update", 0L)
            if (System.currentTimeMillis() - maxOf(last, prefs.getLong("last_auto_attempt", 0L)) <= 24L * 3600 * 1000) return
            Thread.sleep(8_000)
            var waits = 0
            while ((active.get() > 0 || inflight.get() > 0) && waits < 20) { Thread.sleep(30_000); waits++ }
            if (active.get() == 0 && inflight.get() == 0) {
                prefs.edit().putLong("last_auto_attempt", System.currentTimeMillis()).apply()
                updateNow()
            }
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
                val stage = m["stage"] as? String ?: ""
                val oldStage = row.optString("stage")
                if (stage == "prepare" && oldStage == "resume") return@post
                row.put("progress", m["progress"]).put("eta", m["eta"]).put("stage", m["stage"]).put("speed", m["speed"]).put("size", m["size"])
                val now = android.os.SystemClock.elapsedRealtime()
                if (oldStage != stage || now - (savedProgressAt[id] ?: 0L) >= 5000L) {
                    save(row)
                    savedProgressAt[id] = now
                }
            } else return@post
            "meta" -> {
                (m["title"] as? String)?.let { row.put("title",it) }
                (m["label"] as? String)?.let { row.put("label",it) }
                (m["mime"] as? String)?.let { row.put("mime",it) }
                save(row)
            }
            "done" -> {
                row.put("status","done").put("progress",1).put("path",m["path"]).put("stage","").put("speed","")
                savedProgressAt.remove(id)
                (m["bytes"] as? Long)?.let { row.put("bytes",it) }
                (m["title"] as? String)?.let { row.put("title",it) }
                (m["mime"] as? String)?.let { row.put("mime",it) }
                db.beginTransaction()
                try {
                    save(row)
                    db.delete("publications","id=?",arrayOf(id))
                    db.setTransactionSuccessful()
                } finally { db.endTransaction() }
                pool.execute { workspaceDir(id).deleteRecursively() }
            }
            "error" -> {
                if (row.optString("status") != "running") return@post
                val message=m["message"]?.toString() ?: ""
                if(scheduleRetry(row,message)) return@post
                row.put("status","error").put("error",message).put("speed","").put("eta",0)
                save(row)
                Notifier.done(this, row.optString("title"), true)
            }
        }
        emitSink(row.toString())
    } }

    fun isWifi(unmetered: Boolean = false): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
            (!unmetered || caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
    }

    private fun infoFile(url:String):File {
        val hash=java.security.MessageDigest.getInstance("SHA-1").digest(url.toByteArray()).joinToString("") { "%02x".format(it) }
        return File(File(cacheDir,"info").apply { mkdirs() },"$hash.json")
    }
    private fun freshInfo(url:String):File? = infoFile(url).takeIf { it.isFile && it.length()>2 && System.currentTimeMillis()-it.lastModified()<INFO_TTL }

    fun dumpJson(target: String, flat: Boolean, firstOnly: Boolean = false, end: Int = 1000, playbackId: String? = null): String =
        dumpJson(target, flat, firstOnly, end, playbackId, null)

    internal fun searchJson(target: String, search: SearchJob?): String {
        ensureInit()
        return dumpJson(target, true, false, 1000, null, search)
    }

    private fun dumpJson(target: String, flat: Boolean, firstOnly: Boolean, end: Int, playbackId: String?, search: SearchJob?): String {
        val req = YoutubeDLRequest(target)
        cookieOption(req)
        req.addOption("-J")
        req.addOption("--no-warnings")
        req.addOption("--force-ipv4")
        req.addOption("--extractor-retries",if (playbackId == null) "3" else "0")
        req.addOption("--skip-download")
        req.addOption("--socket-timeout",if (playbackId == null) "15" else "7")
        if (!flat) req.addOption("--extractor-args","youtube:skip=translated_subs")
        if (firstOnly) req.addOption("--playlist-items","1")
        if (flat) { req.addOption("--flat-playlist"); req.addOption("--playlist-end",end.toString()) } else req.addOption("--no-playlist")
        val out = reading {
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            search?.checkActive()
            val id = playbackId ?: search?.id
            if (id == null) YoutubeDL.getInstance().execute(req).out
            else YoutubeDL.getInstance().execute(req, id).out
        }
        // The analysis is reused by the download that usually follows, so it can start immediately.
        if (!flat && !firstOnly) runCatching { infoFile(target).writeText(out) }
        return out
    }

    /** Picks an audio-only stream for listening without downloading (screen off and background friendly). */
    fun streamInfo(url:String,saver:Boolean):Map<String,Any?> {
        // "vwatch:<maxHeight>:<page>" is the watch page / player: a muxed stream up to that height (0 = best up to 720p)
        if(url.startsWith("vwatch:")) {
            val rest=url.removePrefix("vwatch:")
            val height=rest.substringBefore(':').toIntOrNull() ?: 0
            val page=rest.substringAfter(':')
            StreamResolver.videoId(page)?.let { id -> runCatching { return StreamResolver.videoMap(page,id,height) } }
            return videoPreview(page)
        }
        val preview=url.startsWith("vpreview:")
        val pageUrl=url.removePrefix("vpreview:")
        // YouTube: answer from the fast player API first (cached, no Python); yt-dlp stays the fallback.
        StreamResolver.videoId(pageUrl)?.let { id ->
            runCatching { return if(preview) StreamResolver.videoMap(pageUrl,id,480) else StreamResolver.audioMap(pageUrl,id,saver,null) }
        }
        if(preview) return videoPreview(pageUrl)
        ensureInit()
        val raw=freshInfo(url)?.readText() ?: dumpJson(url,false,true)
        var j=JSONObject(raw)
        // A page that turned out to be a list: listen to its first video instead of failing.
        if(j.optJSONArray("formats")==null) j.optJSONArray("entries")?.let { e -> if(e.length()>0) e.optJSONObject(0)?.let { j=it } }
        check(!j.optBoolean("is_live")) { "البث المباشر مش مدعوم في وضع الصوت" }
        val formats=j.optJSONArray("formats") ?: JSONArray()
        val all=(0 until formats.length()).map { formats.getJSONObject(it) }.filter {
            val protocol=it.optString("protocol")
            (protocol=="https" || protocol=="http") && it.optString("url").startsWith("https://") && it.optString("acodec")!="none"
        }
        var audio=all.filter { it.optString("vcodec")=="none" && !it.optString("format_id").contains("drc") }
        if(audio.isNotEmpty()) {
            val language=audio.maxOf { it.optInt("language_preference",-1) }
            audio=audio.filter { it.optInt("language_preference",-1)==language }
        }
        fun rate(f:JSONObject)=f.optDouble("abr",f.optDouble("tbr",128.0)).let { if(it.isNaN() || it<=0) 128.0 else it }
        var videoFallback=false
        val pick=if(audio.isNotEmpty()) {
            if(saver) audio.filter { rate(it)>=44 }.minByOrNull { rate(it) } ?: audio.maxByOrNull { rate(it) }
            else audio.maxByOrNull { rate(it)+(if(it.optString("ext")=="m4a") 40 else 0) }
        } else {
            // Sites without separate audio: take the lightest stream that has sound; video decoding stays off on screen-off.
            videoFallback=true
            all.minByOrNull { it.optDouble("tbr",99999.0) }
        }
        val chosen=pick ?: if(j.optString("url").startsWith("https://")) j else null
        requireNotNull(chosen) { "مفيش مسار صوت مباشر للفيديو ده" }
        val headers=chosen.optJSONObject("http_headers") ?: j.optJSONObject("http_headers")
        return mapOf("page" to url,"stream" to chosen.getString("url"),"title" to j.optString("title"),
            "artist" to j.optString("uploader",j.optString("channel")),"thumbnail" to j.optString("thumbnail"),
            "ua" to (headers?.optString("User-Agent") ?: ""),"referer" to (headers?.optString("Referer") ?: ""),
            "kbps" to rate(chosen).toInt(),"videoFallback" to (videoFallback || pick==null))
    }

    /** A small muxed (picture + sound) stream for the inline preview in search results and the Shorts viewer. */
    private fun videoPreview(url:String, playbackId:String? = null, height:Int = 480, fresh:Boolean = false):Map<String,Any?> {
        ensureInit()
        val raw=(if (fresh) null else freshInfo(url)?.readText()) ?: dumpJson(url,false,true,playbackId=playbackId)
        var j=JSONObject(raw)
        if(j.optJSONArray("formats")==null) j.optJSONArray("entries")?.let { e -> if(e.length()>0) e.optJSONObject(0)?.let { j=it } }
        check(!j.optBoolean("is_live")) { "البث المباشر مش مدعوم في المعاينة" }
        val formats=j.optJSONArray("formats") ?: JSONArray()
        val muxed=(0 until formats.length()).map { formats.getJSONObject(it) }.filter {
            val protocol=it.optString("protocol")
            protocol in setOf("https", "http", "m3u8", "m3u8_native") && it.optString("url").startsWith("https://") &&
                it.optString("vcodec") !in setOf("", "none") && it.optString("acodec") !in setOf("", "none")
        }
        val direct = (0 until formats.length()).map { formats.getJSONObject(it) }.filter {
            it.optString("protocol") in setOf("http", "https") && it.optString("url").startsWith("https://")
        }
        val audio = direct.filter { it.optString("vcodec") == "none" && it.optString("acodec") !in setOf("", "none") }
            .maxByOrNull { it.optDouble("abr", 0.0) }
        val videoOnly = if (audio == null) emptyList() else direct.filter {
            it.optString("acodec") == "none" && it.optString("vcodec") !in setOf("", "none")
        }
        val qualities = (muxed + videoOnly).filter { it.optInt("height") > 0 }
            .groupBy { it.optInt("height") }.toSortedMap(reverseOrder()).map { (h, options) ->
                val combined = options.filter { it in muxed }
                val f = (combined.ifEmpty { options }).maxByOrNull { it.optDouble("tbr", 0.0) }!!
                val hdr = f.optJSONObject("http_headers") ?: j.optJSONObject("http_headers")
                mapOf("height" to h, "muxed" to combined.isNotEmpty(), "url" to f.getString("url"),
                    "audioUrl" to (if (combined.isEmpty()) audio?.optString("url") else null),
                    "ua" to hdr?.optString("User-Agent"), "referer" to hdr?.optString("Referer"))
            }
        val small=muxed.filter { it.optInt("height",0) in 1..(if (height > 0) height else 720) }.maxByOrNull { it.optInt("height",0) }
        val chosen=small ?: muxed.minByOrNull { it.optDouble("tbr",99999.0) }
            ?: if(j.optString("url").startsWith("https://")) j else null
        requireNotNull(chosen) { "مفيش مسار مناسب لمعاينة الفيديو ده" }
        val headers=chosen.optJSONObject("http_headers") ?: j.optJSONObject("http_headers")
        return mapOf("page" to url,"stream" to chosen.getString("url"),"title" to j.optString("title"),
            "ua" to (headers?.optString("User-Agent") ?: ""),"referer" to (headers?.optString("Referer") ?: ""),
            "qualities" to qualities,"width" to chosen.optInt("width",0),"height" to chosen.optInt("height",0),"duration" to j.optInt("duration",0))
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
    private fun safeName(raw:String):String = raw.replace(Regex("[\\\\/:*?\"<>|%\\p{Cntrl}]"), " ").replace(Regex("\\s+")," ").trim().trim('.').take(70)

    private val totalPattern=Regex("""of\s+~?\s*([\d.]+\s?[KMGT]?i?B)""")
    private val speedPattern=Regex("""at\s+([\d.]+\s?[KMGT]?i?B/s)""")

    private fun buildRequest(id:String,row:JSONObject,dir:File,info:File?):YoutubeDLRequest {
        val url=row.getString("url"); val selector=row.getString("selector"); val audio=row.getBoolean("audio")
        val itemIndex=row.optInt("item",0)
        val afmt=row.optString("afmt","mp3").ifEmpty { "mp3" }
        val abr=row.optInt("abr",0)
        val req = if(info!=null) YoutubeDLRequest(emptyList<String>()) else YoutubeDLRequest(url)
        if(info!=null) req.addOption("--load-info-json",info.absolutePath)
        cookieOption(req)
        val rate=PowerRules.rateKb(this,prefs.getInt("rate",0))
        lastRate=rate
        if(rate>0) req.addOption("--limit-rate","${rate}K")
        val subs=if(row.has("subs")) row.optBoolean("subs") else prefs.getBoolean("subs",false)
        if(!audio && subs) {
            req.addOption("--write-subs"); req.addOption("--sub-langs","ar.*,en.*"); req.addOption("--embed-subs")
        }
        val referer=row.optString("referer")
        if(referer.startsWith("http")) {
            // Media captured in the built-in browser: present the same identity and session the page used.
            req.addOption("--referer",referer)
            req.addOption("--user-agent",row.optString("ua").ifEmpty { BROWSER_UA })
            val cookie=runCatching { android.webkit.CookieManager.getInstance().getCookie(url) }.getOrNull()
            if(!cookie.isNullOrBlank()) req.addOption("--add-header","Cookie:$cookie")
        }
        if(itemIndex>0) { req.addOption("--yes-playlist"); req.addOption("--playlist-items",itemIndex.toString()) }
        else req.addOption("--no-playlist")
        req.addOption("--continue")
        req.addOption("--part")
        req.addOption("--no-mtime")
        req.addOption("--newline")
        req.addOption("--force-ipv4")
        req.addOption("--retries", "10")
        req.addOption("--fragment-retries", "10")
        req.addOption("--socket-timeout", "20")
        req.addOption("--buffer-size", "64K")
        req.addOption("-N", if(rate>0) "1" else prefs.getInt("connections",8).toString())
        val host=Uri.parse(url).host ?: ""
        // Ranged requests avoid the per-connection throttling YouTube applies to large single requests.
        if(rate==0 && (host.endsWith("youtube.com") || host=="youtu.be")) req.addOption("--http-chunk-size","10M")
        val custom=safeName(row.optString("name"))
        val suffix=if(itemIndex>0) "_${itemIndex}" else ""
        val template=if(custom.isNotEmpty()) "$custom$suffix.%(ext)s" else if(itemIndex>0) "%(title).60B$suffix.%(ext)s" else "%(title).80B.%(ext)s"
        req.addOption("-o", File(dir, template).absolutePath)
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
        return req
    }

    private fun runEngine(id:String,process:String,req:YoutubeDLRequest) {
        var parts=1; var part=0; var stage="prepare"; var speed=""; var total=""; var last=-1
        YoutubeDL.getInstance().execute(req, process) progressEvent@ { progress, eta, line ->
            if (stopped.contains(id)) throw InterruptedException()
            val before=stage
            if(line.contains("format(s):")) parts=line.substringAfter("format(s):").count { it=='+' }+1
            if(line.startsWith("[download] Destination:")) { part++; stage="download" }
            else if(line.startsWith("[download]") && line.contains("%")) {
                stage="download"
                totalPattern.find(line)?.let { total=it.groupValues[1] }
                speedPattern.find(line)?.let { speed=it.groupValues[1] }
            }
            else if(line.startsWith("[Merger]")) stage="merge"
            else if(line.startsWith("[ExtractAudio]")) stage="convert"
            else if(line.startsWith("[Embed") || line.startsWith("[Metadata]") || line.startsWith("[Thumbnails")) stage="finish"
            val raw=progress.toInt().coerceIn(0, 100)
            // One overall bar: with separate video and audio streams the picture is most of the bytes.
            val pct=when {
                stage=="merge" || stage=="convert" || stage=="finish" -> 99
                stage=="prepare" -> 0
                parts>=2 && part<=1 -> (raw*0.88).toInt()
                parts>=2 -> 88+(raw*0.11).toInt()
                else -> raw.coerceAtMost(99)
            }
            val shown=maxOf(pct,last)
            val now=android.os.SystemClock.elapsedRealtime()
            if(stage==before && (shown==last && now-(progressTime[id] ?: 0L)<1000L || now-(progressTime[id] ?: 0L)<300L)) return@progressEvent
            last=shown
            progressMap[id]=shown
            progressTime[id]=now
            val label=if(stage=="download" && parts>=2) (if(part<=1) "video" else "audio") else stage
            val live=stage=="download"
            emit(mapOf("id" to id, "type" to "progress", "progress" to (shown / 100.0), "eta" to if(live) eta.coerceAtLeast(0L) else 0,
                "stage" to label, "speed" to (if(live) speed else ""), "size" to (if(live) total else "")))
            refreshNotification()
        }
    }

    private fun workspaceDir(id: String) = File(getExternalFilesDir(null) ?: filesDir, "dl/$id")

    private fun reserveSpace(id: String, dir: File, total: Long = -1L, have: Long = 0L) {
        synchronized(diskLock) {
            val other = reservedBytes.filterKeys { it != id }.values.fold(0L) { sum, bytes ->
                if(Long.MAX_VALUE - sum < bytes) Long.MAX_VALUE else sum + bytes
            }
            if(!QueuePolicy.diskCanFit(dir.usableSpace, total, have, other)) {
                throw java.io.IOException("المساحة مش كفاية للتحميل، فضّي مساحة وجرّب تاني")
            }
            if(total > 0L) reservedBytes[id] = total - have.coerceIn(0L, total)
        }
    }

    private fun startDownload(id: String, row: JSONObject) {
        val url=row.getString("url"); val title=row.getString("title")
        val folder=row.optString("group")
        // Snapshot on the main thread: the live row is mutated by progress events.
        val job=JSONObject(row.toString())
        val power = requireNotNull(getSystemService(android.os.PowerManager::class.java))
        val wakeLock = power.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "ibetoo:download")
        val isFile=job.optString("kind")=="file"
        val process=if(isFile) FILE_PROCESS else java.util.UUID.randomUUID().toString()
        processIds[id]=process
        stopped.remove(id)
        active.incrementAndGet()
        workers.execute {
            try {
                wakeLock.acquire(6L * 60 * 60 * 1000)
                val previous=publication(id)
                if(previous!=null) {
                    emit(mapOf("id" to id,"type" to "done","path" to previous))
                    return@execute
                }
                val dir = workspaceDir(id).apply { check(isDirectory || mkdirs()) { "تعذّر فتح مساحة التحميل" } }
                reserveSpace(id, dir)
                if(isFile) { downloadFile(id,job,dir); return@execute }
                ensureInit()
                reading {
                    check(!stopped.contains(id))
                    val cached=if(job.optInt("item",0)==0 && job.optString("referer").isEmpty()) freshInfo(url) else null
                    var finished=false
                    if(cached!=null) {
                        try { runEngine(id,process,buildRequest(id,job,dir,cached)); finished=true }
                        catch(e:Exception) {
                            if(stopped.contains(id)) throw e
                            cached.delete() // expired media links: analyse again below
                        }
                    }
                    if(!finished) {
                        check(!stopped.contains(id))
                        try { runEngine(id,process,buildRequest(id,job,dir,null)) }
                        catch(e:Exception) {
                            val message = describe(e).lowercase()
                            if (stopped.contains(id) || StreamResolver.videoId(url) == null ||
                                listOf("http error 403","http error 410","url has expired").none { it in message }) throw e
                            // Keep this job's .part and fragment state, refresh signed media URLs from the page.
                            infoFile(url).delete()
                            runEngine(id,process,buildRequest(id,job,dir,null))
                        }
                    }
                    Unit
                }
                val out = dir.listFiles()
                    ?.filter { it.isFile && it.extension.lowercase() in MEDIA_EXT }
                    ?.maxByOrNull { it.length() }
                    ?: throw IllegalStateException("لم يتم العثور على الملف الناتج")
                check(!stopped.contains(id))
                val bytes=out.length()
                committing.add(id)
                emitSaving(id)
                val published = publish(out, false,job=id,folder=folder)
                emit(mapOf("id" to id, "type" to "done", "path" to published, "bytes" to bytes))
                Notifier.done(this, title.ifEmpty { out.name })
            } catch (e: Throwable) {
                if (!stopped.contains(id)) {
                    emit(mapOf("id" to id, "type" to "error", "message" to describe(e)))
                }
            } finally {
                if (wakeLock.isHeld) wakeLock.release()
                synchronized(diskLock) { reservedBytes.remove(id) }
                processIds.remove(id,process)
                progressTime.remove(id)
                progressMap.remove(id)
                active.decrementAndGet()
                ui.post {
                    committing.remove(id)
                    running.remove(id)
                    savedProgressAt.remove(id)
                    if(id !in rows) workspaceDir(id).deleteRecursively()
                    pump()
                }
            }
        }
    }

    // ------------------------------------------------------------------ direct file downloads (any file type)

    /** Queues a direct download of any file (pdf, zip, apk...). Returns the id of the new row, or of the identical one already waiting. */
    fun fileDownload(url:String,filename:String?,ua:String?,referer:String?,mime:String?):String {
        require(url.startsWith("http://") || url.startsWith("https://")) { "الرابط لازم يبدأ بـ http أو https" }
        rows.values.firstOrNull { row ->
            row.optString("kind")=="file" && row.optString("url")==url &&
                (row.optString("status") in listOf("queued","running","paused","error") ||
                    row.optString("status")=="done" && hasPublishedFile(row.optString("path")))
        }?.let { existing ->
            val id=existing.getString("id")
            if(existing.optString("status") in listOf("paused","error")) resume(id)
            return id
        }
                var created=fileSeq.updateAndGet { maxOf(it+1,System.currentTimeMillis()*1000) }
        while(rows.containsKey(created.toString())) created=fileSeq.incrementAndGet()
        val id=created.toString()
        val given=FileNames.clean(filename ?: "")
        val title=given.ifEmpty { FileNames.fromUrl(url) }.ifEmpty { "ملف" }
        val row=JSONObject().put("id",id).put("createdAt",created).put("title",title).put("url",url)
            .put("label",FileNames.labelFor(title)).put("selector","file:$id").put("audio",false)
            .put("status","queued").put("progress",0).put("afmt","mp3").put("abr",0).put("item",0)
            .put("kind","file").put("name",given).put("ua",ua ?: "").put("referer",referer ?: "").put("mime",mime ?: "")
        insert(listOf(row.toString()),false)
        return id
    }

    private fun sizeText(bytes:Long):String {
        val mib=bytes/1048576.0
        return if(mib>=1024) "%.2fGiB".format(java.util.Locale.US,mib/1024) else if(mib>=1) "%.1fMiB".format(java.util.Locale.US,mib) else "%.0fKiB".format(java.util.Locale.US,bytes/1024.0)
    }

    private fun hasPublishedFile(path: String): Boolean {
        if(path.isBlank()) return false
        return runCatching {
            val uri = Uri.parse(path)
            if(uri.scheme == "content") contentResolver.openFileDescriptor(uri, "r")?.use { true } == true
            else File(if(uri.scheme == "file") uri.path.orEmpty() else path).isFile
        }.getOrDefault(false)
    }

    private fun downloadFile(id:String,job:JSONObject,dir:File) {
        val part=File(dir,"data.part")
        var lastBytes=-1L; var lastTime=0L; var rate=0.0
        val result=FileSaver.completed(part) ?: FileSaver.download(this,job,part,{ stopped.contains(id) },
            { c -> if(c==null) { fileConns.remove(id) } else { fileConns[id]=c } },
            { existing,total -> reserveSpace(id, dir, total, existing) },
            { name,mime,_ -> emit(mapOf("id" to id,"type" to "meta","title" to name,"label" to FileNames.labelFor(name),"mime" to mime)) },
            { done,total ->
                val now=android.os.SystemClock.elapsedRealtime()
                if(lastBytes>=0 && now>lastTime) {
                    val instant=(done-lastBytes)*1000.0/(now-lastTime)
                    rate=if(rate==0.0) instant else rate*0.7+instant*0.3
                }
                lastBytes=done; lastTime=now
                val pct=if(total>0) (done*100/total).toInt().coerceIn(0,99) else 0
                val eta=if(total>0 && rate>1) ((total-done)/rate).toLong() else 0L
                progressMap[id]=pct
                emit(mapOf("id" to id,"type" to "progress","progress" to (if(total>0) (done.toDouble()/total).coerceAtMost(0.99) else 0.0),"eta" to eta,
                    "stage" to "download","speed" to (if(rate>0) sizeText(rate.toLong())+"/s" else ""),
                    "size" to (if(total>0) sizeText(total) else sizeText(done))))
                refreshNotification()
            })
        check(!stopped.contains(id))
        committing.add(id)
        emitSaving(id)
        val published=publishDownload(part,result.name,result.mime,id)
        val shown=displayName(Uri.parse(published)) ?: result.name
        emit(mapOf("id" to id,"type" to "done","path" to published,"bytes" to result.bytes,"title" to shown,"mime" to result.mime))
        Notifier.done(this,shown)
    }

    private fun emitSaving(id: String) {
        emit(mapOf("id" to id, "type" to "progress", "progress" to 0.99, "eta" to 0,
            "stage" to "saving", "speed" to "", "size" to ""))
    }

    private fun displayName(uri:Uri):String? = runCatching {
        contentResolver.query(uri,arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),null,null,null)?.use { c -> if(c.moveToFirst()) c.getString(0) else null }
    }.getOrNull()

    private fun moveIntoPendingMedia(file: File, uri: Uri, job: String?): Boolean =
        job != null && Build.VERSION.SDK_INT >= 30 && runCatching {
            val path = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)
                ?.use { cursor -> if(cursor.moveToFirst()) cursor.getString(0) else null }
            require(!path.isNullOrBlank())
            java.nio.file.Files.move(file.toPath(), File(path).toPath(),
                java.nio.file.StandardCopyOption.ATOMIC_MOVE, java.nio.file.StandardCopyOption.REPLACE_EXISTING)
        }.isSuccess

    /** Copies a finished download into public Downloads/ibetoo (or the folder chosen in settings). Returns the uri. */
    fun publishDownload(file:File,name:String,mime:String,job:String?):String {
        val tree=prefs.getString("tree",null)
        if(tree!=null || Build.VERSION.SDK_INT<29) {
            check(tree!=null) { "اختار مجلد التحميل من الإعدادات الأول" }
            val root=Uri.parse(tree)
            val parent=DocumentsContract.buildDocumentUriUsingTree(root,DocumentsContract.getTreeDocumentId(root))
            val uri=requireNotNull(DocumentsContract.createDocument(contentResolver,parent,mime,name))
            try { recordTarget(job,uri,file); requireNotNull(contentResolver.openOutputStream(uri)).use { out -> file.inputStream().use { it.copyTo(out) } }; copied(job) }
            catch(e:Throwable){ DocumentsContract.deleteDocument(contentResolver,uri); if(job!=null) db.delete("publications","id=?",arrayOf(job)); throw e }
            return uri.toString()
        }
        val values=ContentValues().apply {
            put(MediaStore.MediaColumns.IS_PENDING,1)
            put(MediaStore.MediaColumns.DISPLAY_NAME,name)
            put(MediaStore.MediaColumns.MIME_TYPE,mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/ibetoo")
        }
        val uri=contentResolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),values) ?: error("تعذر إنشاء الملف في التنزيلات")
        try {
            recordTarget(job,uri,file)
            if(!moveIntoPendingMedia(file, uri, job)) {
                if(job != null) reserveSpace(job, file.parentFile ?: filesDir, file.length())
                requireNotNull(contentResolver.openOutputStream(uri)).use { out -> file.inputStream().use { it.copyTo(out) } }
            }
            copied(job)
            check(contentResolver.update(uri,ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)==1)
        } catch(e:Throwable) {
            if(file.exists() || job==null) {
                contentResolver.delete(uri,null,null)
                if(job!=null) db.delete("publications","id=?",arrayOf(job))
            }
            throw e
        }
        return uri.toString()
    }

    /**
     * A file the page built itself (blob: / data: addresses) arrives in base64 chunks: append=false starts a new one,
     * done=true saves it to Downloads and adds a finished row. Returns that row's id on the last chunk, null before.
     */
    fun saveBytes(name:String,mime:String,base64:String,append:Boolean,done:Boolean,key:String=""):String? {
        val safe=FileNames.clean(name).ifEmpty { "download" }
        val dir=File(cacheDir,"blobs").apply { mkdirs() }
        val tmp=File(dir,Integer.toHexString(safe.hashCode())+(if(key.isEmpty()) "" else "-"+key)+".part")
        if(!append) tmp.delete()
        if(base64.isNotEmpty()) {
            val bytes=android.util.Base64.decode(base64,android.util.Base64.DEFAULT)
            check(tmp.length()+bytes.size<=1_500_000_000L) { "الملف كبير جدًا" }
            java.io.FileOutputStream(tmp,true).use { it.write(bytes) }
        }
        if(!done) return null
        try {
            check(tmp.length()>0) { "الملف فاضي" }
            val clean=mime.substringBefore(';').trim().lowercase()
            val finalName=FileNames.ensureExt(safe,clean)
            val finalMime=if(clean.isEmpty() || clean=="application/octet-stream") FileNames.mimeFor(finalName) else clean
            val bytes=tmp.length()
            val uri=publishDownload(tmp,finalName,finalMime,null)
            val shown=displayName(Uri.parse(uri)) ?: finalName
            val created=fileSeq.updateAndGet { maxOf(it+1,System.currentTimeMillis()*1000) }
            val id=created.toString()
            val row=JSONObject().put("id",id).put("createdAt",created).put("title",shown).put("url","blob:$id")
                .put("label",FileNames.labelFor(shown)).put("selector","file:$id").put("audio",false)
                .put("status","done").put("progress",1).put("afmt","mp3").put("abr",0).put("item",0)
                .put("kind","file").put("path",uri).put("bytes",bytes).put("mime",finalMime)
            MainThread.call { insert(listOf(row.toString()),false) }
            Notifier.done(this,shown)
            return id
        } finally { tmp.delete() }
    }

    /** Saves a picture picked in the built-in browser straight to the gallery. */
    fun saveImage(address:String,referer:String):String {
        var url=java.net.URL(address)
        var conn:java.net.HttpURLConnection
        var redirects=0
        while(true) {
            require(url.protocol=="https") { "الصورة لازم تكون من رابط آمن (https)" }
            conn=(url.openConnection() as java.net.HttpURLConnection).apply {
                connectTimeout=15000; readTimeout=30000; instanceFollowRedirects=false
                setRequestProperty("User-Agent",BROWSER_UA)
                if(referer.startsWith("http")) setRequestProperty("Referer",referer)
                runCatching { android.webkit.CookieManager.getInstance().getCookie(url.toString()) }.getOrNull()?.let { setRequestProperty("Cookie",it) }
            }
            if(conn.responseCode !in 300..399) break
            val next=requireNotNull(conn.getHeaderField("Location"))
            conn.disconnect()
            check(++redirects<=5) { "تحويلات كتير" }
            url=java.net.URL(url,next)
        }
        val dir=File(cacheDir,"images").apply { mkdirs() }
        var tmp:File?=null
        try {
            check(conn.responseCode==200) { "HTTP "+conn.responseCode }
            val mime=(conn.contentType ?: "").substringBefore(';').trim().lowercase()
            val ext=mapOf("image/jpeg" to "jpg","image/png" to "png","image/webp" to "webp","image/gif" to "gif")[mime]
                ?: throw IllegalStateException("الرابط ده مش صورة مدعومة")
            val file=File(dir,"ibetoo_${System.currentTimeMillis()}_${(address.hashCode() and 0xffff)}.$ext")
            tmp=file
            conn.inputStream.use { input -> file.outputStream().use { out ->
                val buf=ByteArray(65536); var total=0L
                while(true) { val n=input.read(buf); if(n<0) break; total+=n; check(total<=40L*1024*1024) { "الصورة أكبر من اللازم" }; out.write(buf,0,n) }
            } }
            return publish(file,false)
        } finally { tmp?.delete(); conn.disconnect() }
    }

    /** Copies a finished file into the public Music/Movies folder (visible in gallery/music apps). */
    fun publish(file: File, removeParentDir: Boolean, vault:Boolean=false, job:String?=null, folder:String=""): String {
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
                (if (isAudio) Environment.DIRECTORY_MUSIC else if (isImage) Environment.DIRECTORY_PICTURES else Environment.DIRECTORY_MOVIES) + "/ibetoo" +
                    safeName(folder).let { if(it.isEmpty()) "" else "/$it" }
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
            if(!moveIntoPendingMedia(file, uri, job)) {
                if(job != null) reserveSpace(job, file.parentFile ?: filesDir, file.length())
                requireNotNull(contentResolver.openOutputStream(uri)).use { out -> copyMedia(file,vault,out) }
            }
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
    private fun runsText(o:JSONObject?):String {
        if(o==null) return ""
        o.optString("simpleText").takeIf { it.isNotEmpty() }?.let { return it }
        o.optString("content").takeIf { it.isNotEmpty() }?.let { return it }
        val runs=o.optJSONArray("runs") ?: return ""
        return (0 until runs.length()).joinToString("") { runs.optJSONObject(it)?.optString("text") ?: "" }
    }

    private fun searchThumb(arr:JSONArray?):String {
        val u=arr?.optJSONObject(arr.length()-1)?.optString("url") ?: return ""
        return if(u.startsWith("//")) "https:$u" else u
    }

    /** Reads one result section: videos, playlists and shorts shelves. */
    private fun searchEntries(items:JSONArray,out:JSONArray) {
        for(k in 0 until items.length()) {
            val node=items.optJSONObject(k) ?: continue
            val v=node.optJSONObject("videoRenderer")
            if(v!=null) {
                val id=v.optString("videoId")
                if(id.isEmpty()) continue
                val owner=v.optJSONObject("ownerText")?.optJSONArray("runs")?.optJSONObject(0)?.optString("text") ?: ""
                val len=v.optJSONObject("lengthText")?.optString("simpleText")
                val short=v.optJSONObject("navigationEndpoint")?.has("reelWatchEndpoint")==true
                out.put(JSONObject().put("id",id).put("title",runsText(v.optJSONObject("title"))).put("uploader",owner)
                    .put("duration",parseLength(len)).put("kind",if(short) "short" else "video")
                    .put("thumbnail","https://i.ytimg.com/vi/$id/mqdefault.jpg"))
                continue
            }
            val p=node.optJSONObject("playlistRenderer")
            if(p!=null) {
                val id=p.optString("playlistId")
                if(id.isEmpty()) continue
                val owner=runsText(p.optJSONObject("shortBylineText"))
                val thumbs=p.optJSONArray("thumbnails")?.optJSONObject(0)?.optJSONArray("thumbnails")
                val first=p.optJSONObject("navigationEndpoint")?.optJSONObject("watchEndpoint")?.optString("videoId") ?: ""
                out.put(JSONObject().put("id",id).put("title",runsText(p.optJSONObject("title"))).put("uploader",owner)
                    .put("kind","playlist").put("count",p.optString("videoCount")).put("first",first)
                    .put("webpage_url","https://www.youtube.com/playlist?list=$id")
                    .put("thumbnail",searchThumb(thumbs)))
                continue
            }
            val shelf=node.optJSONObject("reelShelfRenderer")?.optJSONArray("items") ?: continue
            for(r in 0 until shelf.length()) {
                val entry=shelf.optJSONObject(r) ?: continue
                val reel=entry.optJSONObject("reelItemRenderer")
                val lockup=entry.optJSONObject("shortsLockupViewModel")
                val id:String; val title:String
                if(reel!=null) { id=reel.optString("videoId"); title=runsText(reel.optJSONObject("headline")) }
                else if(lockup!=null) {
                    id=lockup.optJSONObject("onTap")?.optJSONObject("innertubeCommand")?.optJSONObject("reelWatchEndpoint")?.optString("videoId") ?: ""
                    title=runsText(lockup.optJSONObject("overlayMetadata")?.optJSONObject("primaryText"))
                } else continue
                if(id.isEmpty()) continue
                out.put(JSONObject().put("id",id).put("title",title).put("uploader","").put("kind","short")
                    .put("webpage_url","https://www.youtube.com/shorts/$id")
                    .put("thumbnail","https://i.ytimg.com/vi/$id/mqdefault.jpg"))
            }
        }
    }

    internal fun fastSearch(query:String, search: SearchJob? = null):String {
        val client=JSONObject().put("clientName","WEB").put("clientVersion","2.20250101.01.00").put("hl","ar").put("gl","EG")
        val body=JSONObject().put("query",query).put("context",JSONObject().put("client",client))
        val reply=Net.postJson("https://www.youtube.com/youtubei/v1/search?prettyPrint=false",body.toString(),mapOf(
            "User-Agent" to "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36",
            "Accept-Language" to "ar,en;q=0.8","Origin" to "https://www.youtube.com"),9000,search)
        check(reply.code==200) { "HTTP "+reply.code }
        run {
            val root=JSONObject(reply.body)
            val sections=root.getJSONObject("contents").getJSONObject("twoColumnSearchResultsRenderer")
                .getJSONObject("primaryContents").getJSONObject("sectionListRenderer").getJSONArray("contents")
            val out=JSONArray()
            for(i in 0 until sections.length()) {
                val items=sections.getJSONObject(i).optJSONObject("itemSectionRenderer")?.optJSONArray("contents") ?: continue
                searchEntries(items,out)
            }
            check(out.length()>0) { "empty" }
            return out.toString()
        }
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
