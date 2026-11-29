import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  final ThemeMode themeMode;
  final int maxConcurrent;
  final bool wifiOnly;
  final String quality; // 1080 | 720 | 480 | 360 | audio | best

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.maxConcurrent = 2,
    this.wifiOnly = false,
    this.quality = '720',
  });

  AppSettings copyWith({ThemeMode? themeMode, int? maxConcurrent, bool? wifiOnly, String? quality}) => AppSettings(
        themeMode: themeMode ?? this.themeMode,
        maxConcurrent: maxConcurrent ?? this.maxConcurrent,
        wifiOnly: wifiOnly ?? this.wifiOnly,
        quality: quality ?? this.quality,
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
      themeMode: ThemeMode.values.firstWhere((m) => m.name == tm, orElse: () => ThemeMode.system),
      maxConcurrent: p.getInt('max_concurrent') ?? 2,
      wifiOnly: p.getBool('wifi_only') ?? false,
      quality: p.getString('quality') ?? '720',
    );
  }

  Future<void> setTheme(ThemeMode m) async {
    state = state.copyWith(themeMode: m);
    (await SharedPreferences.getInstance()).setString('theme_mode', m.name);
  }

  Future<void> setMaxConcurrent(int v) async {
    state = state.copyWith(maxConcurrent: v.clamp(1, 4));
    (await SharedPreferences.getInstance()).setInt('max_concurrent', state.maxConcurrent);
  }

  Future<void> setWifiOnly(bool v) async {
    state = state.copyWith(wifiOnly: v);
    (await SharedPreferences.getInstance()).setBool('wifi_only', v);
  }

  Future<void> setQuality(String q) async {
    state = state.copyWith(quality: q);
    (await SharedPreferences.getInstance()).setString('quality', q);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) => SettingsNotifier());
