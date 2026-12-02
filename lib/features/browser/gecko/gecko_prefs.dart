import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'gecko_engine.dart';
import 'gecko_scripts.dart';

/// Browser switches shared by the settings screen and the browser menu.
/// - ytInternal: YouTube links open the app's own pages (default on)
/// - ytClean: hide YouTube's own top bar and tabs inside the browser (default off)
/// - trackingProtection: Firefox tracking protection and the ad-blocking add-on (default on)
/// - httpsOnly: refuse plain http pages (default off)
class GeckoPrefs {
  GeckoPrefs._();

  static const _kInternal = 'yt_internal_pages';
  static const _kClean = 'yt_clean_ui';
  static const _kTracking = 'web_block_ads'; // same key the settings screen always used
  static const _kHttps = 'web_https_only';

  static final ytInternal = ValueNotifier<bool>(true);
  static final ytClean = ValueNotifier<bool>(false);
  static final trackingProtection = ValueNotifier<bool>(true);
  static final httpsOnly = ValueNotifier<bool>(false);
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    ytInternal.value = p.getBool(_kInternal) ?? true;
    ytClean.value = p.getBool(_kClean) ?? false;
    trackingProtection.value = p.getBool(_kTracking) ?? true;
    httpsOnly.value = p.getBool(_kHttps) ?? false;
    _loaded = true;
  }

  static Future<bool>? _boot;

  /// Starts the engine and sends it the saved switches. Safe to call from every tab.
  static Future<bool> boot({bool retry = false}) {
    if (retry && !GeckoEngine.I.ready) _boot = null;
    return _boot ??= () async {
      await load();
      final ok = await GeckoEngine.I.init(adblock: trackingProtection.value, retry: retry);
      if (ok) await applyAll();
      return ok;
    }();
  }

  /// Sends the saved switches to the engine (after it started) and registers the optional scripts.
  static Future<void> applyAll() async {
    await load();
    final g = GeckoEngine.I;
    await g.setSettings(trackingProtection: trackingProtection.value, httpsOnly: httpsOnly.value);
    await _applyClean();
  }

  static Future<void> _applyClean() async {
    final g = GeckoEngine.I;
    if (ytClean.value) {
      await g.registerScripts([youtubeCleanScript()]);
    } else {
      await g.unregisterScript(kScriptYtClean);
    }
  }

  static Future<void> setYtInternal(bool v) async {
    ytInternal.value = v;
    (await SharedPreferences.getInstance()).setBool(_kInternal, v);
  }

  static Future<void> setYtClean(bool v) async {
    ytClean.value = v;
    (await SharedPreferences.getInstance()).setBool(_kClean, v);
    if (GeckoEngine.I.ready) await _applyClean();
  }

  static Future<void> setTracking(bool v) async {
    trackingProtection.value = v;
    (await SharedPreferences.getInstance()).setBool(_kTracking, v);
    if (GeckoEngine.I.ready) await GeckoEngine.I.setSettings(trackingProtection: v, httpsOnly: httpsOnly.value);
  }

  static Future<void> setHttpsOnly(bool v) async {
    httpsOnly.value = v;
    (await SharedPreferences.getInstance()).setBool(_kHttps, v);
    if (GeckoEngine.I.ready) await GeckoEngine.I.setSettings(trackingProtection: trackingProtection.value, httpsOnly: v);
  }
}
