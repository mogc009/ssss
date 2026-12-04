import 'media_search_request.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../diagnostics/logger.dart';
import '../safety/adult_guard.dart';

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

/// Maps the native update status enum to a readable Arabic message.
/// ALREADY_UP_TO_DATE is a success state, not an error.
String friendlyUpdate(String? status) {
  final s = (status ?? '').toUpperCase();
  if (s.contains('ALREADY')) return 'المحرك محدّث بالفعل ✅ مفيش تحديث جديد';
  if (s == 'DONE') return 'تم تحديث المحرك بنجاح ✅';
  if (s.isEmpty) return 'المحرك محدّث ✅';
  return 'حالة المحرك: $status';
}

/// Update failures are actionable; raw transport and package errors stay out of the UI.
String engineUpdateError(Object error) {
  final raw = rawError(error).toLowerCase();
  final reason = switch (raw) {
    final value when value.contains('engine update busy') => 'التحديث أو التحميل شغّال. جرّب بعد ما يخلص.',
    final value when failKind(value) == FailKind.space => 'المساحة مش كفاية. فضّي مساحة وجرّب تاني.',
    final value when failKind(value) == FailKind.network || value.contains('http error') =>
      'المصدر مش متاح دلوقتي. راجع الاتصال وجرّب بعد شوية.',
    final value when value.contains('checksum') || value.contains('self-check') || value.contains('verification') =>
      'النسخة الجديدة ماعدّتش الفحص. جرّب التحديث لاحقًا.',
    _ => 'التحديث ماكملش. جرّب بعد شوية.',
  };
  return '$reason المحرك الحالي ما اتغيّرش.';
}

enum FailKind { space, format, network, login, other }

FailKind failKind(String? raw) {
  final l = (raw ?? '').toLowerCase();
  if (l.contains('no space left') || l.contains('enospc') || l.contains('not enough space') || l.contains('disk full')) {
    return FailKind.space;
  }
  if (l.contains('requested format is not available') ||
      l.contains('format is not available') ||
      l.contains('no video formats found') ||
      l.contains('requested format not available')) {
    return FailKind.format;
  }
  if (l.contains('sign in to confirm') ||
      l.contains('not a bot') ||
      l.contains('login required') ||
      l.contains('private video') ||
      l.contains('cookies')) {
    return FailKind.login;
  }
  if (l.contains('unable to resolve host') ||
      l.contains('no address associated') ||
      l.contains('errno 7') ||
      l.contains('unknownhostexception') ||
      l.contains('name or service not known') ||
      l.contains('name resolution') ||
      l.contains('network is unreachable') ||
      l.contains('failed to resolve') ||
      l.contains('timed out') ||
      l.contains('connection reset') ||
      l.contains('connection refused') ||
      l.contains('software caused connection abort') ||
      l.contains('unable to download') ||
      l.contains('read error') ||
      l.contains('http error 5')) {
    return FailKind.network;
  }
  return FailKind.other;
}

/// Short Arabic explanation for the most common failures. The raw text is always shown below it.
String friendlyError(Object e) {
  if (e is AdultBlockedException) return 'ممنوع: المحتوى ده محظور في التطبيق';
  final raw = rawError(e);
  DiagLog.add('engine', raw);
  final l = raw.toLowerCase();
  switch (failKind(raw)) {
    case FailKind.space:
      return 'المساحة خلصت على الجهاز';
    case FailKind.format:
      return 'الجودة اللي اخترتها مبقتش متاحة';
    case FailKind.network:
      return 'مفيش اتصال بالإنترنت أو الاتصال ضعيف';
    case FailKind.login:
      if (l.contains('private video') || l.contains('login required')) return 'المحتوى خاص أو محتاج تسجيل دخول';
      return 'المنصة طلبت تأكيد إنك مش روبوت. كمّل التحقق على الموقع، وبعدها استورد cookies.txt لحسابك من الإعدادات';
    case FailKind.other:
      break;
  }
  if (l.contains('unviewable')) return 'القائمة دي (ميكس يوتيوب) مش بتتفتح كقائمة. افتح أي فيديو منها';
  if (l.contains('unsupported url')) return 'الرابط ده مش شغال معانا أو مفيهوش فيديو';
  if (l.contains('http error 404') || l.contains('does not exist')) return 'الرابط ده مش موجود (اتمسح أو اتكتب غلط)';
  if (l.contains('drm')) return 'المحتوى ده محمي ومينفعش يتحمل';
  if (l.contains('geo') && l.contains('restrict')) return 'المحتوى ده محجوب في بلدك';
  if (l.contains('confirm your age') || l.contains('age-restricted')) return 'المحتوى ده مقيد بالعمر ومحتاج تسجيل دخول';
  if (l.contains('premieres in') || l.contains('live event will begin')) return 'الفيديو ده لسه منزلش';
  if (l.contains('video unavailable') || l.contains('not available') || l.contains('removed')) {
    return 'المحتوى غير متاح';
  }
  if (l.contains('http error 403') || l.contains('http error 429')) return 'الموقع رفض الطلب مؤقتًا. جرب بعد شوية أو حدّث المحرك';
  return 'تعذر تنفيذ العملية';
}

