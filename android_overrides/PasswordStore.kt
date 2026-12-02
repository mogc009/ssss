package com.vidora.vidora

import android.app.Activity
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Saved website logins. The whole list is one AES-256-GCM blob in a private file; the key lives in the Android
 * Keystore and never leaves it. Channel 'ibetoo/passwords': save{host,user,pass}, find{host}, list, delete{host,user}, clear.
 * find and list accept requireAuth=true to ask for the fingerprint / screen lock first.
 */
object PasswordStore {
    private const val ALIAS = "ibetoo_passwords_v1"
    private const val FILE = "passwords.enc"
    private val io = Executors.newSingleThreadExecutor()
    private val lock = Any()

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "ibetoo/passwords").setMethodCallHandler { call, result ->
            val proceed = {
                io.execute {
                    try {
                        val value: Any? = handle(activity.applicationContext, call)
                        MainThread.post { result.success(value) }
                    } catch (e: Throwable) {
                        MainThread.post { result.error("PASSWORDS", e.message ?: e.javaClass.simpleName, null) }
                    }
                }
            }
            val needAuth = call.argument<Boolean>("requireAuth") == true && (call.method == "find" || call.method == "list")
            if (needAuth) authenticate(activity) { ok -> if (ok) proceed() else result.error("AUTH", "تعذر التحقق من هويتك", null) } else proceed()
        }
    }

    private fun authenticate(activity: Activity, done: (Boolean) -> Unit) {
        val once = AtomicBoolean(false)
        fun finish(ok: Boolean) { if (once.compareAndSet(false, true)) done(ok) }
        try {
            val prompt = android.hardware.biometrics.BiometricPrompt.Builder(activity)
                .setTitle("تأكيد الهوية لعرض كلمات المرور")
                .setNegativeButton("إلغاء", activity.mainExecutor) { _, _ -> finish(false) }
                .build()
            prompt.authenticate(android.os.CancellationSignal(), activity.mainExecutor, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) { finish(true) }
                override fun onAuthenticationError(code: Int, msg: CharSequence?) { if (code != 13) finish(false) }
            })
        } catch (e: Throwable) {
            finish(false)
        }
    }

    private fun canon(host: String): String {
        var h = host.trim().lowercase()
        if (h.contains("://")) h = runCatching { java.net.URI(h).host }.getOrNull() ?: h.substringAfter("://").substringBefore('/')
        return h.substringBefore('/').substringBefore(':').removePrefix("www.")
    }

    private fun sameSite(stored: String, asked: String) = stored == asked || asked.endsWith(".$stored") || stored.endsWith(".$asked")

    private fun handle(ctx: Context, call: MethodCall): Any? = synchronized(lock) {
        when (call.method) {
            "save" -> {
                val host = canon(call.argument<String>("host") ?: "")
                val user = call.argument<String>("user") ?: ""
                val pass = call.argument<String>("pass") ?: ""
                require(host.isNotEmpty() && pass.isNotEmpty()) { "بيانات ناقصة" }
                val all = load(ctx)
                val kept = JSONArray()
                for (i in 0 until all.length()) {
                    val o = all.getJSONObject(i)
                    if (!(o.getString("host") == host && o.getString("user") == user)) kept.put(o)
                }
                kept.put(JSONObject().put("host", host).put("user", user).put("pass", pass))
                store(ctx, kept)
                true
            }
            "find" -> {
                val host = canon(call.argument<String>("host") ?: "")
                val all = load(ctx)
                val out = ArrayList<Map<String, String>>()
                for (i in 0 until all.length()) {
                    val o = all.getJSONObject(i)
                    if (sameSite(o.getString("host"), host)) out.add(mapOf("host" to o.getString("host"), "user" to o.getString("user"), "pass" to o.getString("pass")))
                }
                out.sortedByDescending { it["host"] == host }
            }
            "list" -> {
                val all = load(ctx)
                (0 until all.length()).map { all.getJSONObject(it) }
                    .map { mapOf("host" to it.getString("host"), "user" to it.getString("user")) }
                    .sortedBy { it["host"] }
            }
            "delete" -> {
                val host = canon(call.argument<String>("host") ?: "")
                val user = call.argument<String>("user") ?: ""
                val all = load(ctx)
                val kept = JSONArray()
                for (i in 0 until all.length()) {
                    val o = all.getJSONObject(i)
                    if (!(o.getString("host") == host && o.getString("user") == user)) kept.put(o)
                }
                store(ctx, kept)
                true
            }
            "clear" -> { File(ctx.filesDir, FILE).delete(); true }
            else -> throw IllegalArgumentException("طلب غير معروف")
        }
    }

    // ---- Kotlin API (used by the Gecko autocomplete storage delegate); call from a worker thread ----------------
    class Login(val host: String, val user: String, val pass: String)

    fun savePassword(ctx: Context, host: String, user: String, pass: String): Boolean =
        handle(ctx.applicationContext, MethodCall("save", mapOf("host" to host, "user" to user, "pass" to pass))) == true

    @Suppress("UNCHECKED_CAST")
    fun findPasswords(ctx: Context, host: String): List<Login> =
        (handle(ctx.applicationContext, MethodCall("find", mapOf("host" to host))) as List<Map<String, String>>).map { Login(it["host"]!!, it["user"]!!, it["pass"]!!) }

    fun allPasswords(ctx: Context): List<Login> = synchronized(lock) {
        val all = load(ctx.applicationContext)
        (0 until all.length()).map { all.getJSONObject(it) }.map { Login(it.getString("host"), it.getString("user"), it.getString("pass")) }
    }

    fun deletePassword(ctx: Context, host: String, user: String): Boolean =
        handle(ctx.applicationContext, MethodCall("delete", mapOf("host" to host, "user" to user))) == true

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return gen.generateKey()
    }

    private fun load(ctx: Context): JSONArray {
        val file = File(ctx.filesDir, FILE)
        if (!file.isFile) return JSONArray()
        return try {
            val raw = file.readBytes()
            require(raw.size > 13)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, 12))
            JSONArray(String(cipher.doFinal(raw, 12, raw.size - 12), Charsets.UTF_8))
        } catch (e: Throwable) {
            JSONArray()
        }
    }

    private fun store(ctx: Context, items: JSONArray) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(items.toString().toByteArray(Charsets.UTF_8))
        val tmp = File(ctx.filesDir, "$FILE.tmp")
        tmp.writeBytes(cipher.iv + encrypted)
        check(tmp.renameTo(File(ctx.filesDir, FILE))) { "تعذر حفظ كلمة المرور" }
    }
}
