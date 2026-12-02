import '../../core/safety/adult_guard.dart';
import 'package:flutter/material.dart';
import '../../core/engine/links.dart';
import '../formats/format_sheet.dart';
import '../youtube/yt_api.dart';
import '../youtube/yt_watch_screen.dart';
import 'browser_screen.dart';

/// Someone asks the shell to show another tab (0 home, 1 discover, 2 downloads, 3 library, 4 account).
final ValueNotifier<int?> tabRequest = ValueNotifier<int?>(null);
void goToTab(int index) => tabRequest.value = index;

/// Bumped whenever the native YouTube page is asked for: the Discover tab closes its browser layer.
final ValueNotifier<int> nativeYoutubeTick = ValueNotifier<int>(0);

/// YouTube is shown by the app's own native page, never as the YouTube website.
void openNativeYoutube() {
  nativeYoutubeTick.value++;
  goToTab(1);
}

/// True for YouTube pages that the native page replaces (home, search, channels...), not music.
bool isNativeYoutubeTarget(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final h = u.host.toLowerCase();
  if (h.startsWith('music.')) return false;
  if (!(h == 'youtube.com' || h.endsWith('.youtube.com'))) return false;
  return isYoutubeBrowsePage(url);
}

/// A tile in "supported sites": YouTube goes native, every other site opens in the in-app browser.
void openSite(SiteShortcut site) {
  if (site.id == 'youtube') {
    openNativeYoutube();
  } else {
    openInBrowser(site.url);
  }
}

/// The id of a YouTube video link (watch / shorts / live / youtu.be), or null.
String? youtubeVideoId(String url) {
  final u = Uri.tryParse(cleanMediaUrl(url));
  if (u == null) return null;
  final h = u.host.toLowerCase();
  if (!(h == 'youtube.com' || h.endsWith('.youtube.com')) || h.startsWith('music.')) return null;
  final v = u.queryParameters['v'];
  if (u.path == '/watch' && v != null && RegExp(r'^[\w-]{11}$').hasMatch(v)) return v;
  final m = RegExp(r'^/(shorts|live)/([\w-]{11})').firstMatch(u.path);
  return m?.group(2);
}

/// A media link typed, pasted or shared: YouTube videos open the native watch page,
/// every other site goes to the quality sheet.
void openMediaLink(BuildContext context, String url) {
  if (AdultGuard.isAdultUrl(url)) {
    AdultGuard.warn();
    return;
  }
  final id = youtubeVideoId(url);
  if (id != null) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => YtWatchScreen(video: YtVideo(id, '', '', '', '', '', 0, 'https://i.ytimg.com/vi/$id/hqdefault.jpg')),
    ));
    return;
  }
  showFormatSheet(context, url);
}

/// A site the browser knows how to read videos from.
class SiteProfile {
  final String id;
  final List<String> hosts;
  const SiteProfile(this.id, this.hosts);
}

const kSiteProfiles = <SiteProfile>[
  SiteProfile('tiktok', ['tiktok.com']),
  SiteProfile('facebook', ['facebook.com', 'fb.watch', 'fb.com']),
  SiteProfile('x', ['x.com', 'twitter.com']),
  SiteProfile('instagram', ['instagram.com']),
  SiteProfile('reddit', ['reddit.com', 'redd.it']),
  SiteProfile('twitch', ['twitch.tv']),
  SiteProfile('dailymotion', ['dailymotion.com', 'dai.ly']),
  SiteProfile('vimeo', ['vimeo.com']),
  SiteProfile('soundcloud', ['soundcloud.com']),
  SiteProfile('youtube', ['youtube.com', 'youtu.be']),
];

/// The profile of the site the address belongs to, or null for an unknown site.
SiteProfile? profileFor(String? url) {
  final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
  if (h.isEmpty) return null;
  for (final p in kSiteProfiles) {
    for (final d in p.hosts) {
      if (h == d || h.endsWith('.$d')) return p;
    }
  }
  return null;
}

