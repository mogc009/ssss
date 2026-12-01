import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A media file seen on the open page.
class SniffedMedia {
  final String url, kind, poster; // kind: v = video, a = audio, i = image
  const SniffedMedia(this.url, this.kind, [this.poster = '']);

  bool get image => kind == 'i';
  bool get audio => kind == 'a';

  String get extension {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    final dot = path.lastIndexOf('.');
    if (dot < 0 || path.length - dot > 6) return '';
    return path.substring(dot + 1);
  }

  String get fileName {
    final segments = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const <String>[];
    return segments.isEmpty ? url : segments.last;
  }

  /// Parses one entry posted by the page. Page content is untrusted: anything unexpected is dropped.
  static SniffedMedia? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['u'];
    final kind = raw['k'];
    if (url is! String || kind is! String) return null;
    if (url.length > 4000 || !const {'v', 'a', 'i'}.contains(kind)) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) return null;
    final poster = raw['p'];
    return SniffedMedia(url, kind, poster is String && poster.startsWith('https://') ? poster : '');
  }
}

Map<String, dynamic>? decodeBridgeMessage(String message) {
  if (message.length > 600000) return null;
  try {
    final data = jsonDecode(message);
    return data is Map<String, dynamic> ? data : null;
  } catch (_) {
    return null;
  }
}

/// Injected into every page: reports media files, scroll direction and long-presses on pictures.
const kSnifferScript = r'''
(function () {
  if (window.__ibetoo) { window.__ibetoo.scan(); return; }
  var YT = /(^|\.)youtube\.com$/.test(location.hostname);
  var seen = {}, count = 0, queue = [], page = location.href, hadVideo = false;
  var MEDIA = /\.(mp4|m4v|webm|mov|m3u8|mpd|mp3|m4a|aac|ogg|opus|wav|flac)(\?|#|$)/i;
  var AUDIO = /\.(mp3|m4a|aac|ogg|opus|wav|flac)(\?|#|$)/i;
  var PARTS = /googlevideo\.com|\.m4s(\?|$)|\.ts(\?|$)|bytestart=|[?&]range=/i;
  function post(o) { try { IbetooBridge.postMessage(JSON.stringify(o)); } catch (e) {} }
  function abs(u) { try { return new URL(u, location.href).href; } catch (e) { return ''; } }
  function add(u, kind, poster) {
    if (!u) return;
    u = abs(u);
    if (!/^https?:/i.test(u) || u.length > 4000 || (kind !== 'i' && PARTS.test(u))) return;
    var key = kind + u;
    if (seen[key] || count > 300) return;
    seen[key] = 1; count++;
    queue.push({ u: u, k: kind, p: poster || '' });
  }
  function flush() {
    var video = !!document.querySelector('video');
    if (queue.length || video !== hadVideo) {
      hadVideo = video;
      post({ type: 'media', page: location.href, video: video, items: queue.splice(0, 100) });
    }
  }
  function resource(u) { if (u && MEDIA.test(u)) add(u, AUDIO.test(u) ? 'a' : 'v'); }
  function scan() {
    if (location.href !== page) { page = location.href; seen = {}; count = 0; queue = []; hadVideo = false; }
    try {
      document.querySelectorAll('video,audio').forEach(function (m) {
        var kind = m.tagName === 'AUDIO' ? 'a' : 'v';
        add(m.currentSrc || m.src, kind, m.poster);
        m.querySelectorAll('source').forEach(function (s) { add(s.src, kind, m.poster); });
      });
      if (!YT) document.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"],meta[property="og:video:secure_url"]').forEach(function (m) {
        if (MEDIA.test(m.content)) add(m.content, 'v');
      });
      if (!YT) {
        document.querySelectorAll('a[href]').forEach(function (a) { resource(a.href); });
        performance.getEntriesByType('resource').forEach(function (r) { resource(r.name); });
        var og = document.querySelector('meta[property="og:image"]');
        if (og) add(og.content, 'i');
        Array.prototype.forEach.call(document.images, function (img) {
          if (img.naturalWidth >= 200 && img.naturalHeight >= 200) add(img.currentSrc || img.src, 'i');
        });
      }
    } catch (e) {}
    flush();
  }
  var pending = 0;
  function later() { if (!pending) pending = setTimeout(function () { pending = 0; scan(); }, YT ? 2500 : 700); }
  try {
    var open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (m, u) { try { resource(String(u)); later(); } catch (e) {} return open.apply(this, arguments); };
    if (window.fetch) {
      var f = window.fetch;
      window.fetch = function (input) { try { resource(typeof input === 'string' ? input : (input && input.url)); later(); } catch (e) {} return f.apply(this, arguments); };
    }
  } catch (e) {}
  // YouTube mutates its page constantly: watching every change there is what made scrolling stutter.
  if (!YT) { try { new MutationObserver(later).observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {} }
  document.addEventListener('play', later, true);
  document.addEventListener('loadedmetadata', later, true);
  setInterval(function () { if (!document.hidden) scan(); }, YT ? 6000 : 3000);

  var last = new WeakMap(), travel = 0, hidden = false, tick = 0, lastEl = null;
  // The scroll event can fire many times per frame: handle it once per animation frame.
  document.addEventListener('scroll', function (e) {
    lastEl = e.target;
    if (tick) return;
    tick = requestAnimationFrame(function () { tick = 0; onScroll(lastEl); });
  }, { capture: true, passive: true });
  function onScroll(target) {
    var el = (target === document) ? document.scrollingElement : target;
    if (!el || el.clientHeight < window.innerHeight * 0.6) return;
    var y = el.scrollTop, before = last.has(el) ? last.get(el) : y;
    last.set(el, y);
    var d = y - before;
    if ((d > 0) !== (travel > 0)) travel = 0;
    travel += d;
    var next = hidden;
    if (y < 60 || travel < -30) next = false;
    else if (travel > 50 && el.scrollHeight - el.clientHeight > 240) next = true;
    if (next !== hidden) { hidden = next; post({ type: 'scroll', hide: next }); }
  }
  document.addEventListener('contextmenu', function (e) {
    var t = e.target;
    if (t && t.tagName === 'IMG') {
      var u = abs(t.currentSrc || t.src);
      if (/^https?:/i.test(u)) { e.preventDefault(); post({ type: 'image', u: u }); }
    }
  }, true);
  window.__ibetoo = { scan: scan, show: function () { hidden = false; travel = 0; } };
  scan();
})();
''';