/// Practical next steps shown under a failure.
List<String> problemTips(Object e) {
  switch (failKind(rawError(e))) {
    case FailKind.network:
      return const ['اتأكد إن النت شغال', 'جرب تبدل بين الواي فاي وبيانات الموبايل'];
    case FailKind.login:
      return const ['افتح الرابط في المتصفح وأكمل التحقق', 'استورد ملف cookies.txt من الإعدادات'];
    case FailKind.space:
      return const ['فضّي مساحة على الجهاز', 'نظّف مساحة التطبيق من الإعدادات'];
    case FailKind.format:
      return const ['اختار جودة تانية من القائمة'];
    case FailKind.other:
      return const ['اتأكد إن الرابط بيفتح في المتصفح', 'حدّث محرك التحميل من الإعدادات', 'جرب تنسخ الرابط من زر «مشاركة» تاني'];
  }
}

class DownloadOption {
  final String label;
  final bool audio;
  final String selector;
  final int? bytes;
  final int? height;
  final String afmt; // mp3 | m4a (audio only)
  final int abr; // audio bitrate in kbps, 0 = best
  /// Most format selectors may mux or transcode, so a byte count is usually an estimate.
  final bool bytesExact;
  const DownloadOption(this.label, this.audio, this.selector, [this.bytes, this.height, this.afmt = 'mp3', this.abr = 0])
      : bytesExact = false;
  const DownloadOption.withSize(this.label, this.audio, this.selector,
      {required this.bytes, required this.bytesExact, this.height, this.afmt = 'mp3', this.abr = 0});

  /// Builds an option from a stored quality preference without needing to analyse the link first.
  static DownloadOption forQuality(String q) {
    switch (q) {
      case 'audio':
        return const DownloadOption('MP3 · 128K', true, 'ba/b', null, null, 'mp3', 128);
      case 'best':
        return const DownloadOption('أفضل جودة', false, 'bv*+ba/b');
      default:
        final h = int.tryParse(q) ?? 720;
        return DownloadOption('${h}p', false, 'bv*[height<=$h]+ba/b[height<=$h]/b', null, h);
    }
  }
}

/// Largest video option that fits under [cap] bytes (options without a known size are skipped).
DownloadOption? pickWithin(List<DownloadOption> opts, int cap) {
  DownloadOption? best;
  for (final o in opts) {
    if (o.audio || o.bytes == null || o.bytes! > cap) continue;
    if (best == null || (o.height ?? 0) > (best.height ?? 0)) best = o;
  }
  return best;
}

DownloadOption? smallestVideo(List<DownloadOption> opts) {
  DownloadOption? best;
  for (final o in opts) {
    if (o.audio) continue;
    if (best == null) {
      best = o;
      continue;
    }
    if (o.bytes != null && best.bytes != null) {
      if (o.bytes! < best.bytes!) best = o;
    } else if ((o.height ?? 0) < (best.height ?? 0)) {
      best = o;
    }
  }
  return best;
}

DownloadOption? bestVideo(List<DownloadOption> opts) {
  DownloadOption? best;
  for (final o in opts) {
    if (o.audio) continue;
    if (best == null || (o.height ?? 0) > (best.height ?? 0)) best = o;
  }
  return best;
}

/// Sensible default for a phone: the biggest option up to 480p, otherwise the smallest one.
DownloadOption? mobileBest(List<DownloadOption> opts) {
  DownloadOption? best;
  for (final o in opts) {
    if (o.audio || o.height == null || o.height! > 480) continue;
    if (best == null || o.height! > best.height!) best = o;
  }
  return best ?? smallestVideo(opts);
}

class PostItem {
  final int index;
  final String title;
  final String? thumbnail;
  final bool video;
  final int? bytes;
  final String ext;
  const PostItem({required this.index, required this.title, this.thumbnail, required this.video, this.bytes, this.ext = ''});
}

class Preview {
  final String url;
  final Map<String, String> headers;
  final bool hls;
  const Preview(this.url, this.headers, this.hls);
}

class MediaInfo {
  final String url, title;
  final String? thumbnail, uploader;
  final int? duration;
  final List<DownloadOption> options;
  final List<PostItem> items;
  final Preview? preview;
  MediaInfo(this.url, this.title, this.thumbnail, this.uploader, this.duration, this.options,
      {this.items = const [], this.preview});

