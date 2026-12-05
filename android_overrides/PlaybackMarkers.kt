package com.vidora.vidora

import android.content.Context
import io.flutter.plugin.common.MethodCall
import org.json.JSONArray
import org.json.JSONObject

/** Named positions, shared by the local video and Flutter audio players. */
object PlaybackMarkers {
    data class Marker(val position: Long, val label: String)
    private fun prefs(context: Context) = context.getSharedPreferences("media_markers", Context.MODE_PRIVATE)

    fun read(context: Context, uri: String): List<Marker> {
        val values = runCatching { JSONArray(prefs(context).getString(uri, "[]") ?: "[]") }.getOrDefault(JSONArray())
        return (0 until values.length()).mapNotNull { i ->
            val entry = values.optJSONObject(i) ?: return@mapNotNull null
            val position = entry.optLong("position", -1)
            val label = entry.optString("label")
            if (position < 0 || label.isBlank()) null else Marker(position, label)
        }.sortedBy { it.position }
    }

    @Synchronized
    fun add(context: Context, uri: String, position: Long, label: String) {
        val clean = label.trim().take(80)
        require(uri.isNotBlank() && position >= 0 && clean.isNotEmpty())
        val all = read(context, uri).filterNot { it.position == position }
        require(all.size < 100) { "الحد الأقصى 100 علامة لكل ملف" }
        save(context, uri, all + Marker(position, clean))
    }

    @Synchronized
    fun remove(context: Context, uri: String, position: Long) =
        save(context, uri, read(context, uri).filterNot { it.position == position })

    private fun save(context: Context, uri: String, markers: List<Marker>) {
        val editor = prefs(context).edit()
        if (markers.isEmpty()) editor.remove(uri)
        else editor.putString(uri, JSONArray(markers.map { JSONObject().put("position", it.position).put("label", it.label) }).toString())
        editor.apply()
    }

    fun handle(context: Context, call: MethodCall): List<Map<String, Any>> {
        val uri = requireNotNull(call.argument<String>("uri"))
        when (call.argument<String>("op")) {
            "add" -> add(context, uri, requireNotNull(call.argument<Number>("position")).toLong(), requireNotNull(call.argument<String>("label")))
            "remove" -> remove(context, uri, requireNotNull(call.argument<Number>("position")).toLong())
        }
        return read(context, uri).map { mapOf("position" to it.position, "label" to it.label) }
    }
}
