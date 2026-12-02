package com.vidora.vidora

import android.content.Context
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import io.flutter.plugin.common.MethodCall

/**
 * Equalizer, bass boost and loudness for the one ExoPlayer, bound to its audio session.
 * Settings are saved in the "audiofx" preferences and re-applied whenever the session changes.
 */
object AudioFx {
    private var eq: Equalizer? = null
    private var bass: BassBoost? = null
    private var loud: LoudnessEnhancer? = null
    private var session = 0
    private var app: Context? = null

    private fun prefs() = app?.getSharedPreferences("audiofx", Context.MODE_PRIVATE)

    @Synchronized
    fun attach(ctx: Context, sessionId: Int) {
        app = ctx.applicationContext
        if (sessionId <= 0) return
        if (sessionId == session && eq != null) return
        releaseEffects()
        session = sessionId
        eq = runCatching { Equalizer(0, sessionId) }.getOrNull()
        bass = runCatching { BassBoost(0, sessionId) }.getOrNull()
        loud = runCatching { LoudnessEnhancer(sessionId) }.getOrNull()
        apply()
    }

    @Synchronized
    fun release() {
        releaseEffects()
        session = 0
    }

    private fun releaseEffects() {
        runCatching { eq?.release() }
        runCatching { bass?.release() }
        runCatching { loud?.release() }
        eq = null
        bass = null
        loud = null
    }

    private fun apply() {
        val p = prefs() ?: return
        val on = p.getBoolean("on", false)
        eq?.let { e ->
            runCatching {
                val n = e.numberOfBands.toInt()
                val preset = p.getInt("preset", -1)
                val saved = (p.getString("bands", "") ?: "").split(",").mapNotNull { it.toIntOrNull() }
                if (preset in 0 until e.numberOfPresets.toInt()) e.usePreset(preset.toShort())
                else if (saved.size == n) for (i in 0 until n) e.setBandLevel(i.toShort(), saved[i].toShort())
                e.setEnabled(on)
            }
        }
        bass?.let { b ->
            runCatching {
                val strength = p.getInt("bass", 0)
                if (b.strengthSupported) b.setStrength(strength.toShort())
                b.setEnabled(on && strength > 0)
            }
        }
        loud?.let { l ->
            runCatching {
                val gain = p.getInt("loud", 0)
                l.setTargetGain(gain)
                l.setEnabled(on && gain > 0)
            }
        }
    }

    @Synchronized
    fun info(): Map<String, Any?> {
        val p = prefs()
        val e = eq ?: return mapOf("available" to false)
        return runCatching {
            val n = e.numberOfBands.toInt()
            val range = e.bandLevelRange
            mapOf(
                "available" to true,
                "on" to (p?.getBoolean("on", false) ?: false),
                "min" to range[0].toInt(),
                "max" to range[1].toInt(),
                "bands" to (0 until n).map { i ->
                    mapOf("freq" to e.getCenterFreq(i.toShort()) / 1000, "level" to e.getBandLevel(i.toShort()).toInt())
                },
                "presets" to (0 until e.numberOfPresets.toInt()).map { e.getPresetName(it.toShort()) },
                "preset" to (p?.getInt("preset", -1) ?: -1),
                "bassSupported" to (bass?.strengthSupported == true),
                "bass" to (p?.getInt("bass", 0) ?: 0),
                "loudSupported" to (loud != null),
                "loud" to (p?.getInt("loud", 0) ?: 0),
            )
        }.getOrDefault(mapOf("available" to false))
    }

    /** Partial update: any of on, preset, band+level, bass, loud, reset. */
    @Synchronized
    fun set(call: MethodCall) {
        val p = prefs() ?: return
        val ed = p.edit()
        call.argument<Boolean>("on")?.let { ed.putBoolean("on", it) }
        call.argument<Number>("bass")?.let { ed.putInt("bass", it.toInt().coerceIn(0, 1000)) }
        call.argument<Number>("loud")?.let { ed.putInt("loud", it.toInt().coerceIn(0, 1500)) }
        call.argument<Number>("preset")?.let {
            ed.putInt("preset", it.toInt())
            ed.remove("bands")
        }
        val band = call.argument<Number>("band")
        val level = call.argument<Number>("level")
        if (band != null && level != null) {
            eq?.let { e ->
                runCatching {
                    e.setBandLevel(band.toInt().toShort(), level.toInt().toShort())
                    ed.putInt("preset", -1)
                    ed.putString("bands", (0 until e.numberOfBands.toInt()).joinToString(",") { e.getBandLevel(it.toShort()).toString() })
                }
            }
        }
        if (call.argument<Boolean>("reset") == true) {
            val n = eq?.numberOfBands?.toInt() ?: 0
            ed.putInt("preset", -1).putString("bands", (0 until n).joinToString(",") { "0" }).putInt("bass", 0).putInt("loud", 0)
        }
        ed.apply()
        apply()
    }
}