  static MediaInfo _post(Map<String, dynamic> j, String url, List<Map> entries) {
    const imageExt = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'};
    final items = <PostItem>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final ext = (e['ext'] ?? '').toString().toLowerCase();
      final vc = e['vcodec']?.toString();
      final isImage = imageExt.contains(ext) && (vc == null || vc == 'none');
      String? thumb = e['thumbnail']?.toString();
      final th = e['thumbnails'];
      if (thumb == null && th is List && th.isNotEmpty && th.last is Map) {
        thumb = (th.last as Map)['url']?.toString();
      }
      if (thumb == null && isImage) thumb = e['url']?.toString();
      items.add(PostItem(
        index: i + 1,
        title: (e['title'] ?? 'عنصر ${i + 1}').toString(),
        thumbnail: thumb,
        video: !isImage,
        bytes: ((e['filesize'] ?? e['filesize_approx']) as num?)?.toInt(),
        ext: ext,
      ));
    }
    return MediaInfo(
      url,
      (j['title'] ?? 'منشور').toString(),
      items.isEmpty ? null : items.first.thumbnail,
      (j['uploader'] ?? j['channel'])?.toString(),
      null,
      const [DownloadOption('الأصلي', false, 'b')],
      items: items,
    );
  }

  static Preview? _pickPreview(List<Map> fmts, Map? topHeaders) {
    Preview? best;
    var bestScore = -1000;
    for (final f in fmts) {
      final u = f['url']?.toString();
      final vc = f['vcodec']?.toString();
      final ac = f['acodec']?.toString();
      final proto = (f['protocol'] ?? '').toString();
      if (u == null || !u.startsWith('http')) continue;
      if (vc == null || vc == 'none' || ac == null || ac == 'none') continue;
      final hls = proto.contains('m3u8');
      if (!hls && !proto.startsWith('http')) continue;
      final h = (f['height'] as num?)?.toInt() ?? 0;
      var score = 100 - (h - 400).abs() ~/ 10;
      if (hls) score -= 40;
      if (score > bestScore) {
        final raw = (f['http_headers'] as Map?) ?? topHeaders;
        final headers = <String, String>{};
        if (raw != null) {
          raw.forEach((k, v) => headers[k.toString()] = v.toString());
        }
        best = Preview(u, headers, hls);
        bestScore = score;
      }
    }
    return best;
  }

  factory MediaInfo.fromJson(Map<String, dynamic> j, String url) {
    final fmts = ((j['formats'] as List?) ?? const []).whereType<Map>().toList();
    final entries = ((j['entries'] as List?) ?? const []).whereType<Map>().toList();
    if (entries.isNotEmpty && fmts.isEmpty) return _post(j, url, entries);

    final dur = (j['duration'] as num?)?.toInt();
    int? sizeOf(Map f) {
      for (final field in ['filesize', 'filesize_approx']) {
        final s = (f[field] as num?)?.toInt();
        if (s != null && s > 0) return s;
      }
      final tbr = (f['tbr'] as num?)?.toDouble();
      if (tbr != null && tbr.isFinite && dur != null && tbr > 0 && dur > 0) return (tbr * dur * 125).round();
      return null;
    }

    int? bestAudio, bestM4a;
    final bestByHeight = <int, ({int? size, bool muxed})>{};
    for (final f in fmts) {
      final vc = f['vcodec'], ac = f['acodec'];
      final h = (f['height'] as num?)?.toInt();
      if (vc == 'none' && ac != 'none') {
        final s = sizeOf(f);
        if (s != null && (bestAudio == null || s > bestAudio)) bestAudio = s;
        if (s != null && f['ext'] == 'm4a' && (bestM4a == null || s > bestM4a)) bestM4a = s;
      } else if (h != null && vc != 'none') {
        final s = sizeOf(f);
        final cur = bestByHeight[h];
        if (cur == null || (s != null && (cur.size == null || s > cur.size!))) {
          bestByHeight[h] = (size: s, muxed: ac != null && ac != 'none');
        }
      }
    }

    // The byte count is exact only for a single already-muxed HTTP source.
    final only = fmts.length == 1 ? fmts.single : const <String, Object?>{};
    final exact = (only['filesize'] as num?)?.toInt();
    final exactHeight = exact != null &&
            exact > 0 &&
            only['vcodec'] != null &&
            only['vcodec'] != 'none' &&
            only['acodec'] != null &&
            only['acodec'] != 'none' &&
            const {'http', 'https'}.contains(only['protocol'])
        ? (only['height'] as num?)?.toInt()
        : null;
    final heights = bestByHeight.keys.where((h) => h >= 144).toList()..sort((a, b) => b.compareTo(a));
    final opts = <DownloadOption>[
      for (final h in heights)
        DownloadOption.withSize(
          '${h}p',
          false,
          'bv*[height<=$h]+ba/b[height<=$h]/b',
          bytes: bestByHeight[h]!.size == null
              ? null
              : bestByHeight[h]!.size! + (bestByHeight[h]!.muxed ? 0 : bestAudio ?? 0),
          bytesExact: h == exactHeight,
          height: h,
        ),
      DownloadOption('M4A · سريع', true, 'ba[ext=m4a]/ba/b', bestM4a ?? bestAudio, null, 'm4a', 0),
      DownloadOption('MP3 · 128K', true, 'ba/b', dur == null || dur <= 0 ? null : dur * 16000, null, 'mp3', 128),
      DownloadOption('MP3 · 320K', true, 'ba/b', dur == null || dur <= 0 ? null : dur * 40000, null, 'mp3', 320),
    ];
    if (heights.isEmpty) {
      opts.insert(0, const DownloadOption('أفضل جودة', false, 'bv*+ba/b'));
    }

    return MediaInfo(
      url,
      (j['title'] ?? 'بدون عنوان').toString(),
      j['thumbnail']?.toString(),
      (j['uploader'] ?? j['channel'])?.toString(),
      dur,
      opts,
      preview: _pickPreview(fmts, j['http_headers'] as Map?),
    );
  }
}