/// YouTube's own top bar and bottom tabs are hidden: the app supplies its own navigation.
/// Runs on every YouTube page as early as possible and re-applies itself if the page drops the style.
const kYoutubeCleanScript = r'''
(function () {
  if (!/(^|\.)youtube\.com$/.test(location.hostname) || /^music\./.test(location.hostname)) return;
  if (window.__ibetooYt) { window.__ibetooYt(); return; }
  var CSS = [
    'ytm-mobile-topbar-renderer,ytm-pivot-bar-renderer,#header-bar,header.mobile-topbar-header,.mobile-topbar-header,',
    'ytm-home-logo,ytm-mealbar-promo-renderer,ytm-promoted-sparkles-web-renderer,ytm-companion-slot,',
    'ytm-upsell-dialog-renderer,.ytm-app-banner,ytd-masthead,#masthead-container,tp-yt-app-drawer,ytd-mini-guide-renderer,',
    'ytd-popup-container{display:none!important}',
    'ytm-app,#app,ytm-browse,ytm-search,ytm-watch,ytm-shorts-player,.page-container,#content{--ytm-topbar-height:0px;',
    'margin-top:0!important;padding-top:0!important;padding-bottom:0!important}',
    'body{padding-top:0!important;padding-bottom:0!important;overscroll-behavior:none}',
    'ytm-chip-cloud-renderer{top:0!important}'
  ].join('');
  function apply() {
    try {
      var st = document.getElementById('ibetoo-yt');
      if (!st) {
        st = document.createElement('style'); st.id = 'ibetoo-yt'; st.textContent = CSS;
        (document.head || document.documentElement).appendChild(st);
      }
    } catch (e) {}
  }
  window.__ibetooYt = apply;
  apply();
  // The style node lives in <head>; a cheap observer on <head> only (not the whole page) restores it if removed.
  try {
    var t = 0;
    var mo = new MutationObserver(function () {
      if (t) return;
      t = setTimeout(function () { t = 0; if (!document.getElementById('ibetoo-yt')) apply(); }, 300);
    });
    mo.observe(document.head || document.documentElement, { childList: true });
  } catch (e) {}
  document.addEventListener('yt-navigate-finish', apply, true);
  document.addEventListener('DOMContentLoaded', apply, true);
})();
''';


