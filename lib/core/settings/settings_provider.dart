import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  final ThemeMode themeMode;
  final String palette; // purple (default) | gold
  final int maxConcurrent;
  static const shortsDataSaverKey = 'shorts_save_data';
  final bool wifiOnly;
  final bool shortsDataSaver;
  final String quality; // 1080 | 720 | 480 | 360 | audio | best
  final bool quickShare; // start downloading right after sharing a link
  final String quickWifi; // quality used by quick share on Wi-Fi
  final String quickMobile; // quality used by quick share on mobile data
  final bool adBlock; // in-app browser: block ads, pop-ups and trackers

  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.palette = 'purple',
    this.maxConcurrent = 3,
    this.wifiOnly = false,
    this.shortsDataSaver = true,
    this.quality = '720',
    this.quickShare = false,
    this.quickWifi = '720',
    this.quickMobile = 'audio',
    this.adBlock = true,
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? palette,
    int? maxConcurrent,
    bool? wifiOnly,
    bool? shortsDataSaver,
    String? quality,
    bool? quickShare,
    String? quickWifi,
    String? quickMobile,
    bool? adBlock,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        palette: palette ?? this.palette,
        maxConcurrent: maxConcurrent ?? this.maxConcurrent,
        wifiOnly: wifiOnly ?? this.wifiOnly,
        shortsDataSaver: shortsDataSaver ?? this.shortsDataSaver,
        quality: quality ?? this.quality,
        quickShare: quickShare ?? this.quickShare,
        quickWifi: quickWifi ?? this.quickWifi,
        quickMobile: quickMobile ?? this.quickMobile,
        adBlock: adBlock ?? this.adBlock,
      );
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier() : super(const AppSettings()) {
    ready = _load();
  }

  late final Future<void> ready;
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final tm = p.getString('theme_mode');
    state = AppSettings(
      themeMode: ThemeMode.values.firstWhere((m) => m.name == tm, orElse: () => ThemeMode.dark),
      palette: p.getString('palette') == 'gold' ? 'gold' : 'purple', // saved 'gold' is kept; no saved value => purple default
      maxConcurrent: p.getInt('max_concurrent') ?? 3,
      wifiOnly: p.getBool('wifi_only') ?? false,
      shortsDataSaver: p.getBool(AppSettings.shortsDataSaverKey) ?? true,
      quality: p.getString('quality') ?? '720',
      quickShare: p.getBool('quick_share') ?? false,
      quickWifi: p.getString('quick_wifi') ?? '720',
      quickMobile: p.getString('quick_mobile') ?? 'audio',
      adBlock: p.getBool('web_block_ads') ?? true,
    );
  }

  Future<void> setTheme(ThemeMode m) async {
    state = state.copyWith(themeMode: m);
    (await SharedPreferences.getInstance()).setString('theme_mode', m.name);
  }

  Future<void> setPalette(String v) async {
    state = state.copyWith(palette: v);
    (await SharedPreferences.getInstance()).setString('palette', v);
  }

  Future<void> setMaxConcurrent(int v) async {
    state = state.copyWith(maxConcurrent: v.clamp(1, 8));
    (await SharedPreferences.getInstance()).setInt('max_concurrent', state.maxConcurrent);
  }

  Future<void> setWifiOnly(bool v) async {
    state = state.copyWith(wifiOnly: v);
    (await SharedPreferences.getInstance()).setBool('wifi_only', v);
  }

  Future<void> setShortsDataSaver(bool enabled) async {
    state = state.copyWith(shortsDataSaver: enabled);
    (await SharedPreferences.getInstance()).setBool(AppSettings.shortsDataSaverKey, enabled);
  }

  Future<void> setQuality(String q) async {
    state = state.copyWith(quality: q);
    (await SharedPreferences.getInstance()).setString('quality', q);
  }

  Future<void> setQuickShare(bool v) async {
    state = state.copyWith(quickShare: v);
    (await SharedPreferences.getInstance()).setBool('quick_share', v);
  }

  Future<void> setQuickWifi(String q) async {
    state = state.copyWith(quickWifi: q);
    (await SharedPreferences.getInstance()).setString('quick_wifi', q);
  }

  Future<void> setAdBlock(bool v) async {
    state = state.copyWith(adBlock: v);
    (await SharedPreferences.getInstance()).setBool('web_block_ads', v);
  }

  Future<void> setQuickMobile(String q) async {
    state = state.copyWith(quickMobile: q);
    (await SharedPreferences.getInstance()).setString('quick_mobile', q);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) => SettingsNotifier());
