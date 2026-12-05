package com.vidora.vidora

object QueuePolicy {
    private val contentRange = Regex("""bytes (\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)

    fun networkWait(online: Boolean, wifiOnly: Boolean, wifi: Boolean): String? = when {
        !online -> "waiting_network"
        wifiOnly && !wifi -> "waiting_wifi"
        else -> null
    }

    /** A system-exited worker is recoverable; a user-paused job is not auto-resumed. */
    fun restoredStatus(status: String): String = if (status == "running") "queued" else status

    fun switchRequiresResume(previous: Long?, current: Long?, wait: String?): Boolean =
        previous != null && current != null && previous != current && wait == null

    const val SPACE_MARGIN_BYTES: Long = 32L * 1024L * 1024L

    /** Additional bytes needed, keeping some free space for the OS and database journal. */
    fun diskCanFit(available: Long, total: Long, have: Long, reserved: Long = 0L): Boolean {
        val reserve = reserved.coerceAtLeast(0L)
        val margin = SPACE_MARGIN_BYTES
        if (available < margin || available - margin < reserve) return false
        val required = if (total <= 0L) 0L else total - have.coerceIn(0L, total)
        return required <= available - margin - reserve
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
