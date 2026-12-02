import '../../core/safety/adult_guard.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';

/// One video card of the in-app YouTube feed.
class YtVideo {
  final String id, title, channel, channelId, views, published, thumbnail;
  final int duration;
  const YtVideo(this.id, this.title, this.channel, this.channelId, this.views, this.published, this.duration, this.thumbnail);

  String get url => 'https://www.youtube.com/watch?v=$id';
  String get meta => [views, published].where((e) => e.isNotEmpty).join(' · ');

  factory YtVideo.fromMap(Map m) => YtVideo(
        m['id'].toString(),
        (m['title'] ?? '').toString(),
        (m['channel'] ?? '').toString(),
        (m['channelId'] ?? '').toString(),
        (m['views'] ?? '').toString(),
        (m['published'] ?? '').toString(),
        (m['duration'] as num?)?.toInt() ?? 0,
        (m['thumbnail'] ?? 'https://i.ytimg.com/vi/${m['id']}/mqdefault.jpg').toString(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'channel': channel,
        'channelId': channelId,
        'views': views,
        'published': published,
        'duration': duration,
        'thumbnail': thumbnail,
      };

  /// Same shape the download and listen sheets already understand.
  SearchItem toSearchItem() => SearchItem(title, url, thumbnail, channel.isEmpty ? null : channel, duration > 0 ? duration : null);
}

class YtChannel {
  final String id, title, thumbnail;
  const YtChannel(this.id, this.title, this.thumbnail);
}

class YtPage {
  final List<YtVideo> videos;
  final List<YtChannel> channels;
  final String? next;
  const YtPage(this.videos, this.channels, this.next);
  static const empty = YtPage([], [], null);
}

/// Thin wrapper over the native feed (see android_overrides/YoutubeFeed.kt).
class YtApi {
  static const _m = MethodChannel('vidora/engine');

  /// Bumped on sign-in / sign-out so screens can reload.
  static final ValueNotifier<bool> signedIn = ValueNotifier<bool>(false);

  static Future<void> init() async {
    try {
      signedIn.value = await _m.invokeMethod<bool>('ytSignedIn') ?? false;
    } catch (_) {}
  }

  /// Called after the Google sign-in page: stores the session cookies natively.
  static Future<bool> saveLogin() async {
    try {
      final ok = await _m.invokeMethod<bool>('ytSaveCookies') ?? false;
      signedIn.value = ok;
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<void> signOut() async {
    try {
      await _m.invokeMethod<void>('ytSignOut');
    } catch (_) {}
    signedIn.value = false;
  }

  /// True when a feed call failed because the saved Google session is no longer valid.
  static bool isAuthError(Object e) => e.toString().contains('AUTH ');

  /// A channel's uploads (the "Videos" tab, newest first); an empty list is a real empty channel.
  static Future<YtPage> fetchChannel(String channelId, {String? continuation}) =>
      fetch('channel', query: channelId, continuation: continuation);

  /// kind: home | subs | channels | channel | search.
  static Future<YtPage> fetch(String kind, {String? query, String? continuation}) async {
    if (kind == 'search' && query != null && AdultGuard.isAdultQuery(query)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final raw = await _m.invokeMethod<String>('ytFeed', {'kind': kind, 'query': query, 'continuation': continuation});
    final j = jsonDecode(raw!) as Map;
    final videos = <YtVideo>[];
    final channels = <YtChannel>[];
    for (final e in (j['items'] as List).whereType<Map>()) {
      if (e['kind'] == 'channel') {
        if (AdultGuard.isAdultText((e['title'] ?? '').toString())) continue;
        channels.add(YtChannel(e['id'].toString(), (e['title'] ?? '').toString(), (e['thumbnail'] ?? '').toString()));
      } else if ((e['title'] ?? '').toString().isNotEmpty) {
        if (AdultGuard.isAdultResult(title: e['title']?.toString(), uploader: e['channel']?.toString())) continue;
        videos.add(YtVideo.fromMap(e));
      }
    }
    final next = j['continuation']?.toString();
    return YtPage(videos, channels, (next == null || next == 'null' || next.isEmpty) ? null : next);
  }
}