class SearchItem {
  final String title, url;
  final String? thumbnail, uploader;
  final int? duration;

  /// video | short | playlist (search results can be any of them).
  final String kind;

  /// Playlists: how many videos (as YouTube writes it) and the link of its first video.
  final String? count, firstUrl;
  SearchItem(this.title, this.url, this.thumbnail, this.uploader, this.duration, {this.kind = 'video', this.count, this.firstUrl});

  bool get isPlaylist => kind == 'playlist';
  bool get isShort => kind == 'short';

  factory SearchItem.fromJson(Map j) {
    var url = (j['webpage_url'] ?? j['url'])?.toString() ?? '';
    final id = j['id']?.toString();
    if (!url.startsWith('http') && id != null) url = 'https://www.youtube.com/watch?v=$id';
    String? thumb = j['thumbnail']?.toString();
    if (thumb != null && thumb.isEmpty) thumb = null;
    final th = j['thumbnails'];
    if (thumb == null && th is List && th.isNotEmpty && th.last is Map) {
      thumb = (th.last as Map)['url']?.toString();
    }
    if (thumb == null && id != null && j['kind']?.toString() != 'playlist' && url.contains('youtube.com')) thumb = 'https://i.ytimg.com/vi/$id/mqdefault.jpg';
    final d = (j['duration'] as num?)?.toInt();
    final kind = switch (j['kind']?.toString()) {
      'playlist' => 'playlist',
      'short' => 'short',
      _ => 'video',
    };
    final first = j['first']?.toString() ?? '';
    final count = j['count']?.toString() ?? '';
    return SearchItem(
      (j['title'] ?? '').toString(),
      url,
      thumb,
      (j['uploader'] ?? j['channel'])?.toString(),
      (d == null || d <= 0) ? null : d,
      kind: kind,
      count: count.isEmpty ? null : count,
      firstUrl: first.isEmpty ? null : 'https://www.youtube.com/watch?v=$first',
    );
  }
}

class StreamQuality {
  final int height;
  final bool muxed;
  final String url, audioUrl;
  final Map<String, String> headers;
  const StreamQuality(this.height, this.muxed, {this.url = '', this.audioUrl = '', this.headers = const {}});
}

class AudioTrackInfo {
  final String id, name;
  final bool isDefault;
  const AudioTrackInfo(this.id, this.name, this.isDefault);
}

class PreviewStream {
  final String url;
  final Map<String, String> headers;
  final int height;
  final List<StreamQuality> qualities;
  final List<AudioTrackInfo> audioTracks;
  const PreviewStream(this.url, this.headers, {this.height = 0, this.qualities = const [], this.audioTracks = const []});