/// Runs inside the page and answers with the real page address of the video the person is looking at
/// (the playing or most visible one), per site. Empty when none can be told.
/// The download engine then resolves that address: real title, thumbnail and every quality.
const kFindVideoScript = r'''
(function () {
  var H = location.hostname.toLowerCase().replace(/^(www|m|mobile|web|vm|vt|player)\./, ''), P = location.pathname, S = location.search;
  function abs(u) { try { return new URL(u, location.href).href; } catch (e) { return ''; } }
  function tidy(u, keepV) {
    try { var x = new URL(u, location.href); if (keepV && x.searchParams.get('v')) { var v = x.searchParams.get('v'); x.search = '?v=' + v; } else x.search = ''; x.hash = ''; return x.href; } catch (e) { return u; }
  }
  function current() {
    var all = [].slice.call(document.querySelectorAll('video')), best = null, score = 0;
    all.forEach(function (x) {
      var r = x.getBoundingClientRect();
      var vis = Math.max(0, Math.min(r.bottom, innerHeight) - Math.max(r.top, 0)) * Math.max(0, Math.min(r.right, innerWidth) - Math.max(r.left, 0));
      if (!x.paused && !x.ended) vis *= 4;
      if (vis > score) { score = vis; best = x; }
    });
    return best;
  }
  function climb(el, sel, re) {
    for (var i = 0; el && i < 20; i++) {
      el = el.parentElement;
      if (!el) break;
      var list = el.querySelectorAll(sel);
      for (var k = 0; k < list.length; k++) {
        var h = list[k].getAttribute('href') || list[k].href || '';
        if (!re || re.test(h)) return abs(h);
      }
    }
    return '';
  }
  var v = current();
  var og = (document.querySelector('meta[property="og:url"]') || {}).content || (document.querySelector('link[rel="canonical"]') || {}).href || '';
  var r = '';
  if (/youtube\.com$/.test(H) || H === 'youtu.be') {
    if (/^\/(watch|shorts|live)/.test(P) && (/[?&]v=[\w-]{11}/.test(S) || /^\/(shorts|live)\//.test(P))) return location.href;
    if (v) r = climb(v, 'a[href*="/watch?v="],a[href*="/shorts/"]');
    if (!r && /watch\?v=/.test(og)) r = og;
    return r;
  }
  if (H === 'tiktok.com') {
    if (/\/video\/\d+/.test(P) || /^\/(t|v)\//.test(P)) return tidy(location.href);
    if (v) r = climb(v, 'a[href*="/video/"]', /\/video\/\d+/);
    if (!r && /\/video\/\d+/.test(og)) r = og;
    return r ? tidy(r) : '';
  }
  if (H === 'facebook.com' || H === 'fb.com' || H === 'fb.watch') {
    if (H === 'fb.watch' || /\/(reel|videos)\/|\/share\/(v|r)\//.test(P) || (/^\/watch/.test(P) && /[?&]v=\d+/.test(S))) return tidy(location.href, true);
    if (v) r = climb(v, 'a[href*="/videos/"],a[href*="/reel/"],a[href*="watch/?v="],a[href*="/watch?v="]', /\/(videos|reel)\/\d+|[?&]v=\d+/);
    if (!r && /\/(videos|reel)\/\d+|[?&]v=\d+/.test(og)) r = og;
    return r ? tidy(r, true) : '';
  }
  if (H === 'x.com' || H === 'twitter.com') {
    var m = P.match(/^\/([^\/]+)\/status\/(\d+)/);
    if (m) return 'https://x.com/' + m[1] + '/status/' + m[2];
    if (v) {
      var art = v.closest('article');
      if (art) {
        var links = art.querySelectorAll('a[href*="/status/"]');
        for (var i = 0; i < links.length; i++) {
          var mm = (links[i].getAttribute('href') || '').match(/^\/([^\/]+)\/status\/(\d+)$/);
          if (mm) return 'https://x.com/' + mm[1] + '/status/' + mm[2];
        }
      }
    }
    return '';
  }
  if (H === 'instagram.com') {
    if (/^\/(reel|reels|p|tv)\/[\w-]+/.test(P) && !/^\/reels\/?$/.test(P)) return tidy(location.href);
    if (v) r = climb(v, 'a[href*="/reel/"],a[href*="/p/"],a[href*="/tv/"]', /\/(reel|p|tv)\/[\w-]+/);
    return r ? tidy(r) : '';
  }
  if (H === 'reddit.com' || H === 'redd.it') {
    if (/\/comments\//.test(P)) return tidy(location.href);
    if (v) {
      var post = v.closest('shreddit-post');
      if (post && post.getAttribute('permalink')) return abs(post.getAttribute('permalink'));
      r = climb(v, 'a[href*="/comments/"]', /\/comments\//);
    }
    return r ? tidy(r) : '';
  }
  if (H === 'twitch.tv' || H === 'clips.twitch.tv') {
    if (H === 'clips.twitch.tv' || /^\/videos\/\d+/.test(P) || /\/clip\//.test(P)) return tidy(location.href);
    var seg = P.split('/').filter(Boolean);
    var reserved = /^(directory|downloads|p|settings|subscriptions|inventory|wallet|drops|turbo|jobs|friends|messages|search|videos|u|prime)$/;
    if (seg.length >= 1 && !reserved.test(seg[0]) && v) return 'https://www.twitch.tv/' + seg[0];
    return '';
  }
  if (H === 'dailymotion.com' || H === 'dai.ly') {
    if (/^\/video\/[\w]+/.test(P) || H === 'dai.ly') return tidy(location.href);
    if (v) r = climb(v, 'a[href*="/video/"]', /\/video\/\w+/);
    return r ? tidy(r) : '';
  }
  if (H === 'vimeo.com') {
    if (/^\/(?:[\w-]+\/)*\d{5,}/.test(P)) return tidy(location.href);
    if (v) r = climb(v, 'a[href*="vimeo.com/"],a[href^="/"]', /\/\d{5,}(\/|$|\?)/);
    if (!r && /\/\d{5,}/.test(og)) r = og;
    return r ? tidy(r) : '';
  }
  if (H === 'soundcloud.com') {
    var seg2 = P.split('/').filter(Boolean);
    if (seg2.length >= 2 && !/^(you|stream|discover|search|upload|feed|charts|pages|settings|notifications|messages)$/.test(seg2[0])) return tidy(location.href);
    var badge = document.querySelector('a.playbackSoundBadge__titleLink');
    if (badge) return tidy(badge.href);
    return '';
  }
  if (v && /\/(video|videos|watch|reel|status)\//.test(og)) return og;
  return '';
})()
''';


