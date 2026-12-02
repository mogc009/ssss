import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'gecko_scripts.dart';

/// One event from the native side. [type] is the event name, [data] the full map (it also holds tabId).
class GeckoEvent {
  final String tabId; // '' for events that belong to no tab (adblock state)
  final String type;
  final Map<String, dynamic> data;
  const GeckoEvent(this.tabId, this.type, this.data);

  static GeckoEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'];
    if (type is! String || type.isEmpty) return null;
    final id = raw['tabId'];
    return GeckoEvent(id == null ? '' : '$id', type, {for (final e in raw.entries) '${e.key}': e.value});
  }

  String str(String key) {
    final v = data[key];
    return v is String ? v : '';
  }

  bool flag(String key) => data[key] == true;
}

/// A page that failed to load.
class GeckoError {
  final String url, code, category;
  const GeckoError(this.url, this.code, this.category);

  /// Short Arabic reason for the error page.
  String get reason {
    final c = category.toLowerCase();
    if (c.contains('cert') || c.contains('ssl') || c.contains('security') || c.contains('tls')) {
      return 'شهادة الأمان للموقع غير صالحة، تم إيقاف الاتصال لحمايتك.';
    }
    if (c.contains('dns') || c.contains('host') || c.contains('uri')) return 'عنوان الموقع مش موجود';
    if (c.contains('network') || c.contains('connect') || c.contains('offline') || c.contains('net')) return 'مفيش اتصال بالموقع';
    if (c.contains('time')) return 'الموقع اتأخر في الرد';
    return code.isEmpty ? 'تعذر فتح الصفحة' : 'تعذر فتح الصفحة ($code)';
  }

  bool get isCertificate {
    final c = category.toLowerCase();
    return c.contains('cert') || c.contains('ssl') || c.contains('security') || c.contains('tls');
  }
}

/// The state of one browser tab. The native side owns the page; this object mirrors it for the UI.
class GeckoTab {
  GeckoTab(this.id, {required this.isPrivate, bool desktop = false}) : desktop = ValueNotifier<bool>(desktop);

  final String id;
  final bool isPrivate;
  final url = ValueNotifier<String>('');
  final title = ValueNotifier<String>('');
  final progress = ValueNotifier<double>(0); // 0..1
  final loading = ValueNotifier<bool>(false);
  final canGoBack = ValueNotifier<bool>(false);
  final canGoForward = ValueNotifier<bool>(false);
  final secure = ValueNotifier<bool>(false);
  final trackingBlocked = ValueNotifier<int>(0);
  final fullscreen = ValueNotifier<bool>(false);
  final findCurrent = ValueNotifier<int>(0);
  final findTotal = ValueNotifier<int>(0);
  final error = ValueNotifier<GeckoError?>(null);
  final ValueNotifier<bool> desktop;
  bool closed = false;

  /// Applies a native event to this tab's state (pure, no channel calls).
  void apply(GeckoEvent e) {
    final d = e.data;
    switch (e.type) {
      case 'url':
        final u = e.str('url');
        if (u.isNotEmpty) url.value = u;
        if (d['secure'] is bool) secure.value = d['secure'] as bool;
        break;
      case 'nav':
        if (d['canGoBack'] is bool) canGoBack.value = d['canGoBack'] as bool;
        if (d['canGoForward'] is bool) canGoForward.value = d['canGoForward'] as bool;
        break;
      case 'loading':
        if (e.flag('loading')) {
          final u = e.str('url');
          if (u.isNotEmpty) {
            url.value = u;
            secure.value = u.startsWith('https://');
          }
          loading.value = true;
          progress.value = 0.05;
          error.value = null;
          trackingBlocked.value = 0;
        } else {
          loading.value = false;
          progress.value = 1;
        }
        break;
      case 'progress':
        progress.value = normalizeProgress(d['progress']);
        break;
      case 'title':
        title.value = e.str('title');
        break;
      case 'error':
        loading.value = false;
        error.value = GeckoError(e.str('url'), '${d['code'] ?? ''}', '${d['category'] ?? ''}');
        break;
      case 'blocked':
        final b = d['count'];
        if (b is num) trackingBlocked.value = b.toInt();
        break;
      case 'fullscreen':
        fullscreen.value = e.flag('on');
        break;
      case 'find':
        findCurrent.value = d['current'] is num ? (d['current'] as num).toInt() : 0;
        findTotal.value = d['total'] is num ? (d['total'] as num).toInt() : 0;
        break;
    }
  }

