import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'update_sheet.dart';

/// One published release that is newer than the installed app.
class UpdateInfo {
  final String tag;
  final int code;
  final String notes;
  final int size;
  final String url;
  final String? sha256;
  const UpdateInfo({required this.tag, required this.code, required this.notes, required this.size, required this.url, this.sha256});
}

/// Looks for new releases on GitHub and hands the APK to the native updater.
/// The repository is public, so no sign-in and no browser page are involved.
class UpdateService {
  static const _repo = String.fromEnvironment('RELEASE_REPO', defaultValue: 'mogc009/ssss');
  static const _installedCode = int.fromEnvironment('RELEASE_CODE');
  static const channel = MethodChannel('vidora/engine');

  /// Set when a newer release is known. Account and settings listen to this for a small badge.
  static final ValueNotifier<UpdateInfo?> available = ValueNotifier<UpdateInfo?>(null);

  /// Fetches the latest release. Returns null when the app is already current. Throws on network errors.
  static Future<UpdateInfo?> check() async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await http.getUrl(Uri.https('api.github.com', '/repos/$_repo/releases/latest'));
      req.headers.set('User-Agent', 'ibetoo');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw Exception('تعذر قراءة آخر إصدار (${res.statusCode})');
      final release = jsonDecode(await utf8.decoder.bind(res).join()) as Map;
      final tag = (release['tag_name'] ?? '').toString();
      final number = RegExp(r'^v1\.1\.(\d+)$').firstMatch(tag)?.group(1);
      if (number == null) return null;
      final code = 1000 + int.parse(number);
      if (code <= _installedCode) return null;
      final assets = (release['assets'] as List?) ?? const [];
      final asset = assets.whereType<Map>().firstWhere((a) => a['name'] == 'ibetoo.apk', orElse: () => const {});
      final url = (asset['browser_download_url'] ?? '').toString();
      if (url.isEmpty) return null;
      final digest = (asset['digest'] ?? '').toString();
      return UpdateInfo(
        tag: tag,
        code: code,
        notes: (release['body'] ?? '').toString().trim(),
        size: (asset['size'] as num?)?.toInt() ?? 0,
        url: url,
        sha256: digest.startsWith('sha256:') ? digest.substring(7) : null,
      );
    } finally {
      http.close(force: true);
    }
  }

  static Map<String, dynamic> _toJson(UpdateInfo i) =>
      {'tag': i.tag, 'code': i.code, 'notes': i.notes, 'size': i.size, 'url': i.url, 'sha': i.sha256};

  static UpdateInfo? _fromJson(Map m) {
    final code = (m['code'] as num?)?.toInt() ?? 0;
    if (code <= _installedCode) return null;
    return UpdateInfo(
      tag: (m['tag'] ?? '').toString(),
      code: code,
      notes: (m['notes'] ?? '').toString(),
      size: (m['size'] as num?)?.toInt() ?? 0,
      url: (m['url'] ?? '').toString(),
      sha256: m['sha']?.toString(),
    );
  }

  /// Quiet check at most once a day, run at app start. A known update is remembered, so the badge stays without network.
  static Future<void> maybeAutoCheck() async {
    try {
      unawaited(channel.invokeMethod('updateStatus')); // lets the native side drop an installed APK
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt('update_last_check') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      final saved = prefs.getString('update_info');
      if (saved != null) {
        final known = _fromJson(jsonDecode(saved) as Map);
        if (known == null) {
          await prefs.remove('update_info');
        } else {
          available.value = known;
        }
      }
      if (now - last < const Duration(hours: 6).inMilliseconds) return;
      final info = await check();
      await prefs.setInt('update_last_check', now);
      if (info == null) {
        await prefs.remove('update_info');
        available.value = null;
      } else {
        await prefs.setString('update_info', jsonEncode(_toJson(info)));
        available.value = info;
      }
    } catch (_) {
      // silent: never bother the person because of a failed background check
    }
  }

  /// Manual check (settings row). Returns a short message when there is nothing to show.
  static Future<String?> manualCheck(BuildContext context) async {
    try {
      final info = await check();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('update_last_check', DateTime.now().millisecondsSinceEpoch);
      available.value = info;
      if (info != null) await prefs.setString('update_info', jsonEncode(_toJson(info)));
      if (info == null) {
        await prefs.remove('update_info');
        return 'عندك أحدث إصدار ✅';
      }
      if (!context.mounted) return null;
      await showUpdateSheet(context, info);
      return null;
    } on SocketException {
      return 'مفيش اتصال بالإنترنت';
    } on TimeoutException {
      return 'الاتصال بطيء، جرب تاني';
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  static Future<void> start(UpdateInfo i) => channel.invokeMethod('updateStart', {'url': i.url, 'size': i.size, 'sha': i.sha256});
  static Future<void> cancel() => channel.invokeMethod('updateCancel');
  /// Opens Android's own confirm screen when the install is waiting for a tap.
  static Future<bool> confirm() async => (await channel.invokeMethod<bool>('updateConfirm')) ?? false;
  /// The classic installer screen, used when the silent PackageInstaller path stays quiet.
  static Future<void> fallbackInstall() => channel.invokeMethod('updateFallback');
  static Future<void> reset() => channel.invokeMethod('updateReset');
  static Future<String> install() async => (await channel.invokeMethod<String>('updateInstall')) ?? 'ok';

  static Future<NativeUpdateStatus> status() async {
    final m = await channel.invokeMapMethod<String, dynamic>('updateStatus') ?? const {};
    return NativeUpdateStatus(
      state: (m['state'] ?? 'idle').toString(),
      done: (m['done'] as num?)?.toInt() ?? 0,
      total: (m['total'] as num?)?.toInt() ?? 0,
      error: m['error']?.toString(),
      confirm: m['confirm'] == true,
    );
  }
}

class NativeUpdateStatus {
  final String state;
  final int done;
  final int total;
  final String? error;
  final bool confirm;
  const NativeUpdateStatus({required this.state, required this.done, required this.total, this.error, this.confirm = false});
  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0).toDouble() : null;
}
