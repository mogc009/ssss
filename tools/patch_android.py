"""Patches the generated Flutter android/ project: native engine, service, permissions, gradle, icons."""
import os, pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
PKG = "com.vidora.vidora"
YTDL = "0.18.1"
# ABIs are chosen when gradle runs (IBETOO_ABIS env var): one APK per CPU family keeps each download small.

# 1) Kotlin sources
kotlin_root = ANDROID / "app/src/main/kotlin"
if kotlin_root.exists():
    shutil.rmtree(kotlin_root)
dest = kotlin_root / PKG.replace(".", "/")
dest.mkdir(parents=True)
for f in [f.name for f in (ROOT / "android_overrides").glob("*.kt")]:
    shutil.copy(ROOT / "android_overrides" / f, dest / f)

test_dest = ANDROID / "app/src/test/kotlin" / PKG.replace(".", "/")
test_dest.mkdir(parents=True,exist_ok=True)
shutil.copy(ROOT/"android_overrides/tests/QueuePolicyTest.kt",test_dest)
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
perms = """    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
"""
if "android.permission.INTERNET" not in t:
    t = t.replace("<application", perms + "    <application", 1)
if "extractNativeLibs" not in t:
    t = t.replace("<application", '<application android:extractNativeLibs="true" android:usesCleartextTraffic="false" android:allowBackup="false"', 1)
t = re.sub(r'android:label="[^"]*"', 'android:label="ibetoo"', t, count=1)
service = f'    <service android:name="{PKG}.DownloadService" android:exported="false" android:foregroundServiceType="dataSync"/>\n'
if "DownloadService" not in t:
    t = t.replace("</application>", service + "    </application>", 1)
t=t.replace("</activity>", '<intent-filter><action android:name="android.intent.action.SEND"/><category android:name="android.intent.category.DEFAULT"/><data android:mimeType="text/plain"/></intent-filter></activity>',1)
t=t.replace("</application>", '<provider android:name=".VaultProvider" android:authorities="${applicationId}.vault" android:exported="false"/></application>')
t=t.replace("</application>", '<activity android:name=".PlaybackActivity" android:exported="false" android:launchMode="singleTop" android:supportsPictureInPicture="true" android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout"/><service android:name=".PlaybackService" android:foregroundServiceType="mediaPlayback" android:exported="false"><intent-filter><action android:name="androidx.media3.session.MediaSessionService"/></intent-filter></service></application>')
t=t.replace("<application",'<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/><application',1)
t=t.replace("<application",'<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/><application',1)
t=t.replace("</application>",'<provider android:name="androidx.core.content.FileProvider" android:authorities="${applicationId}.updates" android:exported="false" android:grantUriPermissions="true"><meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/update_paths"/></provider></application>')
(res/"xml").mkdir(exist_ok=True)
(res/"xml/update_paths.xml").write_text('<paths><cache-path name="updates" path="updates/"/></paths>')
for version in (26,33):
    folder=res/f"mipmap-anydpi-v{version}"
    folder.mkdir(exist_ok=True)
    mono='<monochrome android:drawable="@drawable/ibetoo_mark"/>' if version==33 else ''
    (folder/"ic_launcher.xml").write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/ibetoo_bg"/><foreground android:drawable="@drawable/ibetoo_mark"/>'+mono+'</adaptive-icon>')
(res/"values").mkdir(exist_ok=True)
(res/"values/ibetoo_colors.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><color name="ibetoo_bg">#FCD535</color></resources>')
(res/"drawable").mkdir(exist_ok=True)
# Same glyph as lib/core/widgets/brand_icons.dart (BrandMark): download arrow over a base line, scaled into the adaptive safe zone.
(res/"drawable/ibetoo_mark.xml").write_text('<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108"><path android:fillColor="#181A20" android:pathData="M48,28h12v24h12L54,71 36,52h12z M32,73h44v7H32z"/></vector>')
wa_pkgs = '<package android:name="com.whatsapp"/><package android:name="com.whatsapp.w4b"/>'
if "com.whatsapp.w4b" not in t:
    if "<queries>" in t:
        # the Flutter template already ships a <queries> block: extend it instead of skipping
        t = t.replace("<queries>", "<queries>" + wa_pkgs, 1)
    else:
        t = t.replace("<application", "<queries>" + wa_pkgs + "</queries><application", 1)
mf.write_text(t, encoding="utf-8")

# 4) Gradle (Kotlin DSL or Groovy)
for name in ("build.gradle.kts", "build.gradle"):
    g = ANDROID / "app" / name
    if not g.exists():
        continue
    kts = name.endswith(".kts")
    s = g.read_text(encoding="utf-8")
    s = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 28", s)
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
    if not kts:
        raise SystemExit("Expected the Kotlin Gradle scaffold from the pinned Flutter SDK")
    s = re.sub(r'^\s*signingConfig\s*=\s*signingConfigs.getByName\("debug"\)\s*$', '', s, flags=re.M)
    extra += """
android {
    signingConfigs {
        create("releaseKey") {
            storeFile = file(System.getenv("KEYSTORE_PATH") ?: "release.jks")
            storePassword = System.getenv("KEYSTORE_PASSWORD")
            keyAlias = System.getenv("KEY_ALIAS")
            keyPassword = System.getenv("KEY_PASSWORD")
        }
    }
    buildTypes.getByName("release").signingConfig = signingConfigs.getByName("releaseKey")
}
dependencies {
    implementation("androidx.media3:media3-exoplayer:1.8.0")
    implementation("androidx.media3:media3-session:1.8.0")
    implementation("androidx.media3:media3-ui:1.8.0")
    testImplementation("junit:junit:4.13.2")
}
"""
    extra += '''
android {
    defaultConfig {
        ndk {
            abiFilters.clear()
            abiFilters.addAll((System.getenv("IBETOO_ABIS") ?: "arm64-v8a").split(",").map { it.trim() }.filter { it.isNotEmpty() })
        }
    }
}
'''
    g.write_text(s + extra, encoding="utf-8")
    print("patched", g)
    break
else:
    raise SystemExit("app/build.gradle(.kts) not found")
print("OK")
