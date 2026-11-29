"""Patches the generated Flutter android/ project: native engine, service, permissions, gradle, icons."""
import pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
PKG = "com.vidora.vidora"
YTDL = "0.18.1"

# 1) Kotlin sources
kotlin_root = ANDROID / "app/src/main/kotlin"
if kotlin_root.exists():
    shutil.rmtree(kotlin_root)
dest = kotlin_root / PKG.replace(".", "/")
dest.mkdir(parents=True)
for f in ("MainActivity.kt", "DownloadService.kt"):
    shutil.copy(ROOT / "android_overrides" / f, dest / f)

# 2) Launcher icons
res = ANDROID / "app/src/main/res"
icons = ROOT / "android_overrides/icons"
for d in icons.glob("mipmap-*"):
    target = res / d.name
    target.mkdir(parents=True, exist_ok=True)
    shutil.copy(d / "ic_launcher.png", target / "ic_launcher.png")
    # remove adaptive icon xml if the template generated any
for p in res.glob("mipmap-anydpi*"):
    shutil.rmtree(p)

# 3) Manifest
mf = ANDROID / "app/src/main/AndroidManifest.xml"
t = mf.read_text(encoding="utf-8")
perms = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
"""
if "android.permission.INTERNET" not in t:
    t = t.replace("<application", perms + "    <application", 1)
if "extractNativeLibs" not in t:
    t = t.replace("<application", '<application android:extractNativeLibs="true" android:usesCleartextTraffic="true"', 1)
t = re.sub(r'android:label="[^"]*"', 'android:label="Vidora"', t, count=1)
service = f'    <service android:name="{PKG}.DownloadService" android:exported="false" android:foregroundServiceType="dataSync"/>\n'
if "DownloadService" not in t:
    t = t.replace("</application>", service + "    </application>", 1)
mf.write_text(t, encoding="utf-8")

# 4) Gradle (Kotlin DSL or Groovy)
for name in ("build.gradle.kts", "build.gradle"):
    g = ANDROID / "app" / name
    if not g.exists():
        continue
    kts = name.endswith(".kts")
    s = g.read_text(encoding="utf-8")
    s = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 29", s)
    if kts:
        extra = f"""

android {{
    packaging {{
        jniLibs {{
            useLegacyPackaging = true
        }}
    }}
    buildTypes {{
        release {{
            isMinifyEnabled = false
            isShrinkResources = false
        }}
    }}
}}

dependencies {{
    implementation("io.github.junkfood02.youtubedl-android:library:{YTDL}")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:{YTDL}")
}}
"""
    else:
        extra = f"""

android {{
    packaging {{
        jniLibs {{
            useLegacyPackaging = true
        }}
    }}
    buildTypes {{
        release {{
            minifyEnabled false
            shrinkResources false
        }}
    }}
}}

dependencies {{
    implementation "io.github.junkfood02.youtubedl-android:library:{YTDL}"
    implementation "io.github.junkfood02.youtubedl-android:ffmpeg:{YTDL}"
}}
"""
    g.write_text(s + extra, encoding="utf-8")
    print("patched", g)
    break
else:
    raise SystemExit("app/build.gradle(.kts) not found")
print("OK")
