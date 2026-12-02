package com.vidora.vidora

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.text.InputType
import android.widget.EditText
import android.widget.LinearLayout
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSession.PermissionDelegate
import org.mozilla.geckoview.GeckoSession.PromptDelegate
import org.mozilla.geckoview.GeckoSession.PromptDelegate.PromptResponse

/** Arabic native dialogs for web prompts and permission requests. */
object GeckoPrompts {
    private val act: Activity get() = GeckoPlugin.activity

    private fun dialog(title: String?, msg: String?, ok: String, cancel: String?, onOk: () -> Unit, onCancel: () -> Unit, extra: ((AlertDialog.Builder) -> Unit)? = null) {
        MainThread.post {
            try {
                val b = AlertDialog.Builder(act)
                if (!title.isNullOrEmpty()) b.setTitle(title)
                if (!msg.isNullOrEmpty()) b.setMessage(msg)
                extra?.invoke(b)
                var done = false
                b.setPositiveButton(ok) { _, _ -> if (!done) { done = true; onOk() } }
                if (cancel != null) b.setNegativeButton(cancel) { _, _ -> if (!done) { done = true; onCancel() } }
                b.setOnCancelListener { if (!done) { done = true; onCancel() } }
                b.show()
            } catch (_: Throwable) { onCancel() }
        }
    }

    fun permissions(tab: GeckoTab) = object : PermissionDelegate {
        override fun onAndroidPermissionsRequest(s: GeckoSession, perms: Array<out String>?, cb: PermissionDelegate.Callback) {
            val list = perms?.toList() ?: emptyList()
            if (list.isEmpty()) { cb.grant(); return }
            GeckoPlugin.requestPermissions(list.toTypedArray(), 5792) { grants -> if (grants.isNotEmpty() && grants.all { it == PackageManager.PERMISSION_GRANTED }) cb.grant() else cb.reject() }
        }

        override fun onContentPermissionRequest(s: GeckoSession, p: PermissionDelegate.ContentPermission): GeckoResult<Int>? {
            val r = GeckoResult<Int>()
            val allow = PermissionDelegate.ContentPermission.VALUE_ALLOW
            val deny = PermissionDelegate.ContentPermission.VALUE_DENY
            val host = try { Uri.parse(p.uri).host ?: p.uri } catch (_: Throwable) { p.uri }
            val what = when (p.permission) {
                PermissionDelegate.PERMISSION_GEOLOCATION -> "معرفة موقعك"
                PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION -> "إرسال إشعارات"
                PermissionDelegate.PERMISSION_PERSISTENT_STORAGE -> "تخزين بيانات دائمة"
                else -> null
            }
            when {
                p.permission == PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS -> r.complete(allow)
                p.permission == PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE -> r.complete(allow)
                p.permission == PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE -> r.complete(allow)
                what == null -> r.complete(deny)
                else -> dialog("طلب إذن", "الموقع $host يريد $what", "سماح", "رفض", { r.complete(allow) }, { r.complete(deny) })
            }
            return r
        }

        override fun onMediaPermissionRequest(s: GeckoSession, uri: String, video: Array<out PermissionDelegate.MediaSource>?, audio: Array<out PermissionDelegate.MediaSource>?, cb: PermissionDelegate.MediaCallback) {
            val host = try { Uri.parse(uri).host ?: uri } catch (_: Throwable) { uri }
            val what = listOfNotNull(if (!video.isNullOrEmpty()) "الكاميرا" else null, if (!audio.isNullOrEmpty()) "الميكروفون" else null).joinToString(" و ")
            dialog("طلب إذن", "الموقع $host يريد استخدام $what", "سماح", "رفض",
                { cb.grant(video?.firstOrNull(), audio?.firstOrNull()) }, { cb.reject() })
        }
    }

