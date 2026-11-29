# Vidora — المرحلة 1

تطبيق Flutter (واجهة) + محرك تحميل Native على أندرويد (yt-dlp + FFmpeg عبر Kotlin).

## التشغيل على GitHub
1. ارفع محتويات هذا المجلد كما هي على repo جديد (فرع `main`).
2. تبويب **Actions** → سيشتغل `Build APK` تلقائيًا (أو Run workflow يدويًا).
3. بعد انتهاء البناء: افتح الـ run → **Artifacts** → `vidora-apk`.
4. ثبّت ملف `app-arm64-v8a-release.apk` (لمعظم الأجهزة الحديثة).
5. لإصدار رسمي: `git tag v0.1.0 && git push --tags` ← يطلع APK في Releases.

## ملاحظات
- مجلد `android/` يتولّد وقت البناء (`flutter create`) ثم `tools/patch_android.py` يضيف المحرك والصلاحيات.
- الحد الأدنى: Android 10 (API 29). الملفات تُحفظ في Movies/Vidora و Music/Vidora.
- لو فشل البناء، انسخلي لوج الخطوة الفاشلة وهصلحها.
- التوقيع حاليًا بمفتاح debug (يثبّت عادي). للنشر الحقيقي نضيف keystore في Secrets.
