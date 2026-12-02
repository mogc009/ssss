"""Patches the generated Flutter android/ project: native engine, service, permissions, gradle, icons."""
import os, pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
PKG = "com.vidora.vidora"
YTDL = "0.18.1"
GECKO = "140.0.20250707120347"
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
# Links reach the app by "Share" (one or several), and by "open with" on a video / music web link.
_hosts = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be",
          "tiktok.com", "www.tiktok.com", "m.tiktok.com", "vm.tiktok.com", "vt.tiktok.com",
          "facebook.com", "www.facebook.com", "m.facebook.com", "web.facebook.com", "fb.watch",
          "instagram.com", "www.instagram.com", "x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com",
          "vimeo.com", "www.vimeo.com", "soundcloud.com", "www.soundcloud.com", "m.soundcloud.com", "on.soundcloud.com",
          "dailymotion.com", "www.dailymotion.com", "reddit.com", "www.reddit.com", "v.redd.it",
          "twitch.tv", "www.twitch.tv", "clips.twitch.tv"]
_view_filter = ('<intent-filter><action android:name="android.intent.action.VIEW"/><category android:name="android.intent.category.DEFAULT"/>'
                '<category android:name="android.intent.category.BROWSABLE"/><data android:scheme="https"/><data android:scheme="http"/>'
                + "".join('<data android:host="%s"/>' % h for h in _hosts) + '</intent-filter>')
# Flutter would turn an opened web link into a navigation route; we route links ourselves.
t=t.replace("</activity>", '<meta-data android:name="flutter_deeplinking_enabled" android:value="false"/><intent-filter><action android:name="android.intent.action.SEND"/><category android:name="android.intent.category.DEFAULT"/><data android:mimeType="text/plain"/></intent-filter>'
            '<intent-filter><action android:name="android.intent.action.SEND_MULTIPLE"/><category android:name="android.intent.category.DEFAULT"/><data android:mimeType="text/plain"/></intent-filter>'
            + _view_filter + '</activity>',1)
# App lock: fingerprint / face prompt
t=t.replace("<application",'<uses-permission android:name="android.permission.USE_BIOMETRIC"/><application',1)
t=t.replace("</application>", '<provider android:name=".VaultProvider" android:authorities="${applicationId}.vault" android:exported="false"/></application>')
t=t.replace("</application>", '<activity android:name=".PlaybackActivity" android:exported="false" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" android:launchMode="singleTop" android:supportsPictureInPicture="true" android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout"/><service android:name=".PlaybackService" android:foregroundServiceType="mediaPlayback" android:exported="false"><intent-filter><action android:name="androidx.media3.session.MediaSessionService"/></intent-filter></service></application>')
t=t.replace("<application",'<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/><application',1)
t=t.replace("<application",'<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/><application',1)
# Ringtones: set the system ringtone, and a per-contact ringtone
t=t.replace("<application",'<uses-permission android:name="android.permission.WRITE_SETTINGS"/><uses-permission android:name="android.permission.WRITE_CONTACTS"/><application',1)
# Scheduled downloads: exact alarm + re-arm after a reboot
t=t.replace("<application",'<uses-permission android:name="android.permission.USE_EXACT_ALARM"/><uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"/><uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/><application',1)
t=t.replace("<application",'<uses-permission android:name="android.permission.READ_MEDIA_AUDIO"/><uses-permission android:name="android.permission.READ_MEDIA_VIDEO"/><uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/><application',1)
t=t.replace("</application>",'<receiver android:name=".UpdateReceiver" android:exported="false"/></application>',1)
t=t.replace("</application>",'<receiver android:name=".PackageReplacedReceiver" android:exported="true"><intent-filter><action android:name="android.intent.action.MY_PACKAGE_REPLACED"/></intent-filter></receiver></application>',1)
t=t.replace("<application",'<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/><application',1)
t=t.replace("</application>",'<receiver android:name=".UpdateWatchReceiver" android:exported="false"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/></intent-filter></receiver></application>',1)
t=t.replace("</application>",'<receiver android:name=".AutoDownloadReceiver" android:exported="false"/><receiver android:name=".ScheduleReceiver" android:exported="false"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/></intent-filter></receiver></application>',1)
t=t.replace("</application>",'<provider android:name="androidx.core.content.FileProvider" android:authorities="${applicationId}.updates" android:exported="false" android:grantUriPermissions="true"><meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/update_paths"/></provider></application>')
(res/"xml").mkdir(exist_ok=True)
(res/"xml/update_paths.xml").write_text('<paths><cache-path name="updates" path="updates/"/></paths>')
for version in (26,33):
    folder=res/f"mipmap-anydpi-v{version}"
    folder.mkdir(exist_ok=True)
    mono='<monochrome android:drawable="@drawable/ibetoo_mono"/>' if version==33 else ''
    for name in ("ic_launcher","ic_launcher_round"):
        (folder/f"{name}.xml").write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@drawable/ibetoo_bg_grad"/><foreground android:drawable="@drawable/ibetoo_mark"/>'+mono+'</adaptive-icon>')
(res/"values").mkdir(exist_ok=True)
(res/"drawable").mkdir(exist_ok=True)
# Brand vectors made by tools/gen_brand.py: the 'ib' mark, its monochrome (themed icon) twin and the notification glyph.
for f in (ROOT/"android_overrides/icons/drawable").glob("*.xml"):
    shutil.copy(f, res/"drawable"/f.name)
