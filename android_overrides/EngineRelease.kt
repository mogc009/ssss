package com.vidora.vidora

import android.content.Context
import android.system.Os
import com.yausername.youtubedl_android.YoutubeDL
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/** Stages an official stable release, proves it can run using this APK's Python, then swaps atomically. */
internal class EngineRelease(private val context: Context) {
    private val base = File(context.noBackupFilesDir, YoutubeDL.baseName)
    private val executable = File(File(base, YoutubeDL.ytdlpDirName), "yt-dlp")
    private val versions = Regex("""[0-9]{4}\.[0-9]{2}\.[0-9]{2}(?:\.[0-9]+)?""")
    private val prefs = context.getSharedPreferences("vidora", Context.MODE_PRIVATE)
    @Volatile private var cachedVersion: Pair<Long, String>? = null
    private val client = Net.client.newBuilder().callTimeout(30, TimeUnit.SECONDS).build()

    fun activeVersion(): String? {
        if (!executable.isFile) return null
        val stamp = executable.lastModified()
        return cachedVersion?.takeIf { it.first == stamp }?.second ?: runCatching {
            probe(executable).also { cachedVersion = stamp to it }
        }.getOrNull()
    }

    fun status() = mapOf(
        "version" to activeVersion(),
        "lastUpdate" to prefs.getLong("last_update", 0L),
    )

    fun update(install: (() -> Unit) -> Unit): String {
        val request = Request.Builder().url("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")
            .header("Accept", "application/vnd.github+json").build()
        val release = client.newCall(request).execute().use { response ->
            check(response.isSuccessful) { "HTTP error ${response.code}" }
            JSONObject(response.body?.string() ?: error("release unavailable"))
        }
        val version = release.getString("tag_name")
        check(versions.matches(version)) { "release version unavailable" }
        val before = activeVersion()
        if (before != null && compareVersions(version, before) <= 0) return "ALREADY_UP_TO_DATE"
        val assets = release.getJSONArray("assets")
        val asset = (0 until assets.length()).asSequence().map { assets.getJSONObject(it) }
            .firstOrNull { it.optString("name") == "yt-dlp" } ?: error("release asset unavailable")
        val official = "https://github.com/yt-dlp/yt-dlp/releases/download/$version/yt-dlp"
        check(asset.optString("browser_download_url") == official) { "release address not verified" }
        val digest = asset.optString("digest").removePrefix("sha256:")
        check(digest.matches(Regex("[a-fA-F0-9]{64}"))) { "release verification data unavailable" }
        val expected = asset.optLong("size", -1L)
        check(expected in 1L..25_000_000L) { "release size invalid" }
        check(executable.parentFile!!.usableSpace >= expected + 8_388_608L) { "not enough space" }
        val candidate = File.createTempFile("engine-candidate-", ".pyz", executable.parentFile)
        try {
            val md = MessageDigest.getInstance("SHA-256")
            var total = 0L
            client.newCall(Request.Builder().url(official).build()).execute().use { response ->
                check(response.isSuccessful && response.request.url.isHttps) { "HTTP error ${response.code}" }
                response.body!!.byteStream().use { input ->
                    candidate.outputStream().use { output ->
                        val block = ByteArray(64 * 1024)
                        while (true) {
                            val n = input.read(block)
                            if (n < 0) break
                            total += n
                            check(total <= expected) { "release size invalid" }
                            md.update(block, 0, n)
                            output.write(block, 0, n)
                        }
                        output.fd.sync()
                    }
                }
            }
            val actual = md.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
            check(total == expected && actual.equals(digest, ignoreCase = true)) { "release checksum mismatch" }
            check(probe(candidate) == version) { "engine self-check failed" }
            install {
                Os.rename(candidate.path, executable.path)
                cachedVersion = executable.lastModified() to version
                prefs.edit().putLong("last_update", System.currentTimeMillis()).apply()
            }
            return "DONE"
        } finally {
            candidate.delete()
        }
    }

    private fun compareVersions(a: String, b: String): Int {
        val lhs = a.split('.').map(String::toInt)
        val rhs = b.split('.').map(String::toInt)
        for (i in 0 until 4) {
            val diff = lhs.getOrElse(i) { 0 }.compareTo(rhs.getOrElse(i) { 0 })
            if (diff != 0) return diff
        }
        return 0
    }

    private fun probe(script: File): String {
        val native = File(context.applicationInfo.nativeLibraryDir)
        val packages = File(base, "packages")
        val pythonHome = File(packages, "python/usr")
        val output = File.createTempFile("engine-probe-", ".txt", context.cacheDir)
        var process: Process? = null
        try {
            val command = ProcessBuilder(File(native, "libpython.so").path, script.path, "--ignore-config", "--version")
                .redirectErrorStream(true).redirectOutput(output)
            with(command.environment()) {
                this["LD_LIBRARY_PATH"] = listOf("python", "ffmpeg", "aria2c")
                    .joinToString(":") { File(packages, "$it/usr/lib").path }
                this["SSL_CERT_FILE"] = File(pythonHome, "etc/tls/cert.pem").path
                this["PATH"] = "${System.getenv("PATH").orEmpty()}:${native.path}"
                this["PYTHONHOME"] = pythonHome.path
                this["HOME"] = pythonHome.path
                this["TMPDIR"] = context.cacheDir.path
            }
            val started = command.start()
            process = started
            check(started.waitFor(10L, TimeUnit.SECONDS) && started.exitValue() == 0) { "engine self-check failed" }
            check(output.length() < 4096L) { "engine self-check failed" }
            return output.readLines().lastOrNull { versions.matches(it.trim()) }?.trim()
                ?: error("engine self-check failed")
        } finally {
            process?.destroyForcibly()
            output.delete()
        }
    }
}
