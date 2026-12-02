package com.vidora.vidora

import android.content.Intent

/**
 * Turns the different ways a link can reach the app into one piece of text for Dart:
 * "Share" (one link), "Share" of several items, and "open with" on a web link.
 */
object ShareIntake {
    fun isShare(intent: Intent?): Boolean = textOf(intent) != null

    fun textOf(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val text: String? = when (intent.action) {
            Intent.ACTION_SEND -> {
                intent.getStringExtra(Intent.EXTRA_TEXT)
                    ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                    ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
                    ?: intent.getStringExtra(Intent.EXTRA_SUBJECT)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = intent.getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)
                list?.joinToString("\n") { it.toString() }
                    ?: intent.getStringExtra(Intent.EXTRA_TEXT)
            }
            Intent.ACTION_VIEW -> {
                val data = intent.dataString
                if (data != null && (data.startsWith("http://") || data.startsWith("https://"))) data else null
            }
            else -> null
        }
        return text?.trim()?.takeIf { it.isNotEmpty() }
    }

    /** Forget the link once Dart has taken it, so rotating or resuming does not offer it again. */
    fun clear(intent: Intent?) {
        if (intent == null) return
        intent.removeExtra(Intent.EXTRA_TEXT)
        intent.removeExtra(Intent.EXTRA_SUBJECT)
        if (intent.action == Intent.ACTION_VIEW || intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_SEND_MULTIPLE) {
            intent.data = null
            intent.action = Intent.ACTION_MAIN
        }
    }
}
