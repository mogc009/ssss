import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class WatchHistory {
  static const key = 'last_watch_v1';
  static Future<void> save(String id, String title, Duration position) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode({'id': id, 'title': title, 'ms': position.inMilliseconds}));
  }
  static Future<Map<String,dynamic>?> read() async {
    final prefs = await SharedPreferences.getInstance();
    try { return jsonDecode(prefs.getString(key) ?? 'null') as Map<String,dynamic>?; }
    on FormatException { return null; }
  }
}