// ---------------------------------------------------------------------------------------------
// Detection: classify what the page loaded, validate it with a light request, group and dedupe.
// ---------------------------------------------------------------------------------------------

/// What a captured address really is.
enum SniffClass { file, hlsPlaylist, dash, segment, junk }

final _junkHost = RegExp(
    r'(doubleclick|googlesyndication|googleadservices|google-analytics|googletagmanager|adservice|adsystem|adnxs|'
    r'scorecardresearch|hotjar|mixpanel|segment\.(io|com)|amplitude|sentry\.io|branch\.io|'
    r'facebook\.com/tr|connect\.facebook|criteo|taboola|outbrain|moatads|imrworldwide|'
    r'(^|\.)ads?\.|(^|\.)ad\d*\.|analytics|tracking|telemetry|beacon|pixel\.)',
    caseSensitive: false);
final _segmentPath = RegExp(
    r'(\.(ts|m4s|cmfv|cmfa|m4f|fmp4)(\?|$))|(/(seg|segment|chunk|frag|fragment|init)[-_.\d]*[^/]*$)|(seg-?\d+)|(chunk-?\d+)|(frag-?\d+)|(/init[^/]*\.mp4)',
    caseSensitive: false);
final _segmentQuery = RegExp(r'[?&](range|bytestart|byteend|seg|segment|sq|rn|rbuf)=', caseSensitive: false);

SniffClass classifyUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return SniffClass.junk;
  final hostPath = '${uri.host}${uri.path}';
  if (_junkHost.hasMatch(hostPath)) return SniffClass.junk;
  final path = uri.path.toLowerCase();
  if (path.endsWith('.m3u8')) return SniffClass.hlsPlaylist;
  if (path.endsWith('.mpd')) return SniffClass.dash;
  if (_segmentPath.hasMatch(path) || _segmentQuery.hasMatch(uri.query.isEmpty ? '' : '?${uri.query}')) {
    return SniffClass.segment;
  }
  return SniffClass.file;
}

/// Same media with throw-away tokens removed: used to drop repeats.
String normalizeMediaUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  const drop = {'range', 'bytestart', 'byteend', 'seg', 'segment', 'sq', 'rn', 'rbuf', 'start', 'end', 't', 'ts', 'cb', '_', 'r'};
  final keep = Map<String, String>.fromEntries(uri.queryParameters.entries.where((e) => !drop.contains(e.key.toLowerCase())));
  return uri.replace(queryParameters: keep.isEmpty ? null : keep, fragment: '').toString();
}

/// One quality of a stream or one direct file, after it passed validation.
class MediaVariant {
  final String url;
  final int? bytes;
  final int? height; // known for playlists and manifests
  final int? bandwidth;
  const MediaVariant(this.url, {this.bytes, this.height, this.bandwidth});
}

enum MediaStream { combined, videoOnly, audioOnly, unknown }

/// A real, downloadable item: a direct file (with one or more sizes) or an HLS/DASH stream.
class MediaGroup {
  final String key, host, name, format; // format: MP4, WEBM, MP3, HLS, DASH ...
  final bool audio, stream, live;
  final MediaStream layout;
  final int? durationSec;
  final String poster;
  final List<MediaVariant> variants; // best first
  const MediaGroup({
    required this.key,
    required this.host,
    required this.name,
    required this.format,
    required this.audio,
    required this.stream,
    required this.layout,
    required this.variants,
    this.live = false,
    this.durationSec,
    this.poster = '',
  });

  MediaVariant get best => variants.first;
}

/// Why something was kept out of the list although it looks like media.
enum Blocked { drm, live }

class ProbeResult {
  final MediaGroup? group;
  final Blocked? blocked;
  const ProbeResult({this.group, this.blocked});
}

