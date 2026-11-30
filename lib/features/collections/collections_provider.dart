import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CollectionItem {
  final String id, title, url;
  final String? thumbnail;
  final int positionMs, durationMs;
  const CollectionItem({
    required this.id,
    required this.title,
    required this.url,
    this.thumbnail,
    this.positionMs = 0,
    this.durationMs = 0,
  });

  CollectionItem copyWith({int? positionMs, int? durationMs, String? title, String? thumbnail}) => CollectionItem(
        id: id,
        title: title ?? this.title,
        url: url,
        thumbnail: thumbnail ?? this.thumbnail,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
      );

  double get watched => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0).toDouble();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'thumbnail': thumbnail,
        'pos': positionMs,
        'dur': durationMs,
      };

  factory CollectionItem.fromJson(Map<String, dynamic> j) => CollectionItem(
        id: j['id'] as String,
        title: (j['title'] ?? '') as String,
        url: j['url'] as String,
        thumbnail: j['thumbnail'] as String?,
        positionMs: (j['pos'] as num?)?.toInt() ?? 0,
        durationMs: (j['dur'] as num?)?.toInt() ?? 0,
      );
}

class Collection {
  final String id, name;
  final List<CollectionItem> items;
  final String? lastItemId;
  const Collection({required this.id, required this.name, this.items = const [], this.lastItemId});

  Collection copyWith({String? name, List<CollectionItem>? items, String? lastItemId}) => Collection(
        id: id,
        name: name ?? this.name,
        items: items ?? this.items,
        lastItemId: lastItemId ?? this.lastItemId,
      );

  CollectionItem? get lastItem {
    for (final i in items) {
      if (i.id == lastItemId) return i;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'last': lastItemId,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory Collection.fromJson(Map<String, dynamic> j) => Collection(
        id: j['id'] as String,
        name: (j['name'] ?? '') as String,
        lastItemId: j['last'] as String?,
        items: ((j['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CollectionItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// Offline collections ("كورس الإنجليزي"): ordered lists of links from any platform.
/// A link counts as offline once a finished download with the same URL exists.
class CollectionsNotifier extends StateNotifier<List<Collection>> {
  CollectionsNotifier() : super(const []) {
    ready = _load();
  }

  late final Future<void> ready;
  static const _key = 'collections_v1';
  int _seq = 0;

  String _id() => '${DateTime.now().microsecondsSinceEpoch}${_seq++}';

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return;
    try {
      state = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => Collection.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      state = const [];
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(state.map((c) => c.toJson()).toList()));
  }

  void _put(Collection c) {
    state = [for (final x in state) x.id == c.id ? c : x];
    _save();
  }

  String create(String name) {
    final c = Collection(id: _id(), name: name.trim().isEmpty ? 'مجموعة جديدة' : name.trim());
    state = [...state, c];
    _save();
    return c.id;
  }

  void rename(String id, String name) {
    final c = _find(id);
    if (c != null && name.trim().isNotEmpty) _put(c.copyWith(name: name.trim()));
  }

  void remove(String id) {
    state = state.where((c) => c.id != id).toList();
    _save();
  }

  Collection? _find(String id) {
    for (final c in state) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Returns true when the link was added (false when it was already in the collection).
  bool addItem(String cid, {required String title, required String url, String? thumbnail}) =>
      addMany(cid, [(title, url, thumbnail)]) > 0;

  int addMany(String cid, List<(String, String, String?)> entries) {
    final c = _find(cid);
    if (c == null) return 0;
    final urls = c.items.map((e) => e.url).toSet();
    final added = <CollectionItem>[];
    for (final e in entries) {
      if (e.$2.isEmpty || !urls.add(e.$2)) continue;
      added.add(CollectionItem(id: _id(), title: e.$1, url: e.$2, thumbnail: e.$3));
    }
    if (added.isEmpty) return 0;
    _put(c.copyWith(items: [...c.items, ...added]));
    return added.length;
  }

  void removeItem(String cid, String itemId) {
    final c = _find(cid);
    if (c == null) return;
    _put(c.copyWith(items: c.items.where((e) => e.id != itemId).toList()));
  }

  void reorder(String cid, int oldIndex, int newIndex) {
    final c = _find(cid);
    if (c == null) return;
    final list = [...c.items];
    if (newIndex > oldIndex) newIndex -= 1;
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    _put(c.copyWith(items: list));
  }

  /// Stores the playback position so the collection can "continue from the last minute".
  void savePosition(String cid, String itemId, int posMs, int durMs) {
    final c = _find(cid);
    if (c == null) return;
    final idx = c.items.indexWhere((e) => e.id == itemId);
    if (idx < 0) return;
    var pos = posMs;
    var last = itemId;
    if (durMs > 0 && posMs >= durMs * 0.95) {
      // Finished: reset this lesson and point "continue" to the next one.
      pos = 0;
      if (idx + 1 < c.items.length) last = c.items[idx + 1].id;
    } else if (posMs < 5000) {
      pos = 0;
    }
    final list = [...c.items];
    list[idx] = list[idx].copyWith(positionMs: pos, durationMs: durMs);
    _put(c.copyWith(items: list, lastItemId: last));
  }
}

final collectionsProvider =
    StateNotifierProvider<CollectionsNotifier, List<Collection>>((ref) => CollectionsNotifier());
