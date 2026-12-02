import 'dart:convert';
import 'ad_hosts.dart';
import 'ad_hosts_extra.dart';

/// Cosmetic rules: containers that only ever hold advertising. Specific on purpose,
/// so real content is never hidden.
const kAdCss = r'''
ins.adsbygoogle,.adsbygoogle,[id^="google_ads"],[id^="div-gpt-ad"],[id^="aswift_"],[class*="adsbox"],
[class*="banner-ad"],[class*="bannerad"],[class*="ad-banner"],[class*="adbanner"],[class*="ad-container"],
[class*="ad-wrapper"],[class*="ads-wrapper"],[class*="advert"],[id*="advert"],[class*="sponsor-ad"],
[class*="popunder"],[class*="pop-under"],[id*="popunder"],[class*="ad_unit"],[id^="ad_"],[id^="ads_"],
[id$="_ad"],[id$="-ad"],[class^="ad-"],[class^="ads-"],[class*=" ad-"],[class*=" ads-"],
iframe[src*="doubleclick"],iframe[src*="googlesyndication"],iframe[src*="adsterra"],iframe[src*="exoclick"],
iframe[src*="popads"],iframe[src*="propeller"],iframe[src*="juicyads"],iframe[src*="mgid"],
iframe[src*="taboola"],iframe[src*="outbrain"],iframe[id^="google_ads"],a[href*="doubleclick.net"],
a[href*="googleadservices"],a[href*="adsterra"],a[href*="exoclick"],a[href*="popcash"],a[href*="propellerads"],
.taboola,.OUTBRAIN,[id^="taboola-"],[id^="outbrain"],[data-ad-slot],[data-adunit],[data-google-query-id],
.vjs-ad-loading,.jw-ad,.jw-flag-ads .jw-ad-overlay,.ima-ad-container,.video-ads,.ytp-ad-module,
#onetrust-banner-sdk,#onetrust-consent-sdk,#CybotCookiebotDialog,.cc-window,.cookie-notice,.cookie-banner,
[id*="cookie-banner"],[id*="cookie-consent"],[class*="cookie-consent"],[class*="gdpr"],.fc-consent-root,
.adblock-modal,.adblock-notice,[class*="adblock"],[id*="adblock"],[class*="anti-adblock"],
[class*="push-notification"],[id*="push-notif"],.pn-overlay{display:none!important;visibility:hidden!important;
height:0!important;max-height:0!important;min-height:0!important;overflow:hidden!important;pointer-events:none!important}
''';