  void dispose() {
    for (final n in [url, title, progress, loading, canGoBack, canGoForward, secure, trackingBlocked, fullscreen, findCurrent, findTotal, error, desktop]) {
      n.dispose();
    }
  }

  // ---- commands ----
  Future<void> load(String u) => GeckoEngine.I._call('loadUrl', {'tabId': id, 'url': u});
  Future<void> reload() => GeckoEngine.I._call('reload', {'tabId': id});
  Future<void> stop() => GeckoEngine.I._call('stop', {'tabId': id});
  Future<void> back() => GeckoEngine.I._call('goBack', {'tabId': id});
  Future<void> forward() => GeckoEngine.I._call('goForward', {'tabId': id});
  Future<void> setActive() => GeckoEngine.I._call('setActive', {'tabId': id});
  Future<void> exitFullscreen() => GeckoEngine.I._call('exitFullscreen', {'tabId': id});
  Future<void> setDesktop(bool on) async {
    desktop.value = on;
    await GeckoEngine.I._call('setDesktop', {'tabId': id, 'desktop': on});
  }

  /// Finds [query] in the page; an empty query clears the highlight.
  Future<void> find(String query, {bool backwards = false}) {
    if (query.isEmpty) return GeckoEngine.I._call('clearFind', {'tabId': id});
    return GeckoEngine.I._call('find', {'tabId': id, 'text': query, 'backwards': backwards});
  }

  /// Runs a script in the page and returns its result as text (null when it fails or returns nothing).
  Future<String?> eval(String js) async {
    final r = await GeckoEngine.I._call('evalJs', {'tabId': id, 'js': js});
    return r is String ? r : null;
  }
}

/// Progress arrives either as a percent (int 0..100) or as a fraction (double 0..1).
double normalizeProgress(Object? v) {
  if (v is int) return (v / 100).clamp(0.0, 1.0).toDouble();
  if (v is double) return (v > 1 ? v / 100 : v).clamp(0.0, 1.0).toDouble();
  return 0;
}

enum GeckoStatus { idle, starting, ready, failed }

/// The Firefox engine (GeckoView) as the only browser engine of the app.
/// One object talks to the native side; tabs are mirrored as [GeckoTab].
class GeckoEngine {
  GeckoEngine._();
  static final GeckoEngine I = GeckoEngine._();

  static const _method = MethodChannel('ibetoo/gecko');
  static const _events = EventChannel('ibetoo/gecko/events');

  final status = ValueNotifier<GeckoStatus>(GeckoStatus.idle);
  final adblockState = ValueNotifier<String>('');
  String version = '';
  String? error;

  final _tabs = <String, GeckoTab>{};
  final _out = StreamController<GeckoEvent>.broadcast();
  StreamSubscription<dynamic>? _sub;
  Future<bool>? _starting;
  int _seq = 1;

  /// Every native event (after the tab state was updated).
  Stream<GeckoEvent> get events => _out.stream;

  /// Events of one tab.
  Stream<GeckoEvent> eventsOf(String tabId) => _out.stream.where((e) => e.tabId == tabId);

  bool get ready => status.value == GeckoStatus.ready;

  /// Mozilla-style user agent for the downloads and thumbnails that must look like the browser.
  String userAgent({bool desktop = false}) {
    final v = RegExp(r'^\d+(\.\d+)?').stringMatch(version) ?? '128.0';
    return desktop
        ? 'Mozilla/5.0 (X11; Linux x86_64; rv:$v) Gecko/20100101 Firefox/$v'
        : 'Mozilla/5.0 (Android 14; Mobile; rv:$v) Gecko/$v Firefox/$v';
  }

  /// Starts the engine once. Returns true when it is ready. A failed start can be retried.
  Future<bool> init({bool adblock = true, bool retry = false}) {
    if (retry && status.value == GeckoStatus.failed) _starting = null;
    return _starting ??= _start(adblock);
  }

