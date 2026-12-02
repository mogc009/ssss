package com.vidora.vidora

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder

/** Foreground service: keeps downloads alive when the app is in the background. */
class DownloadService : Service() {
    private val runtime by lazy { DownloadRuntime.get(this) }
    private val cm by lazy { requireNotNull(getSystemService(android.net.ConnectivityManager::class.java)) }
    private val callback = object: android.net.ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(n:android.net.Network,c:android.net.NetworkCapabilities) = changed()
        override fun onLost(n:android.net.Network) = changed()
        private fun changed() { android.os.Handler(mainLooper).post { runtime.networkChanged() } }
    }
    private val rulesHandler by lazy { android.os.Handler(mainLooper) }
    // re-checks the power rules and quiet hours while downloads wait (battery, charger and clock changes)
    private val rulesTick = object: Runnable { override fun run() { runtime.pump(); rulesHandler.postDelayed(this,30000) } }
    private val powerReceiver = object: android.content.BroadcastReceiver() { override fun onReceive(c:Context,i:Intent) { runtime.pump() } }
    override fun onCreate() {
        super.onCreate(); runtime.service=this; cm.registerDefaultNetworkCallback(callback)
        val f=android.content.IntentFilter().apply { addAction(Intent.ACTION_POWER_CONNECTED); addAction(Intent.ACTION_POWER_DISCONNECTED); addAction(Intent.ACTION_BATTERY_LOW); addAction(Intent.ACTION_BATTERY_OKAY) }
        registerReceiver(powerReceiver,f); rulesHandler.postDelayed(rulesTick,30000)
    }
    override fun onDestroy() {
        rulesHandler.removeCallbacks(rulesTick); try { unregisterReceiver(powerReceiver) } catch(_:Throwable) {}
        cm.unregisterNetworkCallback(callback); if(runtime.service===this) runtime.service=null; super.onDestroy()
    }
    override fun onTimeout(startId:Int, fgsType:Int) { runtime.pauseAll(); stopSelf() }
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra("text") ?: "جارٍ التحميل…"
        val progress = intent?.getIntExtra("progress", -1) ?: -1
        val note=Notifier.buildProgress(this,text,progress)
        if(android.os.Build.VERSION.SDK_INT>=29) startForeground(Notifier.ID_PROGRESS,note,ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else startForeground(Notifier.ID_PROGRESS,note)
        runtime.service=this
        when(intent?.action){ "pause" -> runtime.pauseAll(); "cancel" -> runtime.cancelAll(); else -> runtime.pump() }
        return if(intent?.action==null) START_STICKY else START_NOT_STICKY
    }

    companion object {
        fun start(ctx: Context, text: String, progress: Int) {
            run {
                val i = Intent(ctx, DownloadService::class.java)
                    .putExtra("text", text)
                    .putExtra("progress", progress)
                ctx.startForegroundService(i)
            }
        }

        fun stop(ctx: Context) {
            try {
                ctx.stopService(Intent(ctx, DownloadService::class.java))
            } catch (e: Throwable) {
            }
        }
    }
}

object Notifier {
    const val CH_PROGRESS = "vidora_progress"
    const val CH_DONE = "vidora_done"
    const val ID_PROGRESS = 4107

    private fun manager(ctx: Context): NotificationManager {
        val nm = requireNotNull(ctx.getSystemService(NotificationManager::class.java))
        if (nm.getNotificationChannel(CH_PROGRESS) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CH_PROGRESS, "التحميلات الجارية", NotificationManager.IMPORTANCE_LOW)
            )
        }
        if (nm.getNotificationChannel(CH_DONE) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CH_DONE, "التحميلات المكتملة", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        return nm
    }

    private fun openApp(ctx: Context): PendingIntent {
        val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: Intent()
        return PendingIntent.getActivity(
            ctx, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    fun buildProgress(ctx: Context, text: String, progress: Int): Notification {
        manager(ctx)
        return Notification.Builder(ctx, CH_PROGRESS)
            .setSmallIcon(R.drawable.ic_stat_ibetoo)
            .setContentTitle("ibetoo")
            .setContentText(text)
            .setOngoing(true)
            .addAction(0,"إيقاف مؤقت",PendingIntent.getService(ctx,1,Intent(ctx,DownloadService::class.java).setAction("pause"),PendingIntent.FLAG_IMMUTABLE))
            .addAction(0,"إلغاء الطابور",PendingIntent.getService(ctx,2,Intent(ctx,DownloadService::class.java).setAction("cancel"),PendingIntent.FLAG_IMMUTABLE))
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp(ctx))
            .setProgress(100, progress.coerceAtLeast(0), progress < 0)
            .build()
    }

    fun update(ctx: Context, text: String, progress: Int) {
        try {
            manager(ctx).notify(ID_PROGRESS, buildProgress(ctx, text, progress))
        } catch (e: Throwable) {
        }
    }

    fun done(ctx: Context, title: String, failed:Boolean=false) {
        try {
            val n = Notification.Builder(ctx, CH_DONE)
                .setSmallIcon(R.drawable.ic_stat_ibetoo)
                .setContentTitle(if(failed) "فشل التحميل" else "اكتمل التحميل")
                .setContentText(title)
                .setAutoCancel(true)
                .setContentIntent(openApp(ctx))
                .build()
            manager(ctx).notify((System.currentTimeMillis() % 100000).toInt() + 10, n)
        } catch (e: Throwable) {
        }
    }
}
