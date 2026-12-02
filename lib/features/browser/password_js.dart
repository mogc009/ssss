import 'dart:convert';

/// A login the person just typed on a page.
class PasswordCapture {
  final String host, user, pass;
  const PasswordCapture({required this.host, required this.user, required this.pass});
}

/// Reads a `pwsave` message from the page script. [pageHost] is the host of the address bar:
/// the page's own claim about its host is never trusted. Returns null for anything unusable.
PasswordCapture? parsePasswordMessage(Map<String, dynamic> data, String pageHost) {
  if (data['type'] != 'pwsave') return null;
  final pass = data['pass'];
  final user = data['user'];
  if (pass is! String || pass.isEmpty || pass.length > 256) return null;
  final u = user is String ? user.trim() : '';
  if (u.length > 256) return null;
  final host = pageHost.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  if (host.isEmpty) return null;
  return PasswordCapture(host: host, user: u, pass: pass);
}

/// The host a saved login is stored under (same rule as [parsePasswordMessage]).
String passwordHostOf(String? url) {
  final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
  return h.replaceFirst(RegExp(r'^www\.'), '');
}

/// JS that fills the visible login form: user name field before the password field, then the password,
/// with the events that React/Vue forms listen to.
String passwordFillScript(String user, String pass) => 'window.__ibFill && window.__ibFill(${jsonEncode(user)}, ${jsonEncode(pass)});';

/// Injected on every page: reports a submitted login (form submit, click on a button next to a filled
/// password field, Enter in the password field) and tells Dart when a password field is on screen.
const kPasswordScript = r'''
(function () {
  if (window.__ibPw) return;
  window.__ibPw = true;
  function post(o) { try { IbetooBridge.postMessage(JSON.stringify(o)); } catch (e) {} }
  function vis(el) {
    if (!el || !el.getBoundingClientRect) return false;
    var r = el.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) return false;
    var cs = getComputedStyle(el);
    return cs.visibility !== 'hidden' && cs.display !== 'none';
  }
  function pwFields(scope) {
    return Array.prototype.filter.call((scope || document).querySelectorAll('input[type=password]'), vis);
  }
  var SKIP = ':not([type=password]):not([type=hidden]):not([type=checkbox]):not([type=radio]):not([type=submit]):not([type=button]):not([type=search]):not([type=file]):not([type=image])';
  function userFor(pw) {
    var scope = pw.form || document;
    var all = Array.prototype.slice.call(scope.querySelectorAll('input' + SKIP)).filter(vis);
    var before = all.filter(function (c) { return c.compareDocumentPosition(pw) & Node.DOCUMENT_POSITION_FOLLOWING; });
    var best = null;
    for (var i = 0; i < before.length; i++) {
      var c = before[i], k = ((c.autocomplete || '') + ' ' + (c.name || '') + ' ' + (c.id || '') + ' ' + (c.type || '')).toLowerCase();
      if (/user|email|mail|login|phone|tel|account/.test(k)) best = c;
    }
    if (!best && before.length) best = before[before.length - 1];
    return best;
  }
  function hiddenUser(scope) {
    var hs = (scope || document).querySelectorAll('input[type=hidden]');
    for (var i = 0; i < hs.length; i++) {
      var k = ((hs[i].name || '') + ' ' + (hs[i].id || '')).toLowerCase();
      if (/identifier|email|user|login/.test(k) && hs[i].value) return hs[i].value;
    }
    return '';
  }
  var lastKey = '', lastAt = 0;
  function snapshot(scopeEl) {
    try {
      var scope = (scopeEl && scopeEl.closest && scopeEl.closest('form')) || document;
      var pws = pwFields(scope).filter(function (p) { return p.value && p.value.length; });
      if (!pws.length) return;
      var pw = pws[0], u = userFor(pw), user = (u && u.value) || hiddenUser(scope.nodeType === 1 ? scope : document);
      var key = user + '\u0001' + pw.value, now = Date.now();
      if (key === lastKey && now - lastAt < 4000) return;
      lastKey = key; lastAt = now;
      post({ type: 'pwsave', host: location.hostname, user: user || '', pass: pw.value });
    } catch (e) {}
  }
  document.addEventListener('submit', function (e) { snapshot(e.target); }, true);
  document.addEventListener('click', function (e) {
    var t = e.target;
    var b = t && t.closest && t.closest('button,[type=submit],[role=button],input[type=button],a');
    if (b) snapshot(b);
  }, true);
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && e.target && e.target.type === 'password') snapshot(e.target);
  }, true);

  // Tell Dart a login form is on screen (once each time one appears).
  var seen = false, timer = null;
  function scan() {
    timer = null;
    var has = pwFields().length > 0;
    if (has && !seen) post({ type: 'pwfield', host: location.hostname });
    seen = has;
  }
  function later() { if (!timer) timer = setTimeout(scan, 400); }
  try { new MutationObserver(later).observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {}
  document.addEventListener('focusin', function (e) { if (e.target && e.target.type === 'password') { seen = false; later(); } }, true);
  later();

  function setVal(el, v) {
    var d = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value') || Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    if (d && d.set) d.set.call(el, v); else el.value = v;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  window.__ibFill = function (user, pass) {
    var pws = pwFields();
    if (!pws.length) return false;
    var pw = pws[0], u = userFor(pw);
    if (u && user) setVal(u, user);
    setVal(pw, pass);
    return true;
  };
})();
''';
