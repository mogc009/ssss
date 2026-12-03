package com.vidora.vidora

import okhttp3.Call
import java.util.concurrent.CancellationException

/** Connects a Dart search request to its currently running HTTP request or extractor. */
internal class SearchJob(val id: String) {
    @Volatile private var cancelled = false
    private var call: Call? = null

    fun checkActive() {
        if (cancelled) throw CancellationException()
    }

    @Synchronized fun attach(request: Call) {
        checkActive()
        call = request
    }

    @Synchronized fun cancel() {
        cancelled = true
        call?.cancel()
    }
}