  static PreviewStream fromInfo(Map<String, dynamic> r) {
    final stream = r['stream']?.toString() ?? '';
    if (stream.isEmpty) throw Exception('مفيش مسار للمعاينة');
    final ua = r['ua']?.toString() ?? '';
    final ref = r['referer']?.toString() ?? '';
    final qs = <StreamQuality>[
      for (final q in (r['qualities'] as List? ?? const []))
        if (q is Map) StreamQuality((q['height'] as num?)?.toInt() ?? 0, q['muxed'] == true, url: q['url']?.toString() ?? '', audioUrl: q['audioUrl']?.toString() ?? '', headers: {
          if (q['ua'] is String && q['ua'] != '') 'User-Agent': q['ua'] as String,
          if (q['referer'] is String && q['referer'] != '') 'Referer': q['referer'] as String,
        }),
    ];
    final ts = <AudioTrackInfo>[
      for (final t in (r['audioTracks'] as List? ?? const []))
        if (t is Map) AudioTrackInfo('${t['id'] ?? ''}', '${t['name'] ?? ''}', t['isDefault'] == true),
    ];
    return PreviewStream(stream, {if (ua.isNotEmpty) 'User-Agent': ua, if (ref.isNotEmpty) 'Referer': ref},
        height: (r['height'] as num?)?.toInt() ?? 0, qualities: qs, audioTracks: ts);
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

class ScheduleEntry {
  final String sid;
  final DateTime at;
  final List<String> ids;
  const ScheduleEntry(this.sid, this.at, this.ids);
  factory ScheduleEntry.fromMap(Map m) => ScheduleEntry(
        m['sid'].toString(),
        DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        ((m['ids'] as List?) ?? const []).map((e) => e.toString()).toList(),
      );
}

class StatusFile {
  final String uri, name, mime;
  final int modified, size;
  const StatusFile(this.uri, this.name, this.mime, this.modified, this.size);
  bool get video => mime.startsWith('video');
  factory StatusFile.fromMap(Map m) => StatusFile(
        m['uri'].toString(),
        (m['name'] ?? '').toString(),
        (m['mime'] ?? '').toString(),
        (m['modified'] as num?)?.toInt() ?? 0,
        (m['size'] as num?)?.toInt() ?? 0,
      );
}

Map<String, dynamic> _parseJson(String s) => jsonDecode(s) as Map<String, dynamic>;

class _CachedInfo {
  final Future<MediaInfo> future;
  final DateTime at;
  _CachedInfo(this.future, this.at);
}

class _CachedSearch {
  final List<SearchItem> items;
  final DateTime at;
  _CachedSearch(this.items, this.at);
}

typedef _PlaybackKey = (String, int);

class _PlaybackRequest {
  final String id;
  final Set<PlaybackLookup> owners = {};
  late final Future<PreviewStream> result;
  bool keepResult = true;
  bool complete = false;
  _PlaybackRequest(this.id);
}

/// Owns one subscription to a stream request shared by watch pages and Shorts.
class PlaybackLookup {
  static int _next = 0;
  static final _pending = <(_PlaybackKey, bool), _PlaybackRequest>{};
  static final _ready = <_PlaybackKey, (PreviewStream, DateTime)>{};
  final String id = 'playback-${DateTime.now().microsecondsSinceEpoch}-${_next++}';
  final _cancelled = Completer<void>();
  (_PlaybackKey, bool)? _key;
  _PlaybackRequest? _request;

  static String _pageKey(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final parts = uri.pathSegments;
    final host = uri.host.toLowerCase();
    const youtube = {'youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com'};
    final String? videoId;
    if (host == 'youtu.be' && parts.length == 1) {
      videoId = parts.first;
    } else if (youtube.contains(host) && parts.length == 2 && parts.first == 'shorts') {
      videoId = parts.last;
    } else if (youtube.contains(host) && uri.path == '/watch') {
      videoId = uri.queryParameters['v'];
    } else {
      return url;
    }
    if (videoId == null || !RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId)) return url;
    return 'youtube:$videoId';
  }

  static DateTime _validUntil(PreviewStream stream, DateTime now) {
    // Keep unknown-lifetime URLs briefly. Known signed URLs are never reused near expiration.
    var until = now.add(const Duration(seconds: 45));
    for (final url in [stream.url, for (final q in stream.qualities) ...[q.url, q.audioUrl]]) {
      final expiry = Uri.tryParse(url)?.queryParameters['expire'];
      final seconds = int.tryParse(expiry ?? '');
      if (seconds == null || seconds <= 0 || seconds > 4000000000) continue;
      final deadline = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).subtract(const Duration(seconds: 30));
      if (deadline.isBefore(until)) until = deadline;
    }
    return until;
  }

  Future<PreviewStream> resolve(String url, int height, {bool fallback = false}) async {
    Engine._blockAdultUrl(url);
    if (_cancelled.isCompleted) throw StateError('Playback cancelled');
    if (_request != null) throw StateError('Playback lookup already active');
    final key = (_pageKey(url), height);
    final refreshKey = (key, true);
    final existingRefresh = _pending[refreshKey];
    if (fallback) {
      _ready.remove(key);
      final original = _pending[(key, false)];
      if (original != null) original.keepResult = false;
    } else if (existingRefresh == null) {
      final cached = _ready.remove(key);
      if (cached != null && cached.$2.isAfter(DateTime.now())) {
        _ready[key] = cached;
        return cached.$1;
      }
    }
    final lookupKey = existingRefresh == null ? (key, fallback) : refreshKey;
    final request = _pending.putIfAbsent(lookupKey, () {
      final created = _PlaybackRequest(id);
      created.result = _resolveNative(created, lookupKey, url, height, fallback);
      return created;
    });
    request.owners.add(this);
    _request = request;
    _key = lookupKey;
    try {
      final stream = await Future.any<PreviewStream>([
        request.result,
        _cancelled.future.then<PreviewStream>((_) => throw StateError('Playback cancelled')),
      ]);
      if (_cancelled.isCompleted) throw StateError('Playback cancelled');
      return stream;
    } finally {
      request.owners.remove(this);
      _request = null;
      _key = null;
    }
  }

  static Future<PreviewStream> _resolveNative(
    _PlaybackRequest request, (_PlaybackKey, bool) key, String url, int height, bool fallback,
  ) async {
    try {
      final info = await Engine._m.invokeMapMethod<String, dynamic>('playbackLookup', {
        'id': request.id, 'url': url, 'height': height, 'fallback': fallback,
      }).timeout(const Duration(seconds: 28));
      final stream = PreviewStream.fromInfo(info ?? {});
      if (request.keepResult && identical(_pending[key], request)) {
        final now = DateTime.now();
        final expiry = _validUntil(stream, now);
        if (expiry.isAfter(now)) {
          _ready.removeWhere((_, cached) => !cached.$2.isAfter(now));
          _ready[key.$1] = (stream, expiry);
          if (_ready.length > 40) _ready.remove(_ready.keys.first);
        }
      }
      return stream;
    } on TimeoutException {
      _cancelNative(request.id);
      rethrow;
    } finally {
      request.complete = true;
      if (identical(_pending[key], request)) _pending.remove(key);
    }
  }

