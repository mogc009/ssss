import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Native-side options (download folder, speed limit, subtitles, cookies) and the in-app updater.
class NativeOptions {
  static const channel = MethodChannel('vidora/engine');

  static Future<Map<dynamic, dynamic>> load() async => (await channel.invokeMapMethod<dynamic, dynamic>('options')) ?? {};

  static Future<void> set(String name, [Object? value]) => channel.invokeMethod(name, value);

  /// Checks GitHub Releases and, after confirmation, downloads and installs the update.
  /// Returns a message to show, or null when nothing needs to be said.
  static Future<String?> updateApp(BuildContext context) async {
    const repo = String.fromEnvironment('RELEASE_REPO');
    const code = int.fromEnvironment('RELEASE_CODE');
    if (repo.isEmpty) return 'رابط الإصدار بيتحدد عند البناء من GitHub';
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await http.getUrl(Uri.https('api.github.com', '/repos/$repo/releases/latest'));
      req.headers.set('User-Agent', 'ibetoo');
      final res = await req.close();
      if (res.statusCode == 404 || res.statusCode == 401 || res.statusCode == 403) {
        // The release list is private, so the app cannot read it without signing in: hand over to the browser.
        if (!context.mounted) return null;
        final open = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('افتح صفحة التحديث'),
            content: const Text('التحديث هيتنزل من صفحة الإصدارات. نزّل أحدث ملف ibetoo.apk وثبّته فوق النسخة الحالية، وبياناتك هتفضل زي ما هي.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقًا')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('افتح الصفحة')),
            ],
          ),
        );
        if (open == true) await channel.invokeMethod('web', 'https://github.com/$repo/releases/latest');
        return null;
      }
      if (res.statusCode != 200) throw Exception('تعذر الوصول للإصدار المنشور (${res.statusCode})');
      final release = jsonDecode(await utf8.decoder.bind(res).join()) as Map;
      final tag = release['tag_name'] as String;
      final number = RegExp(r'^v1\.1\.(\d+)$').firstMatch(tag)?.group(1);
      if (number == null || 1000 + int.parse(number) <= code) return 'عندك أحدث إصدار متاح ✅';
      // One APK serves every supported phone.
      const file = 'ibetoo.apk';
      final url = 'https://github.com/$repo/releases/download/$tag/$file';
      if (!(release['assets'] as List).any((a) => a['browser_download_url'] == url)) throw Exception('ملف التحديث غير متاح');
      if (!context.mounted) return null;
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('تحديث ibetoo إلى $tag'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقًا')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تنزيل وتثبيت')),
          ],
        ),
      );
      if (yes == true) {
        await channel.invokeMethod('fetchUpdate', url);
        await channel.invokeMethod('installUpdate');
      }
      return null;
    } catch (e) {
      return e is PlatformException ? (e.message ?? e.code) : e.toString();
    } finally {
      http.close(force: true);
    }
  }
}
