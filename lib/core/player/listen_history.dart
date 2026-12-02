import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One video the person listened to as audio. Kept so it can be played again (as audio or video),
/// downloaded, opened on YouTube, or removed.
class ListenEntry {
  final String id; // video id for YouTube links, else the address itself
  final String url, title, channel, thumb;
  final int durationMs, positionMs, addedAt;

  const ListenEntry({
    required this.id,
    required this.url,
    required this.title,
    this.channel = '',
    this.thumb = '',
    this.durationMs = 0,
    this.positionMs = 0,
    required this.addedAt,
  });

  ListenEntry copyWith({int? positionMs, int? durationMs, int? addedAt, String? title, String? channel, String? thumb}) => ListenEntry(
        id: id,
        url: url,
        title: title ?? this.title,
        channel: channel ?? this.channel,
        thumb: thumb ?? this.thumb,
        durationMs: durationMs ?? this.durationMs,
        positionMs: positionMs ?? this.positionMs,
        addedAt: addedAt ?? this.addedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'channel': channel,
        'thumb': thumb,
        'dur': durationMs,
        'pos': positionMs,
        'at': addedAt,
      };

  static ListenEntry? fromJson(Object? o) {
    if (o is! Map) return null;
    final url = o['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return ListenEntry(
      id: (o['id']?.toString().isNotEmpty ?? false) ? o['id'].toString() : idOf(url),
      url: url,
      title: o['title']?.toString() ?? '',
      channel: o['channel']?.toString() ?? '',
      thumb: o['thumb']?.toString() ?? '',
      durationMs: n(o['dur']),
      positionMs: n(o['pos']),
      addedAt: n(o['at']),
    );
  }

  /// The YouTube video id of [url] when it has one (watch, youtu.be, shorts, embed), otherwise [url] itself.
  static String idOf(String url) {
    final m = RegExp(r'(?:[?&]v=|youtu\.be/|/shorts/|/embed/|/live/)([A-Za-z0-9_-]{11})').firstMatch(url);
    return m != null ? m.group(1)! : url;
  }
}

/// Local, newest-first list of what was listened to as audio (SharedPreferences, no new dependency).
class ListenHistory {
  static const _key = 'listen_history_v1';
  static const cap = 500;

  /// Always up to date for widgets (`ValueListenableBuilder`).
  static final ValueNotifier<List<ListenEntry>> items = ValueNotifier<List<ListenEntry>>(const []);
  static bool _loaded = false;

  /// Puts [e] first; an older entry of the same video is dropped; the list never exceeds [limit].
  static List<ListenEntry> upsert(List<ListenEntry> list, ListenEntry e, {int limit = cap}) {
    final out = <ListenEntry>[e, for (final x in list) if (x.id != e.id) x];
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  static String encode(List<ListenEntry> list) => jsonEncode([for (final e in list) e.toJson()]);

  static List<ListenEntry> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      return [for (final o in j.map(ListenEntry.fromJson)) if (o != null) o];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    items.value = decode(p.getString(_key));
  }

  static Future<void> _save() async => (await SharedPreferences.getInstance()).setString(_key, encode(items.value));

  /// Remembers a video that just started playing as audio.
  static Future<void> record({required String url, required String title, String channel = '', String thumb = '', int durationMs = 0}) async {
    await init();
    final id = ListenEntry.idOf(url);
    final old = items.value.where((x) => x.id == id).toList();
    final e = ListenEntry(
      id: id,
      url: url,
      title: title.isEmpty && old.isNotEmpty ? old.first.title : title,
      channel: channel,
      thumb: thumb,
      durationMs: durationMs > 0 ? durationMs : (old.isNotEmpty ? old.first.durationMs : 0),
      positionMs: old.isNotEmpty ? old.first.positionMs : 0,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    items.value = upsert(items.value, e);
    await _save();
  }

  static Future<void> checkpoint(String url, Duration position) async {
    final id = ListenEntry.idOf(url);
    if (!items.value.any((e) => e.id == id)) return;
    items.value = [for (final e in items.value) if (e.id == id) e.copyWith(positionMs: position.inMilliseconds) else e];
    await _save();
  }

  static Future<void> remove(String id) async {
    await init();
    items.value = [for (final x in items.value) if (x.id != id) x];
    await _save();
  }

  static Future<void> clear() async {
    await init();
    items.value = const [];
    await _save();
  }
}
