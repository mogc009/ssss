import 'dart:convert';
import 'package:flutter/services.dart';

String fmtDuration(int? s) {
  if (s == null) return '';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

String fmtBytes(int? b) {
  if (b == null || b <= 0) return '';
  const u = ['B', 'KB', 'MB', 'GB'];
  double v = b.toDouble();
  int i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i < 2 ? 0 : 1)} ${u[i]}';
}

String rawError(Object e) => e is PlatformException ? (e.message ?? e.code) : e.toString();

/// Short Arabic explanation for the most common failures. The raw text is always shown below it.
String friendlyError(Object e) {
  final l = rawError(e).toLowerCase();
  if (l.contains('unable to resolve host') ||
      l.contains('network is unreachable') ||
      l.contains('failed to resolve') ||
      l.contains('timed out') ||
      l.contains('connection reset')) {
    return 'مفيش اتصال بالإنترنت أو الاتصال ضعيف';
  }
  if (l.contains('sign in to confirm') || l.contains('not a bot')) {
    return 'المنصة طلبت تأكيد إنك مش روبوت. كمّل التحقق على الموقع، وبعدها استورد cookies.txt لحسابك من الإعدادات';
  }
  if (l.contains('private video') || l.contains('login required')) return 'المحتوى خاص أو محتاج تسجيل دخول';
  if (l.contains('unsupported url')) return 'الرابط ده غير مدعوم';
  if (l.contains('video unavailable') || l.contains('not available') || l.contains('removed')) {
    return 'المحتوى غير متاح';
  }
  if (l.contains('http error 403') || l.contains('http error 429')) return 'الموقع رفض الطلب مؤقتًا. جرب بعد شوية أو حدّث المحرك';
  return 'تعذر تنفيذ العملية';
}

class DownloadOption {
  final String label;
  final bool audio;
  final String selector;
  final int? bytes;
  const DownloadOption(this.label, this.audio, this.selector, [this.bytes]);
}

class MediaInfo {
  final String url, title;
  final String? thumbnail, uploader;
  final int? duration;
  final List<DownloadOption> options;
  MediaInfo(this.url, this.title, this.thumbnail, this.uploader, this.duration, this.options);

  factory MediaInfo.fromJson(Map<String, dynamic> j, String url) {
    int? sizeOf(Map f) => ((f['filesize'] ?? f['filesize_approx']) as num?)?.toInt();
    final fmts = ((j['formats'] as List?) ?? const []).whereType<Map>().toList();

    int? bestAudio;
    final bestByHeight = <int, int?>{};
    for (final f in fmts) {
      final vc = f['vcodec'], ac = f['acodec'];
      final h = (f['height'] as num?)?.toInt();
      if (vc == 'none' && ac != 'none') {
        final s = sizeOf(f);
        if (s != null && (bestAudio == null || s > bestAudio)) bestAudio = s;
      } else if (h != null && vc != 'none') {
        final s = sizeOf(f);
        final cur = bestByHeight[h];
        if (!bestByHeight.containsKey(h) || (s != null && (cur == null || s > cur))) bestByHeight[h] = s;
      }
    }

    final heights = bestByHeight.keys.where((h) => h >= 144).toList()..sort((a, b) => b.compareTo(a));
    final opts = <DownloadOption>[
      for (final h in heights)
        DownloadOption(
          '${h}p',
          false,
          'bv*[height<=$h]+ba/b[height<=$h]/b',
          bestByHeight[h] == null ? null : bestByHeight[h]! + (bestAudio ?? 0),
        ),
      DownloadOption('MP3 صوت', true, 'ba/b', bestAudio),
    ];
    if (heights.isEmpty) {
      opts.insert(0, const DownloadOption('أفضل جودة', false, 'bv*+ba/b'));
    }

    return MediaInfo(
      url,
      (j['title'] ?? 'بدون عنوان').toString(),
      j['thumbnail']?.toString(),
      (j['uploader'] ?? j['channel'])?.toString(),
      (j['duration'] as num?)?.toInt(),
      opts,
    );
  }
}

class SearchItem {
  final String title, url;
  final String? thumbnail, uploader;
  final int? duration;
  SearchItem(this.title, this.url, this.thumbnail, this.uploader, this.duration);