class _Slots {
  int _free;
  final _wait = <Completer<void>>[];
  _Slots(this._free);
  Future<void> take() async {
    if (_free > 0) {
      _free--;
      return;
    }
    final c = Completer<void>();
    _wait.add(c);
    await c.future;
  }

  void give() {
    if (_wait.isNotEmpty) {
      _wait.removeAt(0).complete();
    } else {
      _free++;
    }
  }
}

/// Checks captured addresses with a small request (HEAD or a 2-byte Range) and caches the answers.
class MediaProbe {
  static final _cache = <String, Future<ProbeResult?>>{};
  static final _slots = _Slots(3);

  static Future<ProbeResult?> check(SniffedMedia m, {required String referer, required String ua}) {
    final key = normalizeMediaUrl(m.url);
    return _cache.putIfAbsent(key, () async {
      await _slots.take();
      try {
        return await _run(m, referer, ua).timeout(const Duration(seconds: 9));
      } catch (_) {
        return null;
      } finally {
        _slots.give();
      }
    });
  }

  static Future<HttpClientResponse> _req(HttpClient c, String method, String url, String referer, String ua, {String? range}) async {
    final r = await c.openUrl(method, Uri.parse(url));
    r.followRedirects = true;
    r.maxRedirects = 4;
    if (ua.isNotEmpty) r.headers.set(HttpHeaders.userAgentHeader, ua);
    if (referer.isNotEmpty) r.headers.set(HttpHeaders.refererHeader, referer);
    if (range != null) r.headers.set(HttpHeaders.rangeHeader, range);
    return r.close();
  }

  static Future<String> _readText(HttpClientResponse res, int max) async {
    final out = <int>[];
    await for (final chunk in res) {
      out.addAll(chunk);
      if (out.length >= max) break;
    }
    return utf8.decode(out.take(max).toList(), allowMalformed: true);
  }

  static Future<ProbeResult?> _run(SniffedMedia m, String referer, String ua) async {
    final cls = classifyUrl(m.url);
    if (cls == SniffClass.junk || cls == SniffClass.segment) return null;
    final uri = Uri.parse(m.url);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..badCertificateCallback = (_, __, ___) => false;
    try {
      if (cls == SniffClass.hlsPlaylist) return await _hls(client, m, referer, ua);
      if (cls == SniffClass.dash) return await _dash(client, m, referer, ua);

      // direct file: ask for the headers only, then fall back to a 2-byte range for the total size
      var res = await _req(client, 'HEAD', m.url, referer, ua);
      await res.drain<void>();
      var type = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      var size = res.contentLength > 0 ? res.contentLength : null;
      if (res.statusCode >= 400 || size == null || type.isEmpty) {
        res = await _req(client, 'GET', m.url, referer, ua, range: 'bytes=0-1');
        await res.listen((_) {}).cancel();
        if (res.statusCode >= 400) return null;
        type = (res.headers.contentType?.mimeType ?? type).toLowerCase();
        final cr = res.headers.value(HttpHeaders.contentRangeHeader);
        final total = cr == null ? null : int.tryParse(cr.split('/').last.trim());
        size = total ?? (res.statusCode == 200 && res.contentLength > 0 ? res.contentLength : size);
      }
      final isMediaType = type.startsWith('video/') || type.startsWith('audio/') || type == 'application/octet-stream' || type == 'binary/octet-stream';
      if (!isMediaType) return null;
      if (type == 'application/octet-stream' || type == 'binary/octet-stream') {
        if (m.extension.isEmpty) return null;
      }
      // tiny files are scripts, previews and loops, not something worth saving
      if (size != null && size < 60 * 1024) return null;
      final audio = type.startsWith('audio/') || m.audio;
      final ext = m.extension.isNotEmpty ? m.extension : (type.split('/').last);
      return ProbeResult(
        group: MediaGroup(
          key: '${uri.host}|${m.fileName}',
          host: uri.host,
          name: m.fileName,
          format: ext.toUpperCase(),
          audio: audio,
          stream: false,
          layout: audio ? MediaStream.audioOnly : MediaStream.unknown,
          poster: m.poster,
          variants: [MediaVariant(m.url, bytes: size)],
        ),
      );
    } finally {
      client.close(force: true);
    }
  }

