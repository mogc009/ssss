import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';

/// Quality choices for batch downloads (playlists, channels, auto-download).
const kBatchOptions = <DownloadOption>[
  DownloadOption('أعلى جودة', false, 'bv*+ba/b'),
  DownloadOption('1080p', false, 'bv*[height<=1080]+ba/b[height<=1080]/b', null, 1080),
  DownloadOption('720p', false, 'bv*[height<=720]+ba/b[height<=720]/b', null, 720),
  DownloadOption('480p', false, 'bv*[height<=480]+ba/b[height<=480]/b', null, 480),
  DownloadOption('360p', false, 'bv*[height<=360]+ba/b[height<=360]/b', null, 360),
  DownloadOption('M4A · سريع', true, 'ba[ext=m4a]/ba/b', null, null, 'm4a', 0),
  DownloadOption('MP3 · 128K', true, 'ba/b', null, null, 'mp3', 128),
  DownloadOption('MP3 · 320K', true, 'ba/b', null, null, 'mp3', 320),
];

/// Rough size of one item of [seconds] in the chosen quality (video rates are typical averages).
int estimateBytes(int seconds, DownloadOption o) {
  final h = o.height;
  final int kbps;
  if (o.audio) {
    kbps = o.abr == 0 ? 128 : o.abr;
  } else if (h == null) {
    kbps = 5000;
  } else if (h >= 1080) {
    kbps = 3500;
  } else if (h >= 720) {
    kbps = 1800;
  } else if (h >= 480) {
    kbps = 900;
  } else {
    kbps = 500;
  }
  return (seconds * kbps * 1000 / 8).round();
}

/// A watched channel or playlist whose new uploads are downloaded by themselves.
class AutoSub {
  final String sid, url, title, thumbnail, label, error;
  final bool audio, wifiOnly, paused;
  final DateTime? lastCheck;
  final int lastNew, total;
  const AutoSub({
    required this.sid,
    required this.url,
    required this.title,
    required this.thumbnail,
    required this.label,
    required this.error,
    required this.audio,
    required this.wifiOnly,
    required this.paused,
    required this.lastCheck,
    required this.lastNew,
    required this.total,
  });

  factory AutoSub.fromMap(Map m) {
    final t = (m['lastCheck'] as num?)?.toInt() ?? 0;
    return AutoSub(
      sid: m['sid'].toString(),
      url: m['url'].toString(),
      title: (m['title'] ?? '').toString(),
      thumbnail: (m['thumbnail'] ?? '').toString(),
      label: (m['label'] ?? '').toString(),
      error: (m['error'] ?? '').toString(),
      audio: m['audio'] == true,
      wifiOnly: m['wifiOnly'] != false,
      paused: m['paused'] == true,
      lastCheck: t > 0 ? DateTime.fromMillisecondsSinceEpoch(t) : null,
      lastNew: (m['lastNew'] as num?)?.toInt() ?? 0,
      total: (m['total'] as num?)?.toInt() ?? 0,
    );
  }
}

class AutoDownloads {
  static const _m = MethodChannel('vidora/engine');

  static Future<List<AutoSub>> list() async {
    final raw = await _m.invokeListMethod<dynamic>('autoList') ?? const <dynamic>[];
    return raw.whereType<Map>().map(AutoSub.fromMap).toList();
  }

  static Future<bool> isWatched(String url) async => (await list()).any((s) => s.url == url);

  /// Starts watching; the newest [latest] uploads are downloaded right away, the rest count as already seen.
  static Future<void> add(String url, DownloadOption o, {required bool wifiOnly, int latest = 0}) =>
      _m.invokeMethod('autoAdd', {
        'url': url,
        'selector': o.selector,
        'label': o.label,
        'audio': o.audio,
        'afmt': o.afmt,
        'abr': o.abr,
        'wifiOnly': wifiOnly,
        'latest': latest,
      });

  static Future<void> remove(String sid) => _m.invokeMethod('autoRemove', {'sid': sid});
  static Future<void> pause(String sid, bool paused) => _m.invokeMethod('autoPause', {'sid': sid, 'paused': paused});
  static Future<void> wifiOnly(String sid, bool v) => _m.invokeMethod('autoWifi', {'sid': sid, 'wifiOnly': v});

  /// Runs one pass now. Returns how many downloads were queued.
  static Future<int> checkNow() async => await _m.invokeMethod<int>('autoCheck') ?? 0;
}
