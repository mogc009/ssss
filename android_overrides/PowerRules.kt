package com.vidora.vidora

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import java.util.Calendar

/**
 * Rules that hold or slow downloads: charging only, battery saver, quiet hours and a speed schedule.
 * Stored natively so they keep working while the app is closed.
 */
object PowerRules {
    private fun p(ctx: Context) = ctx.applicationContext.getSharedPreferences("power_rules", Context.MODE_PRIVATE)

    fun get(ctx: Context): Map<String, Any> {
        val s = p(ctx)
        return mapOf(
            "chargeOnly" to s.getBoolean("chargeOnly", false),
            "saver" to s.getBoolean("saver", false),
            "saverPct" to s.getInt("saverPct", 20),
            "quiet" to s.getBoolean("quiet", false),
            "quietFrom" to s.getInt("quietFrom", 8 * 60),
            "quietTo" to s.getInt("quietTo", 14 * 60),
            "sched" to s.getBoolean("sched", false),
            "schedFrom" to s.getInt("schedFrom", 0),
            "schedTo" to s.getInt("schedTo", 7 * 60),
            "schedInKb" to s.getInt("schedInKb", 0),
            "schedOutKb" to s.getInt("schedOutKb", 1024),
        )
    }

    fun set(ctx: Context, m: Map<*, *>) {
        val e = p(ctx).edit()
        for ((k, v) in m) {
            when (v) {
                is Boolean -> e.putBoolean(k.toString(), v)
                is Number -> e.putInt(k.toString(), v.toInt())
            }
        }
        e.apply()
    }

    private fun battery(ctx: Context): Intent? =
        ctx.applicationContext.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))

    fun charging(ctx: Context): Boolean {
        val st = battery(ctx)?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        return st == BatteryManager.BATTERY_STATUS_CHARGING || st == BatteryManager.BATTERY_STATUS_FULL
    }

    fun level(ctx: Context): Int {
        val i = battery(ctx) ?: return 100
        val l = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val sc = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        return if (l < 0 || sc <= 0) 100 else l * 100 / sc
    }

    private fun minutesNow(): Int {
        val c = Calendar.getInstance()
        return c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
    }

    /** True when [now] falls inside from..to, where the window may wrap past midnight. */
    fun inWindow(now: Int, from: Int, to: Int): Boolean =
        if (from == to) false else if (from < to) now in from until to else now >= from || now < to

    /** Why downloads must wait right now, or null when they may run. */
    fun holdReason(ctx: Context): String? {
        val s = p(ctx)
        val chg = charging(ctx)
        if (s.getBoolean("chargeOnly", false) && !chg) return "الشحن مطلوب"
        if (s.getBoolean("saver", false) && !chg && level(ctx) < s.getInt("saverPct", 20)) return "توفير البطارية"
        if (s.getBoolean("quiet", false) && inWindow(minutesNow(), s.getInt("quietFrom", 480), s.getInt("quietTo", 840))) return "ساعات الهدوء"
        return null
    }

    /** The speed limit (KB/s, 0 = unlimited) that applies now; [base] is the plain per-download limit. */
    fun rateKb(ctx: Context, base: Int): Int {
        val s = p(ctx)
        if (!s.getBoolean("sched", false)) return base
        val inside = inWindow(minutesNow(), s.getInt("schedFrom", 0), s.getInt("schedTo", 420))
        return if (inside) s.getInt("schedInKb", 0) else s.getInt("schedOutKb", 1024)
    }
}
