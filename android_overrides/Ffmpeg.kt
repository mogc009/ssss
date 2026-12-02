package com.vidora.vidora

import android.content.Context
import java.io.File

/**
 * Runs the ffmpeg that ships with youtubedl-android.
 * The executable lives in the app's native library folder, but its shared libraries (libavdevice.so.61, libavcodec ...)
 * are unzipped by FFmpeg.init() into the youtubedl-android package folder, so they must be added to LD_LIBRARY_PATH.
 * Starting the binary without that path fails with "CANNOT LINK EXECUTABLE ... libavdevice.so.61 not found".
 */
object Ffmpeg {
    class Tool(val exe: File, val libPath: String)
    class Outcome(val code: Int, val log: String) { val ok get() = code == 0 }

    @Volatile private var cached: Tool? = null

    fun tool(ctx: Context): Tool {
        cached?.let { if (it.exe.exists()) return it }
        // makes sure youtubedl-android has unpacked python + ffmpeg
        runCatching { DownloadRuntime.get(ctx).ensureInit() }
        val native = File(ctx.applicationInfo.nativeLibraryDir)
        val root = File(ctx.noBackupFilesDir, "youtubedl-android")
        var exe: File? = File(native, "libffmpeg.so").takeIf { it.isFile }
        if (exe == null && root.exists()) {
            exe = root.walkTopDown().maxDepth(8).firstOrNull { it.isFile && (it.name == "ffmpeg" || it.name == "libffmpeg.so") }
        }
        val binary = exe ?: error("أداة ffmpeg مش موجودة على جهازك")
        runCatching { if (!binary.canExecute()) binary.setExecutable(true) }
        val dirs = LinkedHashSet<String>()
        if (root.exists()) {
            root.walkTopDown().maxDepth(8).filter { it.isFile && it.name.startsWith("lib") && it.name.contains(".so") }
                .mapNotNull { it.parentFile }.filter { it.path != native.path }.forEach { dirs.add(it.path) }
        }
        binary.parentFile?.let { dirs.add(it.path) }
        dirs.add(native.path)
        return Tool(binary, dirs.joinToString(":")).also { cached = it }
    }

    fun forget() { cached = null }

    fun start(ctx: Context, args: List<String>): Process {
        val t = tool(ctx)
        val pb = ProcessBuilder(listOf(t.exe.path) + args).redirectErrorStream(true)
        pb.environment()["LD_LIBRARY_PATH"] = t.libPath + (System.getenv("LD_LIBRARY_PATH")?.let { ":$it" } ?: "")
        pb.environment()["TMPDIR"] = ctx.cacheDir.path
        return pb.start()
    }

    /** Runs to completion; [onLine] sees every output line, [onStart] the process (to cancel it). */
    fun run(ctx: Context, args: List<String>, onStart: (Process) -> Unit = {}, onLine: (String) -> Unit = {}): Outcome {
        val p = start(ctx, args)
        onStart(p)
        val tail = ArrayDeque<String>()
        p.inputStream.bufferedReader().useLines { lines ->
            for (line in lines) {
                onLine(line)
                if (!isProgress(line)) { tail.addLast(line); if (tail.size > 12) tail.removeFirst() }
            }
        }
        return Outcome(p.waitFor(), tail.joinToString("\n"))
    }

    private val PROGRESS = Regex("^(frame|fps|stream_\\d+_\\d+_q|bitrate|total_size|out_time_us|out_time_ms|out_time|dup_frames|drop_frames|speed|progress)=.*")
    private fun isProgress(line: String) = PROGRESS.matches(line.trim())

    /** A plain-Arabic reason for the usual failures, followed by the end of ffmpeg's own output. */
    fun explain(log: String): String {
        val l = log.lowercase()
        val reason = when {
            "cannot link executable" in l || "not found" in l && "library" in l -> "مكتبات أداة ffmpeg ناقصة على الجهاز"
            "unknown encoder" in l || "encoder not found" in l -> "الجهاز مفيهوش مرمّز للصيغة دي"
            "invalid data found" in l || "moov atom not found" in l -> "الملف تالف أو مش مكتمل"
            "no such file" in l -> "الملف الأصلي مش موجود"
            "permission denied" in l -> "مفيش صلاحية للوصول للملف"
            "no space left" in l -> "مفيش مساحة كفاية على الجهاز"
            "does not contain any stream" in l || "stream map" in l -> "الملف مفيهوش المسار المطلوب (صوت/فيديو)"
            else -> ""
        }
        val tail = log.lines().filter { it.isNotBlank() }.takeLast(3).joinToString(" | ").takeLast(260)
        return when {
            reason.isNotEmpty() && tail.isNotEmpty() -> "$reason\n$tail"
            reason.isNotEmpty() -> reason
            tail.isNotEmpty() -> tail
            else -> "أداة ffmpeg فشلت بدون رسالة"
        }
    }

    /** Copies a content/file uri into the cache so ffmpeg can read a plain path. Returns (file, isTemp). */
    fun localInput(ctx: Context, uri: String, dir: File): Pair<File, Boolean> {
        if (uri.startsWith("content://")) {
            val f = File(dir, "src-${System.nanoTime()}")
            requireNotNull(ctx.contentResolver.openInputStream(android.net.Uri.parse(uri))) { "تعذر فتح الملف" }
                .use { i -> f.outputStream().use { i.copyTo(it, 1 shl 16) } }
            return f to true
        }
        if (uri.startsWith("file://")) return File(android.net.Uri.parse(uri).path ?: uri.removePrefix("file://")) to false
        return File(uri) to false
    }
}