    fun prompts(tab: GeckoTab) = object : PromptDelegate {
        override fun onAlertPrompt(s: GeckoSession, p: PromptDelegate.AlertPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            dialog(p.title, p.message, "حسنًا", null, { r.complete(p.dismiss()) }, { r.complete(p.dismiss()) })
            return r
        }

        override fun onButtonPrompt(s: GeckoSession, p: PromptDelegate.ButtonPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            dialog(p.title, p.message, "موافق", "إلغاء",
                { r.complete(p.confirm(PromptDelegate.ButtonPrompt.Type.POSITIVE)) }, { r.complete(p.confirm(PromptDelegate.ButtonPrompt.Type.NEGATIVE)) })
            return r
        }

        override fun onTextPrompt(s: GeckoSession, p: PromptDelegate.TextPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val et = EditText(act).apply { setText(p.defaultValue ?: "") ; setSingleLine(true) }
            dialog(p.title, p.message, "موافق", "إلغاء", { r.complete(p.confirm(et.text.toString())) }, { r.complete(p.dismiss()) }) { b ->
                val box = LinearLayout(act).apply { setPadding(48, 16, 48, 0); addView(et, LinearLayout.LayoutParams(-1, -2)) }
                b.setView(box)
            }
            return r
        }

        override fun onAuthPrompt(s: GeckoSession, p: PromptDelegate.AuthPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val u = EditText(act).apply { hint = "اسم المستخدم"; setSingleLine(true) }
            val pw = EditText(act).apply { hint = "كلمة المرور"; inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD }
            dialog(p.title ?: "تسجيل الدخول", p.message, "دخول", "إلغاء", { r.complete(p.confirm(u.text.toString(), pw.text.toString())) }, { r.complete(p.dismiss()) }) { b ->
                val box = LinearLayout(act).apply { orientation = LinearLayout.VERTICAL; setPadding(48, 16, 48, 0); addView(u); addView(pw) }
                b.setView(box)
            }
            return r
        }

        override fun onChoicePrompt(s: GeckoSession, p: PromptDelegate.ChoicePrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val ch = p.choices.filter { it.items == null }
            val labels = ch.map { it.label ?: "" }.toTypedArray()
            if (p.type == PromptDelegate.ChoicePrompt.Type.MULTIPLE) {
                val on = BooleanArray(ch.size) { ch[it].selected }
                dialog(p.title, null, "موافق", "إلغاء", {
                    r.complete(p.confirm(ch.filterIndexed { i, _ -> on[i] }.map { it.id }.toTypedArray()))
                }, { r.complete(p.dismiss()) }) { b -> b.setMultiChoiceItems(labels, on) { _, i, v -> on[i] = v } }
            } else {
                var picked = false
                MainThread.post {
                    try {
                        AlertDialog.Builder(act).apply { if (!p.title.isNullOrEmpty()) setTitle(p.title) }
                            .setItems(labels) { _, i -> picked = true; r.complete(p.confirm(ch[i].id)) }
                            .setOnCancelListener { if (!picked) r.complete(p.dismiss()) }
                            .show()
                    } catch (_: Throwable) { r.complete(p.dismiss()) }
                }
            }
            return r
        }

        override fun onFilePrompt(s: GeckoSession, p: PromptDelegate.FilePrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val multi = p.type == PromptDelegate.FilePrompt.Type.MULTIPLE
            val mimes = p.mimeTypes?.filter { it.contains('/') }?.takeIf { it.isNotEmpty() }
            val i = Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType(if (mimes != null && mimes.size == 1) mimes[0] else "*/*")
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multi)
            if (mimes != null && mimes.size > 1) i.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toTypedArray())
            GeckoPlugin.startActivityForResult(Intent.createChooser(i, "اختر ملفًا"), 5791) { res, data ->
                try {
                    if (res != Activity.RESULT_OK || data == null) r.complete(p.dismiss())
                    else {
                        val uris = ArrayList<Uri>()
                        data.data?.let { uris.add(it) }
                        data.clipData?.let { c -> for (k in 0 until c.itemCount) c.getItemAt(k).uri?.let { u -> if (u !in uris) uris.add(u) } }
                        if (uris.isEmpty()) r.complete(p.dismiss())
                        else if (multi) r.complete(p.confirm(act, uris.toTypedArray()))
                        else r.complete(p.confirm(act, uris[0]))
                    }
                } catch (_: Throwable) { r.complete(p.dismiss()) }
            }
            return r
        }

        override fun onLoginSave(s: GeckoSession, req: PromptDelegate.AutocompleteRequest<org.mozilla.geckoview.Autocomplete.LoginSaveOption>): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val opt = req.options.firstOrNull() ?: return GeckoResult.fromValue(req.dismiss())
            val l = opt.value
            val host = try { Uri.parse(l.origin).host ?: l.origin } catch (_: Throwable) { l.origin }
            dialog("حفظ كلمة المرور؟", "الموقع: $host\nالمستخدم: ${if (l.username.isEmpty()) "(بدون)" else l.username}", "حفظ", "ليس الآن",
                { r.complete(req.confirm(opt)) }, { r.complete(req.dismiss()) })
            return r
        }

        override fun onLoginSelect(s: GeckoSession, req: PromptDelegate.AutocompleteRequest<org.mozilla.geckoview.Autocomplete.LoginSelectOption>): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            val opts = req.options
            if (opts.isEmpty()) return GeckoResult.fromValue(req.dismiss())
            val labels = opts.map { it.value.username.ifEmpty { "(بدون اسم مستخدم)" } }.toTypedArray()
            var picked = false
            MainThread.post {
                try {
                    AlertDialog.Builder(act).setTitle("استخدام كلمة مرور محفوظة")
                        .setItems(labels) { _, i -> picked = true; r.complete(req.confirm(opts[i])) }
                        .setOnCancelListener { if (!picked) r.complete(req.dismiss()) }.show()
                } catch (_: Throwable) { r.complete(req.dismiss()) }
            }
            return r
        }

        override fun onPopupPrompt(s: GeckoSession, p: PromptDelegate.PopupPrompt): GeckoResult<PromptResponse>? {
            GeckoPlugin.emit(mapOf("type" to "popup", "tabId" to tab.id, "url" to p.targetUri))
            return GeckoResult.fromValue(p.confirm(AllowOrDeny.DENY))
        }

        override fun onBeforeUnloadPrompt(s: GeckoSession, p: PromptDelegate.BeforeUnloadPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            dialog("مغادرة الصفحة؟", "قد لا تُحفظ التغييرات التي أجريتها.", "مغادرة", "البقاء",
                { r.complete(p.confirm(AllowOrDeny.ALLOW)) }, { r.complete(p.confirm(AllowOrDeny.DENY)) })
            return r
        }

        override fun onRepostConfirmPrompt(s: GeckoSession, p: PromptDelegate.RepostConfirmPrompt): GeckoResult<PromptResponse>? {
            val r = GeckoResult<PromptResponse>()
            dialog("إعادة إرسال البيانات؟", "ستُرسل البيانات السابقة مرة أخرى.", "إرسال", "إلغاء",
                { r.complete(p.confirm(AllowOrDeny.ALLOW)) }, { r.complete(p.confirm(AllowOrDeny.DENY)) })
            return r
        }
    }
}
