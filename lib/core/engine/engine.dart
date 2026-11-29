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

  static Future<List<SearchItem>> search(String query) async {
    final s = await _m.invokeMethod<String>('search', {'query': query});
    final j = jsonDecode(s!) as Map<String, dynamic>;
    return ((j['entries'] as List?) ?? const [])
        .whereType<Map>()
        .map(SearchItem.fromJson)
        .where((e) => e.url.isNotEmpty)
        .toList();
  }

  static Future<void> download({required String id, required String url, required DownloadOption option}) =>
      _m.invokeMethod('download', {'id': id, 'url': url, 'selector': option.selector, 'audio': option.audio});

  static Future<void> cancel(String id) => _m.invokeMethod('cancel', {'id': id});
  static Future<void> open(String uri) => _m.invokeMethod('open', {'uri': uri});
  static Future<void> delete(String uri) => _m.invokeMethod('delete', {'uri': uri});
  static Future<String?> updateEngine() => _m.invokeMethod<String>('updateEngine');

  static Stream<EngineEvent> get progress =>
      _e.receiveBroadcastStream().map((e) => EngineEvent.fromMap(e as Map));
}
