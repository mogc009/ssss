package com.vidora.vidora

object QueuePolicy {
    private val contentRange = Regex("""bytes (\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)

    fun networkWait(online: Boolean, wifiOnly: Boolean, wifi: Boolean): String? = when {
        !online -> "waiting_network"
        wifiOnly && !wifi -> "waiting_wifi"
        else -> null
    }

    fun nextStage(wait: String?, backingOff: Boolean): String = when {
        wait != null -> wait
        backingOff -> "retry"
        else -> ""
    }

    /** A resumed HTTP body must start exactly where the local partial file ends. */
    fun partialRange(header: String?, offset: Long): LongRange? {
        val range = contentRange.matchEntire(header?.trim().orEmpty()) ?: return null
        val start = range.groupValues[1].toLongOrNull() ?: return null
        val end = range.groupValues[2].toLongOrNull() ?: return null
        val length = range.groupValues[3]
        val total = if (length == "*") null else length.toLongOrNull() ?: return null
        return (start..end).takeIf { start == offset && end >= start && end < Long.MAX_VALUE && (total == null || end < total) }
    }

    fun next(queued: List<String>, running: Set<String>, max: Int, wifiOnly:Boolean, wifi:Boolean):List<String> {
        if(wifiOnly && !wifi) return emptyList()
        return queued.filterNot(running::contains).take((max-running.size).coerceAtLeast(0))
    }
}
