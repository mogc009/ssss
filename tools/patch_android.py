"""Patches the generated Flutter android/ project: native engine, service, permissions, gradle, icons."""
import os, pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
PKG = "com.vidora.vidora"
YTDL = "0.18.1"
# The release ships one APK for both ARM families (IBETOO_ABIS env var).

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
t=t.replace("</application>", '<activity android:name=".PlaybackActivity" android:exported="false" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" android:launchMode="singleTop" android:supportsPictureInPicture="true" android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout"/><service android:name=".PlaybackService" android:foregroundServiceType="mediaPlayback" android:exported="false"><intent-filter><action android:name="androidx.media3.session.MediaSessionService"/></intent-filter></service></application>')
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
# Video player icons (Material glyphs as tiny vectors: sharp on every screen, a few hundred bytes each).
PLAYER_ICONS = {
    "ib_play": "M8,5v14l11,-7z",
    "ib_pause": "M6,19h4V5H6V19zM14,5v14h4V5H14z",
    "ib_prev": "M6,6h2v12H6zM9.5,12l8.5,6V6z",
    "ib_next": "M6,18l8.5,-6L6,6V18zM16,6v12h2V6H16z",
    "ib_replay": "M12,5V1L7,6l5,5V7c3.31,0 6,2.69 6,6s-2.69,6 -6,6s-6,-2.69 -6,-6H4c0,4.42 3.58,8 8,8s8,-3.58 8,-8S16.42,5 12,5zM10.9,16H10v-3.3L9,13v-0.7l1.8,-0.6h0.1V16zM15.2,14.2c0,1.2 -0.6,1.9 -1.5,1.9s-1.5,-0.7 -1.5,-1.9v-0.7c0,-1.2 0.6,-1.9 1.5,-1.9s1.5,0.7 1.5,1.9z",
    "ib_forward": "M12,5V1l5,5l-5,5V7c-3.31,0 -6,2.69 -6,6s2.69,6 6,6s6,-2.69 6,-6h2c0,4.42 -3.58,8 -8,8s-8,-3.58 -8,-8S7.58,5 12,5zM10.9,16H10v-3.3L9,13v-0.7l1.8,-0.6h0.1V16zM15.2,14.2c0,1.2 -0.6,1.9 -1.5,1.9s-1.5,-0.7 -1.5,-1.9v-0.7c0,-1.2 0.6,-1.9 1.5,-1.9s1.5,0.7 1.5,1.9z",
    "ib_back": "M20,11H7.83l5.59,-5.59L12,4l-8,8l8,8l1.41,-1.41L7.83,13H20V11z",
    "ib_lock": "M18,8h-1V6c0,-2.76 -2.24,-5 -5,-5S7,3.24 7,6v2H6c-1.1,0 -2,0.9 -2,2v10c0,1.1 0.9,2 2,2h12c1.1,0 2,-0.9 2,-2V10C20,8.9 19.1,8 18,8zM9,6c0,-1.66 1.34,-3 3,-3s3,1.34 3,3v2H9V6zM12,17c-1.1,0 -2,-0.9 -2,-2s0.9,-2 2,-2s2,0.9 2,2S13.1,17 12,17z",
    "ib_pip": "M19,7h-8v6h8V7zM21,3H3C1.9,3 1,3.9 1,5v14c0,1.1 0.9,2 2,2h18c1.1,0 2,-0.9 2,-2V5C23,3.9 22.1,3 21,3zM21,19H3V5h18V19z",
    "ib_headphones": "M12,1c-4.97,0 -9,4.03 -9,9v7c0,1.66 1.34,3 3,3h3v-8H5v-2c0,-3.87 3.13,-7 7,-7s7,3.13 7,7v2h-4v8h3c1.66,0 3,-1.34 3,-3v-7C21,5.03 16.97,1 12,1z",
    "ib_aspect": "M19,12h-2v3h-3v2h5V12zM7,9h3V7H5v5h2V9zM21,3H3C1.9,3 1,3.9 1,5v14c0,1.1 0.9,2 2,2h18c1.1,0 2,-0.9 2,-2V5C23,3.9 22.1,3 21,3zM21,19H3V5h18V19z",
    "ib_rotate": "M16.48,2.52c3.27,1.55 5.61,4.72 5.97,8.48h1.5C23.44,4.84 18.29,0 12,0l-0.66,0.03l3.81,3.81zM10.23,1.75c-0.59,-0.59 -1.54,-0.59 -2.12,0L1.75,8.11c-0.59,0.59 -0.59,1.54 0,2.12l12.02,12.02c0.59,0.59 1.54,0.59 2.12,0l6.36,-6.36c0.59,-0.59 0.59,-1.54 0,-2.12zM14.83,21.19L2.81,9.17l6.36,-6.36l12.02,12.02zM7.52,21.48C4.25,19.94 1.91,16.76 1.55,13H0.05C0.56,19.16 5.71,24 12,24l0.66,-0.03l-3.81,-3.81z",
    "ib_repeat": "M7,7h10v3l4,-4l-4,-4v3H5v6h2V7zM17,17H7v-3l-4,4l4,4v-3h12v-6h-2V17z",
    "ib_repeat_one": "M7,7h10v3l4,-4l-4,-4v3H5v6h2V7zM17,17H7v-3l-4,4l4,4v-3h12v-6h-2V17zM13,15V9h-1l-2,1v1h1.5v4H13z",
}
(res/"drawable").mkdir(exist_ok=True)
for icon_name, path_data in PLAYER_ICONS.items():
    (res/"drawable"/f"{icon_name}.xml").write_text(
        '<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" '
        'android:viewportWidth="24" android:viewportHeight="24"><path android:fillColor="#FFFFFFFF" android:pathData="' + path_data + '"/></vector>')

