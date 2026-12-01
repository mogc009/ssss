import 'dart:convert';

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
