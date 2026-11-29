"""Patches the generated Flutter android/ project: native engine, permissions, gradle deps."""
import pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
PKG = "com.vidora.vidora"
YTDL = "0.18.1"

# 1) Kotlin MainActivity (replace whatever the template generated)
kotlin_root = ANDROID / "app/src/main/kotlin"
if kotlin_root.exists():
    shutil.rmtree(kotlin_root)
dest = kotlin_root / PKG.replace(".", "/")
dest.mkdir(parents=True)
shutil.copy(ROOT / "android_overrides/MainActivity.kt", dest / "MainActivity.kt")

# 2) Manifest: permissions + native libs extraction + app label
mf = ANDROID / "app/src/main/AndroidManifest.xml"
t = mf.read_text(encoding="utf-8")
perms = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
"""
if "android.permission.INTERNET" not in t:
    t = t.replace("<application", perms + "    <application", 1)
if "extractNativeLibs" not in t:
    t = t.replace("<application", '<application android:extractNativeLibs="true" android:usesCleartextTraffic="true"', 1)
t = re.sub(r'android:label="[^"]*"', 'android:label="Vidora"', t, count=1)
mf.write_text(t, encoding="utf-8")

# 3) Gradle (Groovy or Kotlin DSL)
for name in ("build.gradle.kts", "build.gradle"):
    g = ANDROID / "app" / name
    if g.exists():
        s = g.read_text(encoding="utf-8")
        s = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 29", s)
        s += f"""

android {{
    packaging {{
        jniLibs {{
            useLegacyPackaging = true
        }}
    }}
}}

dependencies {{
    implementation("io.github.junkfood02.youtubedl-android:library:{YTDL}")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:{YTDL}")
}}
"""
        g.write_text(s, encoding="utf-8")
        print("patched", g)
        break
else:
    raise SystemExit("app/build.gradle(.kts) not found")
print("OK")
