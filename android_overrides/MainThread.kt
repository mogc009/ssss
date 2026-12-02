package com.vidora.vidora

import android.os.Handler
import android.os.Looper
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicReference

/**
 * Flutter channels (MethodChannel results and EventChannel sinks) may only be touched on the main thread.
 * Work that runs on a pool thread and needs to touch the download rows (which notify the sink) goes through here.
 */
object MainThread {
    private val handler = Handler(Looper.getMainLooper())

    fun post(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else handler.post { block() }
    }

    /** Runs [block] on the main thread and waits for its value (rethrows its failure on the calling thread). */
    fun <T> call(block: () -> T): T {
        if (Looper.myLooper() == Looper.getMainLooper()) return block()
        val out = AtomicReference<Any?>()
        val err = AtomicReference<Throwable?>()
        val latch = CountDownLatch(1)
        handler.post {
            try { out.set(block()) } catch (e: Throwable) { err.set(e) } finally { latch.countDown() }
        }
        latch.await()
        err.get()?.let { throw it }
        @Suppress("UNCHECKED_CAST")
        return out.get() as T
    }
}
