package com.vidora.vidora

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import kotlin.system.exitProcess

private const val EXTRA_REPORT="report"

private fun header(ctx:Context):String {
    val version=runCatching { ctx.packageManager.getPackageInfo(ctx.packageName,0).let { "${it.versionName} (${it.longVersionCode})" } }.getOrDefault("?")
    return "ibetoo $version\n${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})\n${Build.SUPPORTED_ABIS.joinToString()}\n\n"
}

private fun showReport(ctx:Context,report:String) {
    ctx.startActivity(Intent(ctx,CrashActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        .putExtra(EXTRA_REPORT,report.take(16000)))
}

/**
 * Installed before any screen or service starts. When the app crashes, the real error is shown
 * (from a separate process) instead of only Android's "this app has a bug" dialog.
 */
class CrashInstaller:ContentProvider() {
    override fun onCreate():Boolean {
        val app=context?.applicationContext ?: return true
        val previous=Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread,error ->
            val shown=runCatching { showReport(app,header(app)+"Thread: ${thread.name}\n"+error.stackTraceToString()) }.isSuccess
            if(shown) { Process.killProcess(Process.myPid()); exitProcess(10) }
            else previous?.uncaughtException(thread,error)
        }
        runCatching { reportNativeCrash(app) }
        return true
    }

    /** Crashes in native code skip the handler above; Android 11+ keeps a record we can show on the next start. */
    private fun reportNativeCrash(app:Context) {
        if(Build.VERSION.SDK_INT<30) return
        val manager=app.getSystemService(ActivityManager::class.java) ?: return
        val last=manager.getHistoricalProcessExitReasons(app.packageName,0,5).firstOrNull { it.processName==app.packageName } ?: return
        if(last.reason!=ApplicationExitInfo.REASON_CRASH_NATIVE) return
        val prefs=app.getSharedPreferences("crash",Context.MODE_PRIVATE)
        if(prefs.getLong("seen",0L)==last.timestamp) return
        prefs.edit().putLong("seen",last.timestamp).commit()
        showReport(app,header(app)+"Native crash\nstatus=${last.status}\n${last.description ?: ""}")
    }

    override fun query(uri:Uri,projection:Array<out String>?,selection:String?,selectionArgs:Array<out String>?,sortOrder:String?):Cursor? = null
    override fun getType(uri:Uri):String? = null
    override fun insert(uri:Uri,values:ContentValues?):Uri? = null
    override fun delete(uri:Uri,selection:String?,selectionArgs:Array<out String>?):Int = 0
    override fun update(uri:Uri,values:ContentValues?,selection:String?,selectionArgs:Array<out String>?):Int = 0
}

class CrashActivity:Activity() {
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        val report=intent.getStringExtra(EXTRA_REPORT) ?: ""
        val pad=(16*resources.displayMetrics.density).toInt()
        val root=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL; setPadding(pad,pad*3,pad,pad) }
        root.addView(TextView(this).apply { text="التطبيق قفل بسبب خطأ.\nانسخ التفاصيل وابعتها للمطور."; textSize=18f })
        root.addView(Button(this).apply {
            text="نسخ الخطأ"
            setOnClickListener {
                getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("ibetoo",report))
                Toast.makeText(this@CrashActivity,"اتنسخ",Toast.LENGTH_SHORT).show()
            }
        })
        root.addView(Button(this).apply {
            text="مشاركة"
            setOnClickListener {
                startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,report),null))
            }
        })
        val body=TextView(this).apply { text=report; textSize=11f; setTextIsSelectable(true); textDirection=android.view.View.TEXT_DIRECTION_LTR }
        root.addView(ScrollView(this).apply { addView(body) },LinearLayout.LayoutParams(-1,0,1f))
        setContentView(root)
    }
}