  static bool _hlsProtected(String body) {
    for (final line in body.split('\n')) {
      if (!line.startsWith('#EXT-X-KEY') && !line.startsWith('#EXT-X-SESSION-KEY')) continue;
      final up = line.toUpperCase();
      if (up.contains('METHOD=NONE')) continue;
      if (up.contains('SAMPLE-AES') || up.contains('WIDEVINE') || up.contains('PLAYREADY') || up.contains('FAIRPLAY') || up.contains('STREAMINGKEYDELIVERY')) {
        return true;
      }
    }
    return false;
  }

  static Future<ProbeResult?> _hls(HttpClient c, SniffedMedia m, String referer, String ua) async {
    final res = await _req(c, 'GET', m.url, referer, ua);
    if (res.statusCode >= 400) return null;
    final body = await _readText(res, 120 * 1024);
    if (!body.trimLeft().startsWith('#EXTM3U')) return null;
    final uri = Uri.parse(m.url);
    if (_hlsProtected(body)) return const ProbeResult(blocked: Blocked.drm);
    final variants = <MediaVariant>[];
    var audioOnly = false, hasAudioGroup = false;
    int? duration;
    var live = false;
    if (body.contains('#EXT-X-STREAM-INF')) {
      final lines = body.split('\n').map((e) => e.trim()).toList();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].startsWith('#EXT-X-STREAM-INF')) continue;
        final rs = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(lines[i]);
        final bw = RegExp(r'(?:AVERAGE-)?BANDWIDTH=(\d+)').firstMatch(lines[i]);
        var j = i + 1;
        while (j < lines.length && (lines[j].isEmpty || lines[j].startsWith('#'))) {
          j++;
        }
        if (j >= lines.length) break;
        final vu = uri.resolve(lines[j]).toString();
        variants.add(MediaVariant(vu, height: rs == null ? null : int.tryParse(rs.group(2)!), bandwidth: bw == null ? null : int.tryParse(bw.group(1)!)));
      }
      hasAudioGroup = body.contains('#EXT-X-MEDIA:TYPE=AUDIO');
      if (variants.isEmpty) return null;
      variants.sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0) != 0 ? (b.height ?? 0).compareTo(a.height ?? 0) : (b.bandwidth ?? 0).compareTo(a.bandwidth ?? 0));
      audioOnly = variants.every((v) => v.height == null) && !body.contains('RESOLUTION=');
    } else if (body.contains('#EXTINF')) {
      var total = 0.0;
      for (final line in body.split('\n')) {
        final mm = RegExp(r'#EXTINF:([\d.]+)').firstMatch(line);
        if (mm != null) total += double.tryParse(mm.group(1)!) ?? 0;
      }
      live = !body.contains('#EXT-X-ENDLIST');
      duration = total > 0 ? total.round() : null;
      // a playlist of a few seconds is an ad or a preview
      if (!live && (duration ?? 0) < 5) return null;
      variants.add(MediaVariant(m.url));
    } else {
      return null;
    }
    if (live) return const ProbeResult(blocked: Blocked.live);
    return ProbeResult(
      group: MediaGroup(
        key: normalizeMediaUrl(m.url),
        host: uri.host,
        name: m.fileName,
        format: 'HLS',
        audio: audioOnly,
        stream: true,
        layout: audioOnly ? MediaStream.audioOnly : (hasAudioGroup ? MediaStream.videoOnly : MediaStream.combined),
        durationSec: duration,
        poster: m.poster,
        variants: variants,
      ),
    );
  }

  static Future<ProbeResult?> _dash(HttpClient c, SniffedMedia m, String referer, String ua) async {
    final res = await _req(c, 'GET', m.url, referer, ua);
    if (res.statusCode >= 400) return null;
    final body = await _readText(res, 200 * 1024);
    if (!body.contains('<MPD')) return null;
    final low = body.toLowerCase();
    if (low.contains('contentprotection') &&
        (low.contains('edef8ba9-79d6-4ace-a3c8-27dcd51d21ed') || low.contains('9a04f079-9840-4286-ab92-e65be0885f95') || low.contains('widevine') || low.contains('playready'))) {
      return const ProbeResult(blocked: Blocked.drm);
    }
    if (body.contains('type="dynamic"')) return const ProbeResult(blocked: Blocked.live);
    int? duration;
    final d = RegExp(r'mediaPresentationDuration="PT(?:(\d+)H)?(?:(\d+)M)?(?:([\d.]+)S)?"').firstMatch(body);
    if (d != null) {
      duration = (int.tryParse(d.group(1) ?? '0') ?? 0) * 3600 + (int.tryParse(d.group(2) ?? '0') ?? 0) * 60 + (double.tryParse(d.group(3) ?? '0') ?? 0).round();
    }
    final heights = <int>{};
    for (final mm in RegExp(r'<Representation[^>]*height="(\d+)"').allMatches(body)) {
      heights.add(int.parse(mm.group(1)!));
    }
    final hasAudio = low.contains('contenttype="audio"') || low.contains('mimetype="audio/');
    final list = heights.toList()..sort((a, b) => b.compareTo(a));
    final uri = Uri.parse(m.url);
    return ProbeResult(
      group: MediaGroup(
        key: normalizeMediaUrl(m.url),
        host: uri.host,
        name: m.fileName,
        format: 'DASH',
        audio: heights.isEmpty,
        stream: true,
        layout: heights.isEmpty ? MediaStream.audioOnly : (hasAudio ? MediaStream.combined : MediaStream.videoOnly),
        durationSec: duration,
        poster: m.poster,
        variants: list.isEmpty ? [MediaVariant(m.url)] : [for (final h in list) MediaVariant(m.url, height: h)],
      ),
    );
  }

  /// Validates everything, then merges quality variants of the same file and drops repeats.
  static Future<({List<MediaGroup> groups, int drm, int live})> resolve(List<SniffedMedia> items, {required String referer, required String ua}) async {
    // cheap filtering first: no request is made for segments, ads or repeats, and only a handful are checked
    final seenKey = <String>{};
    final candidates = <SniffedMedia>[];
    for (final m in items.reversed) {
      final c = classifyUrl(m.url);
      if (c == SniffClass.junk || c == SniffClass.segment) continue;
      if (!seenKey.add(normalizeMediaUrl(m.url))) continue;
      candidates.add(m);
      if (candidates.length >= 30) break;
    }
    final results = await Future.wait(candidates.map((m) => check(m, referer: referer, ua: ua)));
    final merged = <String, MediaGroup>{};
    var drm = 0, live = 0;
    for (final r in results) {
      if (r == null) continue;
      if (r.blocked == Blocked.drm) drm++;
      if (r.blocked == Blocked.live) live++;
      final g = r.group;
      if (g == null) continue;
      final old = merged[g.key];
      if (old == null) {
        merged[g.key] = g;
        continue;
      }
      // same name on the same host: different qualities of one video
      final all = <MediaVariant>[...old.variants, ...g.variants];
      final seenSize = <int?>{};
      final uniq = <MediaVariant>[];
      for (final v in all) {
        if (v.bytes != null && !seenSize.add(v.bytes)) continue;
        uniq.add(v);
      }
      uniq.sort((a, b) => (b.bytes ?? b.height ?? 0).compareTo(a.bytes ?? a.height ?? 0));
      merged[g.key] = MediaGroup(
        key: old.key,
        host: old.host,
        name: old.name,
        format: old.format,
        audio: old.audio,
        stream: old.stream,
        layout: old.layout,
        durationSec: old.durationSec ?? g.durationSec,
        poster: old.poster.isNotEmpty ? old.poster : g.poster,
        variants: uniq,
      );
    }
    // identical size + format under another name is the same file
    final bySize = <String, MediaGroup>{};
    for (final g in merged.values) {
      final sizes = g.variants.map((v) => v.bytes ?? -1).join(',');
      final id = '${g.format}|${g.stream ? g.key : sizes}';
      bySize.putIfAbsent(id, () => g);
    }
    final out = bySize.values.toList()
      ..sort((a, b) => (b.best.bytes ?? 0).compareTo(a.best.bytes ?? 0));
    return (groups: out, drm: drm, live: live);
  }
}
