import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class WebEntry {
  final String url, title;
  const WebEntry(this.url, this.title);
  String get host => (Uri.tryParse(url)?.host ?? url).replaceFirst(RegExp(r'^(www|m)\.'), '');
}

/// Bookmarks, history and browser switches, kept on the device only.
class BrowserStore {
  List<WebEntry> bookmarks = [];
  List<WebEntry> history = [];
  bool blockAds = true;
  bool desktop = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    bookmarks = _decode(p.getString('web_bookmarks'));
    history = _decode(p.getString('web_history'));
    blockAds = p.getBool('web_block_ads') ?? true;
    desktop = p.getBool('web_desktop') ?? false;
  }

  List<WebEntry> _decode(String? raw) {
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map>().map((m) => WebEntry('${m['u']}', '${m['t']}')).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(String key, List<WebEntry> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(key, jsonEncode([for (final e in list) {'u': e.url, 't': e.title}]));
  }

  bool bookmarked(String url) => bookmarks.any((e) => e.url == url);

  Future<void> toggleBookmark(String url, String title) {
    if (bookmarked(url)) {
      bookmarks = bookmarks.where((e) => e.url != url).toList();
    } else {
      bookmarks = [WebEntry(url, title.isEmpty ? url : title), ...bookmarks].take(300).toList();
    }
    return _save('web_bookmarks', bookmarks);
  }

  Future<void> visit(String url, String title) {
    history = [WebEntry(url, title.isEmpty ? url : title), ...history.where((e) => e.url != url)].take(500).toList();
    return _save('web_history', history);
  }

  Future<void> removeHistory(String url) {
    history = history.where((e) => e.url != url).toList();
    return _save('web_history', history);
  }

  Future<void> removeBookmark(String url) {
    bookmarks = bookmarks.where((e) => e.url != url).toList();
    return _save('web_bookmarks', bookmarks);
  }

  Future<void> clearHistory() {
    history = [];
    return _save('web_history', history);
  }

  Future<void> setFlag(String name, bool value) async {
    if (name == 'web_block_ads') blockAds = value;
    if (name == 'web_desktop') desktop = value;
    (await SharedPreferences.getInstance()).setBool(name, value);
  }
}

const _adHosts = [
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com', 'adservice.google.com', 'popads.net', 'popcash.net',
  'propellerads.com', 'propellerclick.com', 'adsterra.com', 'exoclick.com', 'onclickads.net', 'onclasrv.com', 'adnxs.com',
  'taboola.com', 'outbrain.com', 'mgid.com', 'revcontent.com', 'trafficjunky.net', 'juicyads.com', 'hilltopads.net',
];

/// True for pop-up and advertising redirects that should not take over the page.
bool isAdHost(String host) {
  final h = host.toLowerCase();
  return _adHosts.any((a) => h == a || h.endsWith('.$a'));
}