/// Builds the script injected into pages. [soft] keeps only the pop-up guard (supported sites),
/// the full version also filters requests, removes ad nodes and click-catching overlays.
String buildAdBlockScript({required bool soft}) {
  final hosts = jsonEncode([...kAdHosts, ...kAdultAdHosts, ...kGamblingAdHosts]);
  final allow = jsonEncode(kAllowHosts.toList());
  final css = jsonEncode(kAdCss.replaceAll('\n', ''));
  return '''
(function () {
  if (window.__ibAd) return;
  var SOFT = ${soft ? 'true' : 'false'};
  var ADS = {}, ALLOW = {};
  ${hosts}.forEach(function (h) { ADS[h] = 1; });
  ${allow}.forEach(function (h) { ALLOW[h] = 1; });
  var count = 0, sent = 0, lastGesture = 0, timer = null;

  function depth(host, set) {
    var h = String(host || '').toLowerCase(), d = 0;
    for (;;) {
      if (set[h]) return d;
      var i = h.indexOf('.');
      if (i < 0) return -1;
      h = h.slice(i + 1); d++;
    }
  }
  function blockedHost(host) {
    var a = depth(host, ADS);
    if (a < 0) return false;
    var b = depth(host, ALLOW);
    return b < 0 || a < b;
  }
  function hostOf(u) {
    try { return new URL(u, location.href).hostname; } catch (e) { return ''; }
  }
  function blockedUrl(u) { return !!u && blockedHost(hostOf(u)); }
  // Sign-in providers ("Sign in with Google / Apple / Microsoft / Facebook / GitHub / X"): never treated as pop-up ads.
  // The WebView has no second window, so these open in this tab and come back to the site by redirect.
  function isIdp(u) {
    try {
      var x = new URL(u, location.href), h = x.hostname.toLowerCase(), p = x.pathname.toLowerCase();
      if (h === 'accounts.google.com' || h === 'appleid.apple.com' || h === 'login.microsoftonline.com' || h === 'login.live.com' || h === 'id.twitch.tv') return true;
      if ((h === 'facebook.com' || h.endsWith('.facebook.com')) && (p.indexOf('/dialog/oauth') >= 0 || p.indexOf('/login') >= 0 || p.indexOf('/plugins/login') >= 0)) return true;
      if (h === 'github.com' && p.indexOf('/login') === 0) return true;
      if ((h === 'twitter.com' || h === 'x.com' || h === 'api.twitter.com') && (p.indexOf('oauth') >= 0 || p.indexOf('/i/flow/login') >= 0 || p.indexOf('authorize') >= 0)) return true;
      return false;
    } catch (e) { return false; }
  }
  function hit() {
    count++;
    if (timer) return;
    timer = setTimeout(function () {
      timer = null;
      if (count !== sent && window.IbetooBridge) {
        sent = count;
        try { IbetooBridge.postMessage(JSON.stringify({ type: 'adblock', n: count })); } catch (e) {}
      }
    }, 1500);
  }
  window.__ibAd = { hit: hit, count: function () { return count; } };

  // A real touch or key press in the last second means the person did it, not a script.
  function mark() { lastGesture = Date.now(); }
  var lastTap = 0, pressAt = 0, pressTimer = null, longPress = false;
  function anchorOf(el) {
    while (el && el.nodeType === 1 && el.tagName !== 'A') el = el.parentNode;
    return el && el.nodeType === 1 ? el : null;
  }
  function playerish(el) {
    for (var i = 0; el && el.nodeType === 1 && i < 8; i++, el = el.parentNode) {
      var t = el.tagName;
      if (t === 'VIDEO' || t === 'IFRAME' || t === 'EMBED' || t === 'OBJECT' || t === 'CANVAS') return true;
      var k = ((el.className && el.className.baseVal === undefined ? el.className : '') + ' ' + (el.id || '')).toLowerCase();
      if (/(play|player|video|jw-|vjs|plyr|overlay|cover|mask|layer|click)/.test(k)) return true;
    }
    return false;
  }
  function tapMsg(e) {
    var n = Date.now();
    if (n - lastTap < 150 || !window.IbetooBridge) return;
    lastTap = n;
    var a = anchorOf(e && e.target), link = '';
    if (a) { var hh = hostOf(a.getAttribute('href') || ''); if (hh && hh !== location.hostname) link = hh; else if (hh) link = hh; }
    var msg = { type: 'tap', link: link, player: !link && playerish(e && e.target) };
    try { IbetooBridge.postMessage(JSON.stringify(msg)); } catch (x) {}
  }
  // A finger held for half a second is the person opening something on purpose (new-window links, pop-ups).
  window.addEventListener('touchstart', function (e) {
    if (!e.isTrusted) return;
    longPress = false; pressAt = Date.now();
    clearTimeout(pressTimer);
    pressTimer = setTimeout(function () { longPress = true; }, 500);
  }, { capture: true, passive: true });
  ['touchend', 'touchcancel'].forEach(function (t) {
    window.addEventListener(t, function () { clearTimeout(pressTimer); setTimeout(function () { longPress = false; }, 1200); }, { capture: true, passive: true });
  });
  ['pointerdown', 'touchstart', 'touchend', 'mousedown', 'click', 'keydown'].forEach(function (t) {
    window.addEventListener(t, function (e) {
      if (!e.isTrusted) return;
      mark();
      if (!SOFT && (t === 'pointerdown' || t === 'click' || t === 'keydown')) tapMsg(e);
    }, { capture: true, passive: true });
  });
  function gesture() { return Date.now() - lastGesture < 1000; }

  // Pop-ups: on supported sites window.open needs a fresh gesture and never goes to an ad host.
  // Everywhere else it is refused (the first tap on a player is what opens the ad), unless the finger was held.
  var realOpen = window.open;
  var stub = function () {
    var w = { closed: false, opener: null, focus: function () {}, blur: function () {}, close: function () { w.closed = true; },
      postMessage: function () {}, location: { href: '', assign: function () {}, replace: function () {} },
      document: { write: function () {}, writeln: function () {}, close: function () {}, open: function () {} } };
    return w;
  };
  window.open = function (u) {
    if (u && isIdp(u)) {
      try { location.assign(new URL(u, location.href).href); } catch (e) {}
      return stub();
    }
    if (blockedUrl(u)) { hit(); return stub(); }
    if (SOFT) {
      if (!gesture()) { hit(); return null; }
      return realOpen.apply(window, arguments);
    }
    if (!longPress) { hit(); return stub(); }
    return realOpen.apply(window, arguments);
  };

  if (SOFT) return;

  // Click hijack: links to ad hosts, new-window links to other sites, transparent click-catching layers.
  function sameSite(h) {
    h = String(h || '').toLowerCase();
    var me = location.hostname.toLowerCase();
    if (!h || h === me) return true;
    var a = h.split('.').slice(-2).join('.'), b = me.split('.').slice(-2).join('.');
    return a === b;
  }
  function isTrap(el) {
    if (!el || el.nodeType !== 1 || el === document.body || el === document.documentElement) return false;
    var tag = el.tagName;
    if (tag === 'VIDEO' || tag === 'AUDIO' || tag === 'CANVAS' || tag === 'INPUT' || tag === 'BUTTON' || tag === 'SELECT' || tag === 'TEXTAREA') return false;
    var cs = getComputedStyle(el);
    if (cs.position !== 'fixed' && cs.position !== 'absolute') return false;
    var r = el.getBoundingClientRect();
    if (r.width < innerWidth * 0.5 || r.height < innerHeight * 0.4) return false;
    var z = parseInt(cs.zIndex, 10) || 0;
    var ghost = parseFloat(cs.opacity) < 0.05 || transparent(el);
    if (tag === 'IFRAME') {
      var ih = hostOf(el.src);
      return ghost && !!ih && !sameSite(ih) && depth(ih, ALLOW) < 0;
    }
    if (!ghost) return false;
    var a = tag === 'A' ? el : null;
    if (a) return !sameSite(hostOf(a.getAttribute('href') || '')) || a.target === '_blank';
    return cs.position === 'fixed' && z >= 999;
  }
  function removeTrap(e) {
    var stack = document.elementsFromPoint ? document.elementsFromPoint(e.clientX, e.clientY) : [e.target];
    for (var i = 0; i < stack.length && i < 6; i++) {
      var el = stack[i];
      if (el.tagName === 'VIDEO') return false;
      if (isTrap(el)) {
        el.remove(); hit();
        e.preventDefault(); e.stopImmediatePropagation();
        // pass the tap to what was underneath, so one tap still starts the video
        try {
          var under = document.elementsFromPoint(e.clientX, e.clientY)[0];
          if (under && under.click) under.click();
        } catch (x) {}
        return true;
      }
    }
    return false;
  }
  document.addEventListener('click', function (e) {
    if (e.isTrusted && typeof e.clientX === 'number' && !longPress && removeTrap(e)) return;
    var el = e.target;
    while (el && el.nodeType === 1 && el.tagName !== 'A') el = el.parentNode;
    if (!el || el.nodeType !== 1) return;
    var href = el.getAttribute('href') || '';
    if (blockedUrl(href) || (!e.isTrusted && el.target === '_blank')) {
      e.preventDefault(); e.stopImmediatePropagation(); hit(); return;
    }
    if (el.target === '_blank' || el.target === '_new') {
      if (isIdp(href)) { el.target = '_self'; return; }
      var h = hostOf(href);
      if (sameSite(h)) { el.target = '_self'; }
      else if (!longPress) { e.preventDefault(); e.stopImmediatePropagation(); hit(); }
    }
  }, true);
  var realClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (this.href && isIdp(this.href)) { this.target = '_self'; return realClick.apply(this, arguments); }
    if (blockedUrl(this.href) || (!gesture() && this.target === '_blank')) { hit(); return; }
    return realClick.apply(this, arguments);
  };

  // Network: ad requests never leave the page.
  if (window.fetch) {
    var realFetch = window.fetch;
    window.fetch = function (input) {
      var u = typeof input === 'string' ? input : (input && input.url);
      if (blockedUrl(u)) { hit(); return Promise.reject(new TypeError('blocked')); }
      return realFetch.apply(this, arguments);
    };
  }
  var xo = XMLHttpRequest.prototype.open, xs = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (m, u) { this.__ibBlocked = blockedUrl(u); return xo.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    if (this.__ibBlocked) { hit(); try { this.abort(); } catch (e) {} return; }
    return xs.apply(this, arguments);
  };
  if (navigator.sendBeacon) {
    var sb = navigator.sendBeacon.bind(navigator);
    navigator.sendBeacon = function (u) { if (blockedUrl(u)) { hit(); return true; } return sb.apply(null, arguments); };
  }
  function guardSrc(proto, prop) {
    var d = Object.getOwnPropertyDescriptor(proto, prop);
    if (!d || !d.set) return;
    Object.defineProperty(proto, prop, {
      configurable: true, enumerable: d.enumerable, get: d.get,
      set: function (v) { if (blockedUrl(v)) { hit(); return; } d.set.call(this, v); }
    });
  }
  guardSrc(HTMLScriptElement.prototype, 'src');
  guardSrc(HTMLIFrameElement.prototype, 'src');
  guardSrc(HTMLImageElement.prototype, 'src');
  var sa = Element.prototype.setAttribute;
  Element.prototype.setAttribute = function (n, v) {
    if ((n === 'src' || n === 'href') && /^(SCRIPT|IFRAME|IMG|LINK|EMBED|OBJECT)\$/.test(this.tagName) && blockedUrl(v)) { hit(); return; }
    return sa.apply(this, arguments);
  };

  // Style: hide the ad containers as early as possible.
  function addCss() {
    if (document.getElementById('__ibAdCss')) return;
    var s = document.createElement('style');
    s.id = '__ibAdCss';
    s.textContent = ${css};
    (document.head || document.documentElement).appendChild(s);
  }
  addCss();
  document.addEventListener('DOMContentLoaded', addCss);

  // DOM: remove ad frames, click-catching overlays and "turn off your ad blocker" walls.
  var WALL = /ad\\s?-?block|ads? blocker|disable.{0,20}(ad|block)|whitelist|turn off.{0,15}(ad|block)|مانع الإعلانات|حاجب الإعلانات|أوقف.{0,15}(مانع|حاجب)|عطّل.{0,15}(مانع|حاجب)|عطل.{0,15}(مانع|حاجب)/i;
  function bigFixed(el) {
    var cs = getComputedStyle(el);
    if (cs.position !== 'fixed' && cs.position !== 'absolute') return false;
    var r = el.getBoundingClientRect();
    return r.width >= innerWidth * 0.8 && r.height >= innerHeight * 0.6;
  }
  function transparent(el) {
    var cs = getComputedStyle(el);
    if (parseFloat(cs.opacity) < 0.05) return true;
    var bg = cs.backgroundColor;
    var empty = bg === 'rgba(0, 0, 0, 0)' || bg === 'transparent';
    return empty && cs.backgroundImage === 'none' && !(el.textContent || '').trim() && !el.querySelector('img,video,canvas,svg,input,button,a');
  }
  function sweepNode(n) {
    if (n.nodeType !== 1) return;
    var tag = n.tagName;
    if ((tag === 'IFRAME' || tag === 'SCRIPT' || tag === 'IMG') && blockedUrl(n.src)) { n.remove(); hit(); return; }
    if (tag === 'DIV' || tag === 'A' || tag === 'SPAN' || tag === 'SECTION' || tag === 'ASIDE') {
      var z = parseInt(getComputedStyle(n).zIndex, 10) || 0;
      if (z > 999 && bigFixed(n)) {
        if (transparent(n)) { n.remove(); hit(); return; }
        if (WALL.test((n.textContent || '').slice(0, 600))) {
          n.remove(); hit();
          document.documentElement.style.setProperty('overflow', 'auto', 'important');
          if (document.body) document.body.style.setProperty('overflow', 'auto', 'important');
        }
      }
    }
  }
  var pending = [], queued = false;
  function flush() {
    queued = false;
    var list = pending; pending = [];
    for (var i = 0; i < list.length && i < 60; i++) {
      try { sweepNode(list[i]); } catch (e) {}
    }
  }
  var mo = new MutationObserver(function (muts) {
    for (var i = 0; i < muts.length; i++) {
      var added = muts[i].addedNodes;
      for (var j = 0; j < added.length; j++) if (added[j].nodeType === 1) pending.push(added[j]);
    }
    if (pending.length && !queued) { queued = true; setTimeout(flush, 250); }
  });
  function start() {
    var root = document.documentElement;
    if (root) mo.observe(root, { childList: true, subtree: true });
  }
  start();
  document.addEventListener('DOMContentLoaded', function () {
    var all = document.querySelectorAll('iframe,div,a');
    for (var i = 0; i < all.length && i < 400; i++) pending.push(all[i]);
    if (!queued) { queued = true; setTimeout(flush, 100); }
  });
})();
''';
}