  Future<bool> _start(bool adblock) async {
    status.value = GeckoStatus.starting;
    error = null;
    try {
      _sub ??= _events.receiveBroadcastStream().listen(_onEvent, onError: (Object _) {});
      final r = await _method.invokeMethod<Object?>('init', <String, Object?>{'adblock': adblock}).timeout(const Duration(seconds: 60));
      final m = r is Map ? r : const {};
      if (m['ok'] != true) {
        error = m['error'] is String && (m['error'] as String).isNotEmpty ? m['error'] as String : 'تعذر تشغيل محرك المتصفح';
        status.value = GeckoStatus.failed;
        return false;
      }
      version = m['version'] is String ? m['version'] as String : '';
      if (adblockState.value.isEmpty) adblockState.value = m['adblock'] == false ? 'off' : 'checking';
      status.value = GeckoStatus.ready;
      unawaited(registerScripts(standardScripts()));
      return true;
    } on MissingPluginException {
      error = 'محرك المتصفح مش موجود في النسخة دي';
    } on TimeoutException {
      error = 'محرك المتصفح اتأخر في التشغيل';
    } on PlatformException catch (e) {
      error = e.message ?? 'تعذر تشغيل محرك المتصفح';
    } catch (e) {
      error = '$e';
    }
    status.value = GeckoStatus.failed;
    return false;
  }

  void _onEvent(dynamic raw) {
    final e = GeckoEvent.tryParse(raw);
    if (e == null) return;
    if (e.type == 'adblock') {
      final s = e.data['state'];
      adblockState.value = s is String ? s : '${s ?? ''}';
    }
    _tabs[e.tabId]?.apply(e);
    if (!_out.isClosed) _out.add(e);
  }

  Future<Object?> _call(String method, [Map<String, Object?>? args]) async {
    try {
      return await _method.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  GeckoTab? tab(int id) => _tabs[id];

  /// Creates a native tab (its view is attached when a [GeckoView] with this tab's id is shown).
  Future<GeckoTab?> createTab({String? url, bool desktop = false, bool isPrivate = false}) async {
    if (!await init()) return null;
    final t = GeckoTab('t${_seq++}', isPrivate: isPrivate, desktop: desktop);
    _tabs[t.id] = t;
    await _call('createTab', {'tabId': t.id, if (url != null) 'url': url, 'desktop': desktop, 'private': isPrivate});
    return t;
  }

  Future<void> closeTab(GeckoTab t) async {
    if (t.closed) return;
    t.closed = true;
    _tabs.remove(t.id);
    await _call('closeTab', {'tabId': t.id});
    t.dispose();
  }

  // ---- scripts, settings, data ----
  Future<void> registerScripts(List<Map<String, Object?>> scripts) => _call('registerScripts', {'scripts': scripts});
  Future<void> unregisterScript(String id) => _call('unregisterScript', {'id': id});

  Future<void> setSettings({required bool trackingProtection, required bool httpsOnly, bool javaScript = true}) =>
      _call('setSettings', {'trackingProtection': trackingProtection, 'httpsOnly': httpsOnly, 'javaScript': javaScript});

  Future<void> clearData({bool cookies = true, bool cache = true, bool history = true, bool passwords = false}) =>
      _call('clearData', {'cookies': cookies, 'cache': cache, 'history': history, 'passwords': passwords});

  Future<String> getCookies(String url) async {
    final r = await _call('getCookies', {'url': url});
    return r is String ? r : '';
  }

  /// Cookies stored for [host]: maps with at least name and value.
  Future<List<Map<String, dynamic>>> getAllCookies(String host) async {
    final r = await _call('getAllCookies', {'host': host});
    if (r is! List) return const [];
    return [
      for (final m in r)
        if (m is Map) {for (final e in m.entries) '${e.key}': e.value}
    ];
  }

  /// The engine streams the held response to the app's downloads; progress arrives as 'dlprogress' events.
  Future<bool> acceptDownload(String downloadId, {String? filename}) async =>
      await _call('acceptDownload', {'downloadId': downloadId, if (filename != null) 'filename': filename}) == true;
  Future<void> rejectDownload(String downloadId) => _call('rejectDownload', {'downloadId': downloadId});
}

/// "name=value; name2=value2" for the cookies of the given lists (later lists do not override earlier names).
String buildCookieHeader(Iterable<Map<String, dynamic>> cookies) {
  final seen = <String>{};
  final parts = <String>[];
  for (final c in cookies) {
    final n = c['name'];
    final v = c['value'];
    if (n is! String || n.isEmpty || v is! String || !seen.add(n)) continue;
    parts.add('$n=$v');
  }
  return parts.join('; ');
}

/// Parses a Cookie-style string ("a=b; c=d") into name/value maps.
List<Map<String, dynamic>> parseCookieString(String s) {
  final out = <Map<String, dynamic>>[];
  for (final part in s.split(';')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    out.add({'name': part.substring(0, i).trim(), 'value': part.substring(i + 1).trim()});
  }
  return out;
}
