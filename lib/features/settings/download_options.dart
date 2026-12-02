import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../update/update_service.dart';

/// Native-side options (download folder, speed limit, subtitles, cookies) and the in-app updater.
class NativeOptions {
  static const channel = MethodChannel('vidora/engine');

  static Future<Map<dynamic, dynamic>> load() async => (await channel.invokeMapMethod<dynamic, dynamic>('options')) ?? {};

  static Future<void> set(String name, [Object? value]) => channel.invokeMethod(name, value);

  /// Checks for a newer release and, if there is one, shows the in-app update sheet (no browser involved).
  /// Returns a message to show, or null when nothing needs to be said.
  static Future<String?> updateApp(BuildContext context) => UpdateService.manualCheck(context);
}