# Launch screen: the brand mark on the app's dark background instead of the template's white flash.
(res/"values/ibetoo_splash.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><color name="ibetoo_splash">#181A20</color></resources>')
(res/"drawable/ibetoo_splash_mark.xml").write_text('<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108"><path android:fillColor="#FCD535" android:pathData="M48,28h12v24h12L54,71 36,52h12z M32,73h44v7H32z"/></vector>')
launch = ('<?xml version="1.0" encoding="utf-8"?><layer-list xmlns:android="http://schemas.android.com/apk/res/android">'
          '<item android:drawable="@color/ibetoo_splash"/><item android:drawable="@drawable/ibetoo_splash_mark" android:gravity="center" android:width="108dp" android:height="108dp"/></layer-list>')
for folder_name in ("drawable", "drawable-v21"):
    (res/folder_name).mkdir(exist_ok=True)
    (res/folder_name/"launch_background.xml").write_text(launch)
styles31 = ('<?xml version="1.0" encoding="utf-8"?><resources>'
            '<style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar"><item name="android:windowSplashScreenBackground">@color/ibetoo_splash</item>'
            '<item name="android:windowSplashScreenAnimatedIcon">@drawable/ibetoo_splash_mark</item><item name="android:windowBackground">@drawable/launch_background</item></style>'
            '<style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar"><item name="android:windowBackground">@color/ibetoo_splash</item></style></resources>')
for folder_name in ("values-v31", "values-night-v31"):
    (res/folder_name).mkdir(exist_ok=True)
    (res/folder_name/"styles.xml").write_text(styles31)

# Crash screen: shows the real error instead of only Android's generic dialog.
t=t.replace("</application>",'<provider android:name=".CrashInstaller" android:authorities="${applicationId}.crash" android:exported="false" android:initOrder="100"/><activity android:name=".CrashActivity" android:exported="false" android:process=":crash" android:theme="@android:style/Theme.DeviceDefault.NoActionBar"/></application>')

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
    implementation("androidx.media3:media3-datasource:1.8.0")
    testImplementation("junit:junit:4.13.2")
}
"""
    # Flutter's Gradle plugin adds its own ABI filters, so filters alone let engine libraries for other
    # processors slip in without libflutter.so (the app then installs and crashes). Exclude them explicitly.
    extra += '''
android {
    val ibetooAbis = (System.getenv("IBETOO_ABIS") ?: "arm64-v8a,armeabi-v7a").split(",").map { it.trim() }.filter { it.isNotEmpty() }
    packaging {
        jniLibs {
            listOf("arm64-v8a", "armeabi-v7a", "x86", "x86_64").filter { it !in ibetooAbis }.forEach { excludes.add("**/$it/**") }
        }
    }
    defaultConfig {
        ndk {
            abiFilters.clear()
            abiFilters.addAll(ibetooAbis)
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