# Launch screen (one splash only): the same mark as the launcher icon, centred, never stretched.
# Android 12+ draws the system splash from windowSplashScreen* (no extra delay, then the app appears);
# Android 9-11 show the window background below. Light theme: white window with the dark icon tile; dark theme: dark window.
(res/"values/ibetoo_colors.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><color name="ibetoo_bg">#5B4BFF</color><color name="ibetoo_splash_bg">#FFFFFF</color></resources>')
(res/"values-night").mkdir(exist_ok=True)
(res/"values-night/ibetoo_colors.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><color name="ibetoo_splash_bg">#0D0E13</color></resources>')
# drawable/ibetoo_splash_tile.xml (purple gradient tile + glyph) comes from android_overrides/icons via gen_brand.py
launch = ('<?xml version="1.0" encoding="utf-8"?><layer-list xmlns:android="http://schemas.android.com/apk/res/android">'
          '<item android:drawable="@color/ibetoo_splash_bg"/>'
          '<item android:gravity="center" android:width="96dp" android:height="96dp" android:drawable="@drawable/ibetoo_splash_tile"/></layer-list>')
for folder_name in ("drawable", "drawable-v21"):
    (res/folder_name).mkdir(exist_ok=True)
    (res/folder_name/"launch_background.xml").write_text(launch)
_launch_attrs = '<item name="android:windowBackground">@drawable/launch_background</item><item name="android:forceDarkAllowed">false</item>'
_normal_attrs = '<item name="android:windowBackground">?android:colorBackground</item>'
(res/"values/styles.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">'+_launch_attrs+'</style><style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">'+_normal_attrs+'</style></resources>')
(res/"values-night/styles.xml").write_text('<?xml version="1.0" encoding="utf-8"?><resources><style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">'+_launch_attrs+'</style><style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar">'+_normal_attrs+'</style></resources>')
_splash = ('<item name="android:windowSplashScreenBackground">@color/ibetoo_splash_bg</item><item name="android:windowSplashScreenAnimatedIcon">@drawable/ibetoo_mark</item>'
           '<item name="android:windowSplashScreenIconBackgroundColor">@color/ibetoo_bg</item>')
for _d, _p in (("values-v31","Theme.DeviceDefault.Light.NoActionBar"),("values-night-v31","Theme.DeviceDefault.NoActionBar")):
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

# Crash screen: shows the real error instead of only Android's generic dialog.
t=t.replace("</application>",'<provider android:name=".CrashInstaller" android:authorities="${applicationId}.crash" android:exported="false" android:initOrder="100"/><activity android:name=".CrashActivity" android:exported="false" android:process=":crash" android:theme="@android:style/Theme.DeviceDefault.NoActionBar"/></application>')

wa_pkgs = '<package android:name="com.whatsapp"/><package android:name="com.whatsapp.w4b"/><intent><action android:name="android.intent.action.SEND"/><data android:mimeType="*/*"/></intent>'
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
    # K: GeckoView (Firefox engine, arm64 only) from Mozilla's maven + helper extension assets
    if "geckoview-arm64-v8a" not in s:
        extra += """
dependencies {
    implementation("org.mozilla.geckoview:geckoview-arm64-v8a:%s")
}
// Newer androidx.core needs compileSdk 37 / AGP 9: keep the versions this project builds with.
configurations.all {
    resolutionStrategy {
        force("androidx.core:core:1.16.0")
        force("androidx.core:core-ktx:1.16.0")
    }
}
""" % GECKO
    g.write_text(s + extra, encoding="utf-8")
    print("patched", g)
    break
else:
    raise SystemExit("app/build.gradle(.kts) not found")

# K) Mozilla maven repository in the root Gradle file(s)
MOZ = 'maven { url = uri("https://maven.mozilla.org/maven2/") }'
for rn in ("build.gradle.kts",):
    rg = ANDROID / rn
    if rg.exists():
        rs = rg.read_text(encoding="utf-8")
        if "maven.mozilla.org" not in rs:
            if re.search(r"allprojects\s*\{\s*repositories\s*\{", rs):
                rs = re.sub(r"(allprojects\s*\{\s*repositories\s*\{)", lambda m: m.group(1) + "\n        " + MOZ, rs, count=1)
            else:
                rs += "\nallprojects {\n    repositories {\n        " + MOZ + "\n    }\n}\n"
            rg.write_text(rs, encoding="utf-8")
        print("mozilla maven added", rg)
# K) helper extension assets (WebExtension folder, loaded via resource://android/assets/ibetoo_helper/)
_ha = ROOT / "android_overrides/assets"
if _ha.exists():
    _dst = ANDROID / "app/src/main/assets"
    if _dst.exists():
        for _old in _dst.glob("ibetoo_helper"):
            shutil.rmtree(_old)
    shutil.copytree(_ha, _dst, dirs_exist_ok=True)
# K) keep rules for GeckoView JNI/reflection
_pg = ANDROID / "app/proguard-rules.pro"
_pgold = _pg.read_text(encoding="utf-8") if _pg.exists() else ""
if "org.mozilla.geckoview" not in _pgold:
    _pg.write_text(_pgold + "\n-keep class org.mozilla.geckoview.** { *; }\n-keep class org.mozilla.gecko.** { *; }\n-dontwarn org.mozilla.**\n", encoding="utf-8")
print("OK")
