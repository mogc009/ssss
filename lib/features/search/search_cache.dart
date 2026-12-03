import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/engine/engine.dart';
import '../../core/safety/adult_guard.dart';
import '../youtube/yt_api.dart';

class CachedSearchPage {
  final YtPage? youtube;
  final List<SearchItem> items;
  final DateTime savedAt;

  CachedSearchPage({this.youtube, this.items = const [], DateTime? savedAt})
      : savedAt = savedAt ?? DateTime.now();

  bool get hasResults => youtube != null || items.isNotEmpty;

  Map<String, Object?> toJson() => {
        'savedAt': savedAt.millisecondsSinceEpoch,
        if (youtube case final page?)
          'youtube': {
            'items': [
              for (final v in page.videos) v.toMap(),
              for (final l in page.playlists)
                {'kind': 'playlist', 'id': l.id, 'title': l.title, 'channel': l.channel, 'count': l.count, 'thumbnail': l.thumbnail, 'first': l.firstId},
              for (final c in page.channels)
                {'kind': 'channel', 'id': c.id, 'title': c.title, 'thumbnail': c.thumbnail, 'subs': c.subs},
            ],
            // Continuations are fetched again when refreshing the first page.
          }
        else
          'items': [
            for (final item in items)
              {
                'title': item.title, 'url': item.url, 'thumbnail': item.thumbnail,
                'uploader': item.uploader, 'duration': item.duration, 'kind': item.kind,
                'count': item.count, 'first': item.firstUrl == null ? null : YtVideo.idOf(item.firstUrl!),
              },
          ],
      };

  factory CachedSearchPage.fromJson(Map json) {
    final date = DateTime.fromMillisecondsSinceEpoch(json['savedAt'] as int);
    final youtube = json['youtube'];
    if (youtube is Map) {
      final page = YtPage.parse(jsonEncode(youtube), prefetch: false);
      return CachedSearchPage(
        youtube: page.videos.isEmpty && page.playlists.isEmpty && page.channels.isEmpty ? null : page,
        savedAt: date,
      );
    }
    final items = (json['items'] as List).whereType<Map>().map(SearchItem.fromJson).where((e) =>
        e.url.isNotEmpty && !AdultGuard.isAdultUrl(e.url) &&
        !AdultGuard.isAdultResult(title: e.title, uploader: e.uploader));
    return CachedSearchPage(items: items.toList(), savedAt: date);
  }
}

/// Bounded cache of first pages so a repeat search can paint before its network refresh.
class SearchCache {
  static const storageKey = 'search_pages_v1';
  static const maxPages = 10;
  static const maxAge = Duration(days: 1);

  final SharedPreferences _preferences;
  final Map<String, CachedSearchPage> _pages;

  SearchCache(this._preferences) : _pages = _read(_preferences.getString(storageKey));

  static String key(String query) => query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static Map<String, CachedSearchPage> _read(String? raw) {
    if (raw == null) return {};
    try {
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      final pages = <String, CachedSearchPage>{};
      for (final entry in parsed.entries.take(maxPages)) {
        try {
          final page = CachedSearchPage.fromJson(entry.value as Map);
          if (page.hasResults && DateTime.now().difference(page.savedAt) <= maxAge) pages[entry.key] = page;
        } catch (_) {
          // One invalid page does not prevent the remaining cache entries from loading.
        }
      }
      return pages;
    } catch (_) {
      return {};
    }
  }

  CachedSearchPage? lookup(String query) {
    final page = _pages[key(query)];
    return page != null && DateTime.now().difference(page.savedAt) <= maxAge ? page : null;
  }

  Future<void> store(String query, CachedSearchPage page) async {
    final k = key(query);
    final recent = {if (page.hasResults) k: page, for (final entry in _pages.entries) if (entry.key != k) entry.key: entry.value};
    _pages
      ..clear()
      ..addEntries(recent.entries.take(maxPages));
    await _preferences.setString(storageKey, jsonEncode(_pages));
  }

  Future<void> clear() async {
    _pages.clear();
    await _preferences.remove(storageKey);
  }
}