  factory SearchItem.fromJson(Map j) {
    var url = (j['webpage_url'] ?? j['url'])?.toString() ?? '';
    final id = j['id']?.toString();
    if (!url.startsWith('http') && id != null) url = 'https://www.youtube.com/watch?v=$id';
    String? thumb = j['thumbnail']?.toString();
    final th = j['thumbnails'];
    if (thumb == null && th is List && th.isNotEmpty && th.last is Map) {
      thumb = (th.last as Map)['url']?.toString();
    }
    return SearchItem(
      (j['title'] ?? '').toString(),
      url,
      thumb,
      (j['uploader'] ?? j['channel'])?.toString(),
      (j['duration'] as num?)?.toInt(),
    );
  }
}

class PlaylistInfo {
  final String title;
  final List<SearchItem> entries;
  PlaylistInfo(this.title, this.entries);
}

class EngineEvent {
  final String id, type;
  final double progress;
  final int eta;
  final String? path, message;
  EngineEvent(this.id, this.type, this.progress, this.eta, this.path, this.message);

  factory EngineEvent.fromMap(Map m) => EngineEvent(
        m['id'].toString(),
        m['type'].toString(),
        (m['progress'] as num?)?.toDouble() ?? 0,
        (m['eta'] as num?)?.toInt() ?? 0,
        m['path']?.toString(),
        m['message']?.toString(),
      );
}

/// Thin Dart wrapper over the native yt-dlp/FFmpeg engine (see MainActivity.kt).
class Engine {
  static const _m = MethodChannel('vidora/engine');
  static const _e = EventChannel('vidora/progress');

  static Future<void> init() => _m.invokeMethod('init');

  static Future<MediaInfo> info(String url) async {
    final s = await _m.invokeMethod<String>('info', {'url': url});
    return MediaInfo.fromJson(jsonDecode(s!) as Map<String, dynamic>, url);
  }

  static List<SearchItem> _entries(Map<String, dynamic> j) => ((j['entries'] as List?) ?? const [])
      .whereType<Map>()
      .map(SearchItem.fromJson)
      .where((e) => e.url.isNotEmpty)
      .toList();

  static Future<List<SearchItem>> search(String query) async {
    final s = await _m.invokeMethod<String>('search', {'query': query});
    return _entries(jsonDecode(s!) as Map<String, dynamic>);
  }

  static Future<PlaylistInfo> playlist(String url) async {
    final s = await _m.invokeMethod<String>('search', {'query': url});
    final j = jsonDecode(s!) as Map<String, dynamic>;
    return PlaylistInfo((j['title'] ?? 'قائمة تشغيل').toString(), _entries(j));
  }

  static Future<void> download({
    required String id,
    required String url,
    required String title,
    required DownloadOption option,
  }) =>
      _m.invokeMethod('download', {
        'id': id,
        'url': url,
        'title': title,
        'selector': option.selector,
        'audio': option.audio,
      });

  static Future<void> cancel(String id) => _m.invokeMethod('cancel', {'id': id});
  static Future<void> discard(String id) => _m.invokeMethod('discard', {'id': id});
  static Future<void> open(String uri) => _m.invokeMethod('open', {'uri': uri});
  static Future<void> delete(String uri) => _m.invokeMethod('delete', {'uri': uri});
  static Future<String?> updateEngine() => _m.invokeMethod<String>('updateEngine');
  static Future<void> requestNotifications() => _m.invokeMethod('requestNotif');
  static Future<bool> isWifi() async => (await _m.invokeMethod<bool>('isWifi')) ?? true;

  static Future<String?> vaultAdd(String uri, String name) =>
      _m.invokeMethod<String>('vaultAdd', {'uri': uri, 'name': name});
  static Future<String?> vaultRestore(String path) => _m.invokeMethod<String>('vaultRestore', {'path': path});
  static Future<void> vaultDelete(String path) => _m.invokeMethod('vaultDelete', {'path': path});

  static Stream<EngineEvent> get progress =>
      _e.receiveBroadcastStream().map((e) => EngineEvent.fromMap(e as Map));
}
