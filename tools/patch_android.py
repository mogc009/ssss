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
    for png in d.glob("*.png"):
        shutil.copy(png, target / png.name)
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
t = re.sub(r'android:icon="[^"]*"', 'android:icon="@mipmap/ic_launcher" android:roundIcon="@mipmap/ic_launcher_round"', t, count=1)
if "android:roundIcon" not in t:
    t = t.replace("<application", '<application android:roundIcon="@mipmap/ic_launcher_round"', 1)
service = f'    <service android:name="{PKG}.DownloadService" android:exported="false" android:foregroundServiceType="dataSync"/>\n'
if "DownloadService" not in t:
    t = t.replace("</application>", service + "    </application>", 1)
t=t.replace("</activity>", '<intent-filter><action android:name="android.intent.action.SEND"/><category android:name="android.intent.category.DEFAULT"/><data android:mimeType="text/plain"/></intent-filter></activity>',1)
t=t.replace("</application>", '<provider android:name=".VaultProvider" android:authorities="${applicationId}.vault" android:exported="false"/></application>')
t=t.replace("</application>", '<activity android:name=".PlaybackActivity" android:exported="false" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" android:launchMode="singleTop" android:supportsPictureInPicture="true" android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout"/><service android:name=".PlaybackService" android:foregroundServiceType="mediaPlayback" android:exported="false"><intent-filter><action android:name="androidx.media3.session.MediaSessionService"/></intent-filter></service></application>')
t=t.replace("<application",'<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/><application',1)
t=t.replace("<application",'<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/><application',1)
# Scheduled downloads: exact alarm + re-arm after a reboot
t=t.replace("<application",'<uses-permission android:name="android.permission.USE_EXACT_ALARM"/><uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"/><uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/><application',1)
t=t.replace("</application>",'<receiver android:name=".ScheduleReceiver" android:exported="false"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/></intent-filter></receiver></application>',1)
t=t.replace("</application>",'<provider android:name="androidx.core.content.FileProvider" android:authorities="${applicationId}.updates" android:exported="false" android:grantUriPermissions="true"><meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/update_paths"/></provider></application>')
(res/"xml").mkdir(exist_ok=True)
(res/"xml/update_paths.xml").write_text('<paths><cache-path name="updates" path="updates/"/></paths>')
for version in (26,33):
    folder=res/f"mipmap-anydpi-v{version}"
    folder.mkdir(exist_ok=True)
    mono='<monochrome android:drawable="@drawable/ibetoo_mono"/>' if version==33 else ''
    for name in ("ic_launcher","ic_launcher_round"):
        (folder/f"{name}.xml").write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/ibetoo_bg"/><foreground android:drawable="@drawable/ibetoo_mark"/>'+mono+'</adaptive-icon>')
(res/"values").mkdir(exist_ok=True)
(res/"values/ibetoo_colors.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><color name="ibetoo_bg">#181A20</color></resources>')
(res/"drawable").mkdir(exist_ok=True)
# Brand vectors made by tools/gen_brand.py: the 'ib' mark, its monochrome (themed icon) twin and the notification glyph.
for f in (ROOT/"android_overrides/icons/drawable").glob("*.xml"):
    shutil.copy(f, res/"drawable"/f.name)
# Launch screen: dark background with the mark. Android 12+ uses the system splash (windowSplashScreen*), older versions this layer.
(res/"drawable/launch_background.xml").write_text('<?xml version="1.0" encoding="utf-8"?><layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item android:drawable="@color/ibetoo_bg"/><item android:gravity="center" android:width="120dp" android:height="120dp"><bitmap android:gravity="center" android:src="@mipmap/ic_launcher"/></item></layer-list>')
_launch_attrs = '<item name="android:windowBackground">@drawable/launch_background</item><item name="android:forceDarkAllowed">false</item>'
_normal_attrs = '<item name="android:windowBackground">?android:colorBackground</item>'
(res/"values/styles.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">'+_launch_attrs+'</style><style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">'+_normal_attrs+'</style></resources>')
(res/"values-night").mkdir(exist_ok=True)
(res/"values-night/styles.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">'+_launch_attrs+'</style><style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar">'+_normal_attrs+'</style></resources>')
(res/"values-v31").mkdir(exist_ok=True)
_splash = '<item name="android:windowSplashScreenBackground">@color/ibetoo_bg</item><item name="android:windowSplashScreenAnimatedIcon">@drawable/ibetoo_mark</item><item name="android:windowSplashScreenIconBackgroundColor">@color/ibetoo_bg</item>'
for _d, _p in (("values-v31","Theme.DeviceDefault.NoActionBar"),("values-night-v31","Theme.DeviceDefault.NoActionBar")):
    (res/_d).mkdir(exist_ok=True)
    (res/_d/"styles.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><style name="LaunchTheme" parent="@android:style/'+_p+'">'+_launch_attrs+_splash+'</style><style name="NormalTheme" parent="@android:style/'+_p+'">'+_normal_attrs+'</style></resources>')
# Video player icons: the same SVG glyphs as the Flutter icon set (lib/core/icons/vk_icons.dart),
# written as stroke vector drawables so the native player and the app look like one product.
import re as _re
_dart = (ROOT / "lib/core/icons/vk_icons.dart").read_text(encoding="utf-8")
_glyphs = {}
for _m in _re.finditer(r"static const (\w+) = VIcon\('([^']*)'(?:, mode: IcoMode\.(\w+))?(?:, w: ([\d.]+))?", _dart):
    _glyphs[_m.group(1)] = (_m.group(2), _m.group(3) or "line", _m.group(4) or "1.8")
PLAYER_ICONS = {
    "ib_play": "play_arrow_rounded", "ib_pause": "pause_rounded", "ib_prev": "skip_previous_rounded",
    "ib_next": "skip_next_rounded", "ib_replay": "replay_10_rounded", "ib_forward": "forward_10_rounded",
    "ib_back": "arrow_back_rounded", "ib_lock": "lock_rounded", "ib_pip": "pip_rounded",
    "ib_headphones": "headphones_rounded", "ib_aspect": "aspect_rounded", "ib_rotate": "screen_rotation_rounded",
    "ib_repeat": "repeat_rounded", "ib_repeat_one": "repeat_one_rounded", "ib_cc": "subtitles_rounded",
    "ib_close": "close_rounded", "ib_speed": "speed_rounded",
}
(res/"drawable").mkdir(exist_ok=True)
for icon_name, glyph in PLAYER_ICONS.items():
    path_data, mode, width = _glyphs[glyph]
    fill = '#FFFFFFFF' if mode in ("solid", "fill") else '@android:color/transparent'
    stroke = '' if mode == "fill" else ' android:strokeColor="#FFFFFFFF" android:strokeWidth="' + width + '" android:strokeLineCap="round" android:strokeLineJoin="round"'
    (res/"drawable"/f"{icon_name}.xml").write_text(
        '<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" '
        'android:viewportWidth="24" android:viewportHeight="24"><path android:fillColor="' + fill + '"' + stroke +
        ' android:pathData="' + path_data + '"/></vector>')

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
