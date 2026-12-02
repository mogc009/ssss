package com.vidora.vidora

import org.mozilla.geckoview.Autocomplete
import org.mozilla.geckoview.GeckoResult
import kotlin.concurrent.thread

/** Firefox's save-password prompt and autofill, backed by the app's encrypted PasswordStore. */
object GeckoLogins {
    private fun entry(l: PasswordStore.Login): Autocomplete.LoginEntry {
        val origin = "https://" + l.host
        return Autocomplete.LoginEntry.Builder().guid(l.host + "|" + l.user).origin(origin).formActionOrigin(origin)
            .username(l.user).password(l.pass).build()
    }

    private fun fetch(block: () -> List<PasswordStore.Login>): GeckoResult<Array<Autocomplete.LoginEntry>> {
        val r = GeckoResult<Array<Autocomplete.LoginEntry>>()
        thread(name = "gecko-logins") {
            try { r.complete(block().map { entry(it) }.toTypedArray()) } catch (_: Throwable) { r.complete(emptyArray()) }
        }
        return r
    }

    fun delegate() = object : Autocomplete.StorageDelegate {
        private val ctx get() = GeckoPlugin.activity.applicationContext
        override fun onLoginFetch(domain: String): GeckoResult<Array<Autocomplete.LoginEntry>>? = fetch { PasswordStore.findPasswords(ctx, domain) }
        override fun onLoginFetch(): GeckoResult<Array<Autocomplete.LoginEntry>>? = fetch { PasswordStore.allPasswords(ctx) }
        override fun onLoginSave(login: Autocomplete.LoginEntry) {
            if (login.password.isEmpty()) return
            val c = ctx
            thread(name = "gecko-login-save") { try { PasswordStore.savePassword(c, login.origin, login.username, login.password) } catch (_: Throwable) {} }
        }
        override fun onLoginUsed(login: Autocomplete.LoginEntry, usedFields: Int) {}
    }
}
