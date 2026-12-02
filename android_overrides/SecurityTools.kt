package com.vidora.vidora

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** App lock helpers: biometric prompt, hiding the app from screenshots / recents, sending the app to the background. */
object SecurityTools {
    private const val SECURE_KEY = "flutter.secure_screen"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "ibetoo/security").setMethodCallHandler { call, result ->
            when (call.method) {
                "biometricAvailable" -> result.success(biometricAvailable(activity))
                "biometricAuth" -> authenticate(
                    activity,
                    call.argument<String>("title") ?: "فتح ibetoo",
                    call.argument<String>("subtitle") ?: "",
                    call.argument<String>("cancel") ?: "استخدم الرقم السري",
                    result,
                )
                "setSecure" -> {
                    val on = call.argument<Boolean>("on") == true
                    activity.runOnUiThread { applySecure(activity, on) }
                    result.success(null)
                }
                "moveToBack" -> {
                    activity.moveTaskToBack(true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Applied before the first frame, from the same preference Dart writes, so recents never leak the screen. */
    fun applySavedSecure(activity: Activity) {
        val on = activity.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getBoolean(SECURE_KEY, false)
        applySecure(activity, on)
    }

    private fun applySecure(activity: Activity, on: Boolean) {
        if (on) activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    private fun biometricAvailable(activity: Activity): Boolean {
        return try {
            when {
                Build.VERSION.SDK_INT >= 30 -> {
                    val m = activity.getSystemService(BiometricManager::class.java)
                    m != null && m.canAuthenticate(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_WEAK) ==
                        BiometricManager.BIOMETRIC_SUCCESS
                }
                Build.VERSION.SDK_INT >= 29 -> {
                    val m = activity.getSystemService(BiometricManager::class.java)
                    m != null && m.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
                }
                else -> {
                    val keyguard = activity.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    activity.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT) && keyguard?.isDeviceSecure == true
                }
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun authenticate(activity: Activity, title: String, subtitle: String, cancel: String, result: MethodChannel.Result) {
        var done = false
        fun finish(ok: Boolean) {
            if (done) return
            done = true
            result.success(ok)
        }
        try {
            val executor = activity.mainExecutor
            val prompt = BiometricPrompt.Builder(activity)
                .setTitle(title)
                .apply { if (subtitle.isNotEmpty()) setSubtitle(subtitle) }
                .setNegativeButton(cancel, executor) { _, _ -> finish(false) }
                .build()
            prompt.authenticate(CancellationSignal(), executor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult?) = finish(true)
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = finish(false)
            })
        } catch (_: Throwable) {
            finish(false)
        }
    }
}
