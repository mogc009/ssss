import '../../../core/safety/adult_shield_script.dart';
import '../sniffer.dart';

/// Ids of the scripts the app registers with the engine.
const String kScriptShield = 'adult_shield';
const String kScriptSniffer = 'sniffer';
const String kScriptScrollbars = 'no_scrollbars';
const String kScriptYtClean = 'yt_clean';
const String kScriptTiktok = 'tiktok_dl';

/// Chat channel the page scripts post to; the sniffer script keeps its old JSON messages inside it.
const String kChannelBridge = 'ib';
const String kChannelTiktok = 'tiktok_dl';

/// Old page scripts talk to `IbetooBridge.postMessage(json)`; this routes it to the engine bridge.
const String kBridgeShim =
    "var IbetooBridge={postMessage:function(s){try{window.__ibPost('$kChannelBridge',s)}catch(e){}}};\n";

/// Hides every scroll bar inside web pages; scrolling by touch is unchanged.
const String kHideScrollbarsScript =
    '''(function(){try{if(document.getElementById('ib-noscroll'))return;var s=document.createElement('style');s.id='ib-noscroll';s.textContent='html,body,*{scrollbar-width:none!important}*::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}';(document.head||document.documentElement).appendChild(s);}catch(e){}})();''';

/// TikTok keeps its own look. This adds ONE small white round download button (34dp, dark 15dp arrow)
/// under the share icon of the video on screen, and moves it to the next video while swiping.
/// It posts the canonical address of the video to the app: {url: https://www.tiktok.com/@user/video/id}.
const String kTiktokDlScript = r'''
(function () {
  if (!/(^|\.)tiktok\.com$/.test(location.hostname)) return;
  if (window.__ibTtDl) { window.__ibTtDl.place(); return; }
  var SIZE = 34, active = null, raf = 0, btn = null;
  var seen = new Map();
  function canonical(el) {
    var scope = el;
    for (var i = 0; i < 8 && scope && scope !== document.body; i++) {
      var a = scope.querySelector && scope.querySelector('a[href*="/video/"]');
      if (a) { try { return new URL(a.href, location.href).href.split('?')[0]; } catch (e) {} }
      scope = scope.parentElement;
    }
    var m = location.pathname.match(/^\/(@[^\/]+)\/video\/(\d+)/);
    if (m) return 'https://www.tiktok.com/' + m[1] + '/video/' + m[2];
    var og = document.querySelector('link[rel="canonical"]');
    if (og && /\/video\/\d+/.test(og.href)) return og.href.split('?')[0];
    return location.href.split('?')[0];
  }
  function make() {
    if (btn && btn.isConnected) return btn;
    btn = document.createElement('div');
    btn.id = 'ibetoo-tt-dl';
    btn.setAttribute('role', 'button');
    btn.setAttribute('aria-label', 'تحميل');
    btn.style.cssText = 'position:fixed;left:0;top:0;z-index:2147483646;width:' + SIZE + 'px;height:' + SIZE + 'px;border-radius:50%;' +
      'display:none;align-items:center;justify-content:center;background:#fff;box-shadow:0 1px 6px rgba(0,0,0,.3);' +
      '-webkit-tap-highlight-color:transparent;touch-action:manipulation;will-change:transform';
    btn.innerHTML = '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="#17142E" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4v13"/><path d="M6.5 12l5.5 5.5 5.5-5.5"/></svg>';
    var fire = function (e) {
      e.preventDefault(); e.stopPropagation();
      var host = active && (active.closest('article') || active.parentElement);
      try { window.__ibPost('tiktok_dl', JSON.stringify({ url: canonical(host || document.body) })); } catch (x) {}
    };
    btn.addEventListener('click', fire, true);
    ['touchstart', 'touchend', 'pointerdown', 'pointerup', 'mousedown'].forEach(function (n) {
      btn.addEventListener(n, function (e) { e.stopPropagation(); if (n === 'touchend') fire(e); }, true);
    });
    (document.body || document.documentElement).appendChild(btn);
    return btn;
  }
  function railShare(host) {
    var scope = host;
    for (var i = 0; i < 6 && scope && scope !== document.body; i++) {
      var s = scope.querySelector('[data-e2e="share-icon"],[data-e2e="browse-share-icon"],button[aria-label*="hare"],[aria-label*="شارك"]');
      if (s) return s;
      scope = scope.parentElement;
    }
    return null;
  }
  function place() {
    raf = 0;
    var b = make();
    if (!active || !active.isConnected) { b.style.display = 'none'; return; }
    var vr = active.getBoundingClientRect();
    if (vr.bottom < 80 || vr.top > innerHeight - 80) { b.style.display = 'none'; return; }
    var host = active.closest('article') || active.parentElement;
    var share = host && railShare(host);
    var x, y;
    if (share) {
      var r = (share.closest('button') || share).getBoundingClientRect();
      x = r.left + (r.width - SIZE) / 2;
      y = r.bottom + 14;
    } else {
      x = Math.min(vr.right, innerWidth) - SIZE - 12;
      y = Math.max(vr.top, 0) + (Math.min(vr.bottom, innerHeight) - Math.max(vr.top, 0)) * 0.62;
    }
    x = Math.max(4, Math.min(innerWidth - SIZE - 4, x));
    y = Math.max(60, Math.min(innerHeight - SIZE - 60, y));
    b.style.display = 'flex';
    b.style.transform = 'translate(' + Math.round(x) + 'px,' + Math.round(y) + 'px)';
  }
  function schedule() { if (!raf) raf = requestAnimationFrame(place); }
  var io = null;
  try {
    io = new IntersectionObserver(function (list) {
      list.forEach(function (en) { seen.set(en.target, en.isIntersecting ? en.intersectionRatio : 0); });
      var best = null, score = 0.5;
      seen.forEach(function (ratio, el) { if (el.isConnected && ratio > score) { score = ratio; best = el; } });
      if (best) active = best;
      schedule();
    }, { threshold: [0, 0.25, 0.5, 0.6, 0.75, 0.9, 1] });
  } catch (e) {}
  function watch() {
    var vs = document.querySelectorAll('video');
    for (var i = 0; i < vs.length; i++) {
      if (!vs[i].__ibWatched) { vs[i].__ibWatched = true; if (io) io.observe(vs[i]); }
    }
    if (!active && vs.length) active = vs[0];
    schedule();
  }
  try { new MutationObserver(function () { watch(); }).observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {}
  ['scroll', 'resize', 'transitionend', 'touchend'].forEach(function (n) {
    document.addEventListener(n, schedule, { capture: true, passive: true });
  });
  setInterval(function () { if (!document.hidden) schedule(); }, 600);
  window.__ibTtDl = { place: schedule };
  watch();
})();
''';

Map<String, Object?> _script(String id, List<String> matches, String js, {String runAt = 'document_start', String world = 'content'}) =>
    {'id': id, 'matches': matches, 'js': js, 'runAt': runAt, 'world': world};

const List<String> _all = ['*://*/*'];
const List<String> _youtube = ['*://*.youtube.com/*'];

/// The YouTube clean-up script, registered only when the person turned that setting on.
Map<String, Object?> youtubeCleanScript() => _script(kScriptYtClean, _youtube, kYoutubeCleanScript, runAt: 'document_start');

/// The scripts that are always registered with the engine.
List<Map<String, Object?>> standardScripts() => [
      _script(kScriptShield, _all, adultShieldScript()),
      // The sniffer hooks the page's own fetch and XMLHttpRequest, so it runs in the page world.
      _script(kScriptSniffer, _all, kBridgeShim + kSnifferScript, runAt: 'document_start', world: 'page'),
      _script(kScriptScrollbars, _all, kHideScrollbarsScript, runAt: 'document_end'),
      _script(kScriptTiktok, ['*://*.tiktok.com/*'], kTiktokDlScript, runAt: 'document_end'),
    ];