  static void _cancelNative(String id) {
    unawaited(Engine._m.invokeMethod<void>('cancelPlaybackLookup', id).catchError((Object _) {}));
  }

  void cancel() {
    if (_cancelled.isCompleted) return;
    _cancelled.complete();
    final request = _request;
    final key = _key;
    if (key == null || request == null) return;
    request.owners.remove(this);
    if (request.owners.isEmpty && !request.complete) {
      if (identical(_pending[key], request)) _pending.remove(key);
      _cancelNative(request.id);
    }
  }

  static void clearCache() {
    _ready.clear();
    for (final request in _pending.values) {
      request.keepResult = false;
    }
    // Current owners may finish, but lookups for a new account must use a new request.
    _pending.clear();
  }
}

/// Thin Dart wrapper over the native yt-dlp/FFmpeg engine (see MainActivity.kt).
class Engine {
  static const _m = MethodChannel('vidora/engine');
  static const _e = EventChannel('vidora/progress');

  static final Map<String, _CachedInfo> _infoCache = {};
  static final Map<String, _CachedSearch> _searchCache = {};

  static Future<void> init() => _m.invokeMethod('init');

  static Future<Map<String, dynamic>> _decode(String s) async {
    // Large yt-dlp dumps (hundreds of KB) are parsed off the UI isolate to avoid jank.
    if (s.length < 60000) return _parseJson(s);
    return compute(_parseJson, s);
  }

