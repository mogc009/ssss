import 'dart:convert';
import 'adult_guard.dart';

String? _cached;

/// Page-side shield, injected on every page whatever the ad-blocker setting is: it removes frames,
/// images, videos and links that point to adult hosts and stops pop-ups to them. Main-frame
/// navigations are refused on the Dart side (see browser_screen.dart).
String adultShieldScript() {
  return _cached ??= _build();
}

String _build() {
  final domains = jsonEncode(AdultGuard.domainList);
  final stems = jsonEncode(AdultGuard.hostStemList);
  final tlds = jsonEncode(AdultGuard.tldList);
  return '''
(function(){
  if (window.__ibShield) return; window.__ibShield = true;
  var D = {}; $domains.forEach(function(d){ D[d] = 1; });
  var STEMS = $stems, TLDS = $tlds;
  var SEX = /^(free|live|arab\\w{0,5}|hot|gay|teen|desi|wild|real|best|top|my|the|only|fun|easy|direct|mega|super|hd|bbw|mom|big|black|asian)?sex(cam|video|videos|vid|tube|chat|movie|movies|film|films|story|stories|pic|pics|photo|photos|ar|arab|live|club|zone|world|hd|clip|clips|toy|toys|shop|cartoon|gratis|tv|dir|tape|xx)?\$/;
  var SAFE = {essex:1,sussex:1,middlesex:1,wessex:1,sexton:1,sextant:1};
  var cache = {};
  function adultHost(h){
    h = (h||'').toLowerCase().replace(/^www\\d*\\./,''); if (!h) return false;
    if (h in cache) return cache[h];
    var r = false, p = h.split('.');
    for (var i = 0; i < p.length - 1 && !r; i++) { if (D[p.slice(i).join('.')]) r = true; }
    if (!r && TLDS.indexOf(p[p.length-1]) >= 0) r = true;
    for (var j = 0; j < p.length - 1 && !r; j++) {
      var l = p[j]; if (l.length < 3 || SAFE[l]) continue;
      for (var k = 0; k < STEMS.length; k++) { if (l.indexOf(STEMS[k]) >= 0) { r = true; break; } }
      if (!r) { var t = l.split(/[-_]/); for (var m = 0; m < t.length; m++) { if (t[m] === 'sex' || t[m] === 'sexy' || t[m] === 'sexo') r = true; } }
      if (!r && SEX.test(l)) r = true;
    }
    cache[h] = r; return r;
  }
  function adultUrl(u){
    try { var a = new URL(u, location.href); return (a.protocol === 'http:' || a.protocol === 'https:') && adultHost(a.hostname); } catch (e) { return false; }
  }
  var origOpen = window.open;
  window.open = function(u){ if (u && adultUrl(String(u))) return null; return origOpen.apply(window, arguments); };
  function scan(root){
    var q = (root.querySelectorAll ? root : document).querySelectorAll('iframe[src],img[src],video[src],source[src],embed[src],a[href]');
    for (var i = 0; i < q.length; i++) {
      var e = q[i], tag = e.tagName;
      if (tag === 'A') { if (adultUrl(e.href)) { e.removeAttribute('href'); e.style.pointerEvents = 'none'; e.style.opacity = '.3'; } }
      else if (adultUrl(e.src)) { if (tag === 'IFRAME' || tag === 'EMBED') e.remove(); else { e.removeAttribute('src'); e.style.display = 'none'; } }
    }
  }
  var pend = false;
  function later(){ if (pend) return; pend = true; requestAnimationFrame(function(){ pend = false; scan(document); }); }
  scan(document);
  new MutationObserver(later).observe(document.documentElement, {childList: true, subtree: true});
})();
''';
}