/// TikTok in the in-app browser shows the video and nothing else: header, tabs, banners, login and
/// open-app prompts, comments and the action column are hidden, and a small round download button
/// follows whichever video is on screen (also while swiping to the next one).
const kTiktokScript = r"""
(function () {
  if (!/(^|\.)tiktok\.com$/.test(location.hostname)) return;
  if (window.__ibTt) { window.__ibTt(); return; }
  var CSS = [
    'header,[data-e2e="nav-header"],[data-e2e="top-login-button"],[data-e2e="header-login-button"],[class*="DivHeaderContainer"],[class*="DivTopNav"],',
    '[class*="DivBottomNav"],[class*="BottomNav"],[class*="TabBarContainer"],[class*="DivTabMenu"],[data-e2e="bottom-nav"],nav,',
    '[class*="BannerContainer"],[class*="AppBanner"],[class*="OpenApp"],[class*="DivOpenApp"],[class*="DownloadApp"],[class*="GetApp"],',
    '[class*="LoginContainer"],[class*="LoginModal"],[class*="DivLoginContainer"],[id*="login-modal"],[data-e2e="modal-close-inner-button"],',
    '[class*="DivCommentContainer"],[class*="CommentPanel"],[class*="CommentList"],[data-e2e*="comment"],',
    '[class*="DivActionItemContainer"],[class*="ActionBar"],[data-e2e="like-icon"],[data-e2e="share-icon"],[data-e2e="browse-like-icon"],',
    '[class*="DivVideoInfoContainer"],[class*="DivInfoContainer"],[data-e2e="video-desc"],[data-e2e="video-music"],[data-e2e="video-author-uniqueid"],',
    '[class*="DivSeoCarousel"],[class*="Footer"],[class*="Cookie"],[class*="cookie"],[class*="PromoBanner"],[class*="DivToast"]',
    '{display:none!important}',
    'body{overscroll-behavior:none}'
  ].join('');
  function css() {
    try {
      if (!document.getElementById('ibetoo-tt')) {
        var st = document.createElement('style'); st.id = 'ibetoo-tt'; st.textContent = CSS;
        (document.head || document.documentElement).appendChild(st);
      }
    } catch (e) {}
  }
  var btn = null, raf = 0, t0 = 0;
  function make() {
    if (btn && btn.isConnected) return btn;
    btn = document.createElement('div');
    btn.id = 'ibetoo-tt-dl';
    btn.setAttribute('role', 'button');
    btn.setAttribute('aria-label', 'تحميل');
    btn.style.cssText = 'position:fixed;z-index:2147483646;width:32px;height:32px;border-radius:50%;display:none;align-items:center;justify-content:center;' +
      'background:rgba(20,19,31,.45);box-shadow:0 1px 4px rgba(0,0,0,.25);-webkit-tap-highlight-color:transparent;touch-action:manipulation;' +
      'transition:opacity .18s;opacity:.85;left:0;top:0;will-change:transform';
    btn.innerHTML = '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4v11"/><path d="M7 11l5 5 5-5"/><path d="M5 20h14"/></svg>';
    var fire = function (e) {
      e.preventDefault(); e.stopPropagation();
      try { IbetooBridge.postMessage('{"type":"ttdl"}'); } catch (x) {}
    };
    btn.addEventListener('click', fire, true);
    btn.addEventListener('touchend', fire, true);
    ['touchstart', 'pointerdown', 'mousedown'].forEach(function (n) {
      btn.addEventListener(n, function (e) { e.stopPropagation(); }, true);
    });
    (document.body || document.documentElement).appendChild(btn);
    return btn;
  }
  function current() {
    var vs = document.querySelectorAll('video'), best = null, score = 0;
    for (var i = 0; i < vs.length; i++) {
      var r = vs[i].getBoundingClientRect();
      var vis = Math.max(0, Math.min(r.bottom, innerHeight) - Math.max(r.top, 0)) * Math.max(0, Math.min(r.right, innerWidth) - Math.max(r.left, 0));
      if (!vs[i].paused && !vs[i].ended) vis *= 3;
      if (vis > score) { score = vis; best = vs[i]; }
    }
    return score > innerWidth * innerHeight * 0.18 ? best : null;
  }
  function place() {
    raf = 0;
    css();
    var v = current(), b = make();
    if (!v) { b.style.display = 'none'; return; }
    var r = v.getBoundingClientRect();
    var right = Math.min(r.right, innerWidth), top = Math.max(r.top, 0), bottom = Math.min(r.bottom, innerHeight);
    var x = right - 32 - 12, y = top + (bottom - top) * 0.58 - 16;
    b.style.display = 'flex';
    b.style.transform = 'translate(' + Math.round(x) + 'px,' + Math.round(y) + 'px)';
  }
  function schedule() { if (!raf) raf = requestAnimationFrame(place); }
  window.__ibTt = schedule;
  css();
  schedule();
  setInterval(function () { if (!document.hidden) schedule(); }, 400);
  ['scroll', 'touchmove', 'touchend', 'resize', 'transitionend', 'play', 'loadeddata'].forEach(function (n) {
    document.addEventListener(n, schedule, { capture: true, passive: true });
  });
})();
""";

/// True when the address belongs to TikTok: the page shows its own small download button there.
bool isTiktokUrl(String? url) => profileFor(url)?.id == 'tiktok';
