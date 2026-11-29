package com.vidora.vidora

object QueuePolicy {
    fun next(queued: List<String>, running: Set<String>, max: Int, wifiOnly:Boolean, wifi:Boolean):List<String> {
        if(wifiOnly && !wifi) return emptyList()
        return queued.filterNot(running::contains).take((max-running.size).coerceAtLeast(0))
    }
}