  /// YouTube "mix" lists (list=RDMM<id> / RD<id>) cannot be opened as a /playlist page ("unviewable"); they open
  /// from one of their videos instead.
  static String mixUrl(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !(u.host.endsWith('youtube.com') || u.host == 'youtu.be')) return url;
    final list = u.queryParameters['list'] ?? '';
    if (!list.startsWith('RD')) return url;
    final m = RegExp(r'^RD(?:MM)?([A-Za-z0-9_-]{11})$').firstMatch(list);
    final v = u.queryParameters['v'] ?? m?.group(1);
    if (v == null) return url;
    return 'https://www.youtube.com/watch?v=$v&list=$list';
  }

  static Future<MediaInfo> _fetchInfo(String url) async {
    final s = await _m.invokeMethod<String>('info', {'url': mixUrl(url)});
    final j = await _decode(s!);
    // The page itself may be adult even when its address looked innocent (mirrors, embeds).
    if (AdultGuard.isAdultInfo(j)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    return MediaInfo.fromJson(j, url);
  }

  static void _blockAdultUrl(String url) {
    if (AdultGuard.isAdultUrl(url)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
  }

  static List<SearchItem> _cleanItems(List<SearchItem> items) =>
      items.where((e) => !AdultGuard.isAdultResult(title: e.title, uploader: e.uploader, url: e.url)).toList();

  /// Analyses a link. Results are cached for 20 minutes so re-opening the sheet is instant.
  static Future<MediaInfo> info(String url, {bool refresh = false}) {
    if (AdultGuard.isAdultUrl(url)) {
      AdultGuard.warn();
      return Future<MediaInfo>.error(const AdultBlockedException());
    }
    final c = _infoCache[url];
    if (!refresh && c != null && DateTime.now().difference(c.at) < const Duration(minutes: 20)) return c.future;
    final f = _fetchInfo(url);
    _infoCache[url] = _CachedInfo(f, DateTime.now());
    if (_infoCache.length > 30) _infoCache.remove(_infoCache.keys.first);
    f.then((_) {}, onError: (Object _) {
      if (identical(_infoCache[url]?.future, f)) _infoCache.remove(url);
    });
    return f;
  }

  static List<SearchItem> _entries(Map<String, dynamic> j) => ((j['entries'] as List?) ?? const [])
      .whereType<Map>()
      .map(SearchItem.fromJson)
      .where((e) => e.url.isNotEmpty)
      .toList();

  static Future<List<SearchItem>> search(String query, {MediaSearchRequest? request}) async {
    request?.checkActive();
    final bare = query.replaceFirst(RegExp(r'^(yt|sc)search\d*:'), '');
    if (AdultGuard.isAdultQuery(bare) || AdultGuard.isAdultUrl(bare)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final s = await _m.invokeMethod<String>('search', {'query': query, if (request != null) 'searchId': request.id});
    return _cleanItems(_entries(await _decode(s!)));
  }

  /// Fast path: YouTube results come straight from an HTTP call (no Python start-up).
  /// Falls back to yt-dlp when the fast path fails or when SoundCloud is selected.
  static Future<List<SearchItem>> searchWeb(String q, {bool soundcloud = false, MediaSearchRequest? request, bool refresh = false}) async {
    request?.checkActive();
    if (AdultGuard.isAdultQuery(q)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final key = '${soundcloud ? 'sc' : 'yt'}|${q.toLowerCase()}';
    final hit = _searchCache[key];
    if (!refresh && hit != null && DateTime.now().difference(hit.at) < const Duration(minutes: 5)) return hit.items;
    var items = <SearchItem>[];
    if (!soundcloud) {
      try {
        final s = await _m.invokeMethod<String>('fastSearch', {'query': q, if (request != null) 'searchId': request.id});
        final list = jsonDecode(s!) as List;
        items = _cleanItems(list.whereType<Map>().map(SearchItem.fromJson).where((e) => e.url.isNotEmpty).toList());
      } catch (_) {}
    }
    request?.checkActive();
    if (items.isEmpty) items = await search('${soundcloud ? 'scsearch' : 'ytsearch'}20:$q', request: request);
    request?.checkActive();
    if (items.isNotEmpty) {
      _searchCache[key] = _CachedSearch(items, DateTime.now());
      if (_searchCache.length > 20) _searchCache.remove(_searchCache.keys.first);
    }
    return items;
  }

  static Future<List<String>> suggest(String q, {HttpClient? client}) async {
    if (AdultGuard.isAdultQuery(q)) return const [];
    final http = (client ?? HttpClient())..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await http.getUrl(
        Uri.https('suggestqueries.google.com', '/complete/search', {'client': 'firefox', 'ds': 'yt', 'hl': 'ar', 'q': q}),
      );
      final res = await req.close().timeout(const Duration(seconds: 4));
      final body = await utf8.decoder.bind(res).join();
      final data = jsonDecode(body) as List;
      return ((data[1] as List?) ?? const []).map((e) => e.toString()).where((e) => !AdultGuard.isAdultQuery(e)).take(8).toList();
    } catch (_) {
      return const [];
    } finally {
      http.close(force: true);
    }
  }

  static Future<PlaylistInfo> playlist(String url) async {
    _blockAdultUrl(url);
    final s = await _m.invokeMethod<String>('search', {'query': mixUrl(url)});
    final j = await _decode(s!);
    // Deleted/private entries cannot be downloaded, so they are not offered.
    final entries = _entries(j).where((e) => e.title != '[Private video]' && e.title != '[Deleted video]').toList();
    return PlaylistInfo((j['title'] ?? 'قائمة تشغيل').toString(), entries);
  }

  /// Resolves the audio-only stream of a page (nothing is saved to the device).
  static Future<Map<String, dynamic>> streamInfo(String url, {required bool saver}) async {
    _blockAdultUrl(url);
    final r = (await _m.invokeMapMethod<String, dynamic>('streamInfo', {'url': url, 'saver': saver})) ?? <String, dynamic>{};
    if (AdultGuard.isAdultText('${r['title'] ?? ''} ${r['uploader'] ?? ''}')) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    return r;
  }

  /// A small muxed stream for the inline preview (search results, Shorts). Nothing is saved.
  static Future<PreviewStream> previewStream(String url) async {
    _blockAdultUrl(url);
    final r = (await _m.invokeMapMethod<String, dynamic>('streamInfo', {'url': 'vpreview:$url', 'saver': false})) ?? <String, dynamic>{};
    return PreviewStream.fromInfo(r);
  }

  /// Fast muxed stream for the watch page at most [maxHeight] tall (0 = automatic), with the quality and
  /// dubbing options the video offers.
  static Future<PreviewStream> watchStream(String url, {int maxHeight = 0}) async {
    _blockAdultUrl(url);
    final r = (await _m.invokeMapMethod<String, dynamic>('streamInfo', {'url': 'vwatch:$maxHeight:$url', 'saver': false})) ?? <String, dynamic>{};
    return PreviewStream.fromInfo(r);
  }

  /// Warms the stream cache for [urls] so they start at once when opened.
  static Future<void> prefetch(List<String> urls) async {
    if (urls.isEmpty) return;
    try {
      await _m.invokeMethod('player', {'op': 'prefetch', 'urls': urls});
    } catch (_) {}
  }

  static Future<void> download({
    required String id,
    required String url,
    required String title,
    required DownloadOption option,
  }) {
    if (AdultGuard.isAdultResult(title: title, url: url)) {
      AdultGuard.warn();
      return Future<void>.error(const AdultBlockedException());
    }
    return _m.invokeMethod('download', {
        'id': id,
        'url': url,
        'title': title,
        'selector': option.selector,
        'audio': option.audio,
      });
  }

  static Future<void> cancel(String id) => _m.invokeMethod('cancel', {'id': id});

  // ---- scheduled downloads
  static Future<List<ScheduleEntry>> scheduleList() async {
    final raw = await _m.invokeListMethod<dynamic>('scheduleList') ?? const <dynamic>[];
    return raw.whereType<Map>().map(ScheduleEntry.fromMap).toList();
  }

  static Future<void> scheduleAdd(List<String> ids, DateTime at) =>
      _m.invokeMethod('scheduleAdd', {'ids': ids, 'at': at.millisecondsSinceEpoch});
  static Future<void> scheduleCancel(String sid, {bool resume = false}) =>
      _m.invokeMethod('scheduleCancel', {'sid': sid, 'resume': resume});
  static Future<void> discard(String id) => _m.invokeMethod('discard', {'id': id});
  static Future<void> saveImage(String url, String referer) => _m.invokeMethod('saveImage', {'url': url, 'referer': referer});
  static Future<void> open(String uri) => _m.invokeMethod('open', {'uri': uri});
  /// Opens a finished download with the app that handles its type. For an .apk it starts the installer; false means
  /// the person must first allow installs from this app (the settings page was opened) and press open again.
  static Future<bool> openFile(String uri) async => (await _m.invokeMethod<bool>('open', {'uri': uri})) ?? true;

  // ---- direct file downloads (anything the browser or a link points to: pdf, zip, apk, docx, images...)
  static const _web = EventChannel('ibetoo/webdl');

  /// Files the in-app browser pages try to download: {url, userAgent, contentDisposition, mimeType, contentLength, referer}.
  static Stream<Map<dynamic, dynamic>> get webDownloadEvents =>
      _web.receiveBroadcastStream().where((e) => e is Map).map((e) => Map<dynamic, dynamic>.from(e as Map));

  /// Queues a direct download with resume, retries and progress in the normal downloads list. Returns the row id.
  /// The file name comes from the server (Content-Disposition), then [filename], then the address; a name in the
  /// list is replaced by the real one as soon as the server answers.
  static Future<String> fileDownload({
    required String url,
    String? filename,
    String? userAgent,
    String? referer,
    String? mime,
  }) async {
    if (AdultGuard.isAdultResult(title: filename ?? '', url: url)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final id = await _m.invokeMethod<String>('fileDownload', {
      'url': url,
      'filename': filename,
      'userAgent': userAgent,
      'referer': referer,
      'mime': mime,
    });
    return id ?? '';
  }

  /// Saves a file the page built itself (blob: or data: address) in base64 chunks: the first chunk has append=false,
  /// the last one done=true. Returns the id of the finished row on the last chunk, null before that.
  static Future<String?> saveBytes({
    required String name,
    required String mime,
    required String base64,
    required bool append,
    required bool done,
  }) =>
      _m.invokeMethod<String>('saveBytes', {'name': name, 'mime': mime, 'base64': base64, 'append': append, 'done': done});
  static Future<void> delete(String uri) => _m.invokeMethod('delete', {'uri': uri});
  static Future<Map<String, Object?>> engineStatus() async =>
      await _m.invokeMapMethod<String, Object?>('engineStatus') ?? const {};

  static Future<String?> updateEngine() async {
    final status = await _m.invokeMethod<String>('updateEngine');
    PlaybackLookup.clearCache();
    return status;
  }
  static Future<void> requestNotifications() => _m.invokeMethod('requestNotif');
  static Future<bool> isWifi() async => (await _m.invokeMethod<bool>('isWifi')) ?? true;
  static Future<bool> pickFolder() async => (await _m.invokeMethod<bool>('folder')) ?? false;
  static Future<bool> isUnmeteredWifi() async => (await _m.invokeMethod<bool>('isWifi', {'unmetered': true})) ?? false;
  static Future<bool> pickCookies() async {
    final changed = (await _m.invokeMethod<bool>('cookies')) ?? false;
    if (changed) PlaybackLookup.clearCache();
    return changed;
  }
  static Future<void> retitle(String id, String title, String? thumbnail) =>
      _m.invokeMethod('retitle', {'id': id, 'title': title, 'thumbnail': thumbnail});

  static Future<String?> vaultAdd(String uri, String name) =>
      _m.invokeMethod<String>('vaultAdd', {'uri': uri, 'name': name});
  static Future<String?> vaultRestore(String path) => _m.invokeMethod<String>('vaultRestore', {'path': path});
  static Future<void> vaultDelete(String path) => _m.invokeMethod('vaultDelete', {'path': path});

  // ---- WhatsApp statuses ----
  static Future<Map<String, dynamic>> statusInfo(bool business) async =>
      (await _m.invokeMapMethod<String, dynamic>('statusInfo', {'business': business})) ?? <String, dynamic>{};
  static Future<bool> statusPick(bool business) async => (await _m.invokeMethod<bool>('statusPick', {'business': business})) ?? false;
  static Future<void> statusReset(bool business) => _m.invokeMethod('statusReset', {'business': business});
  static Future<List<StatusFile>> statusList(bool business) async {
    final raw = await _m.invokeListMethod<dynamic>('statusList', {'business': business}) ?? const <dynamic>[];
    return raw.whereType<Map>().map(StatusFile.fromMap).toList();
  }

  static Future<Uint8List?> statusThumb(String uri, bool video) =>
      _m.invokeMethod<Uint8List>('statusThumb', {'uri': uri, 'video': video});
  static Future<Uint8List?> statusBytes(String uri) => _m.invokeMethod<Uint8List>('statusBytes', {'uri': uri});
  static Future<String?> statusSave(String uri, String name, String mime) =>
      _m.invokeMethod<String>('statusSave', {'uri': uri, 'name': name, 'mime': mime});

  static Stream<EngineEvent> get progress =>
      _e.receiveBroadcastStream().map((e) => EngineEvent.fromMap(e as Map));
}
