import '../../core/safety/adult_guard.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';

/// One video card of the in-app YouTube feed.
class YtVideo {
  final String id, title, channel, channelId, views, published, thumbnail;
  final int duration;

  /// True for a YouTube Short (vertical, up to 3 minutes): opens in the Shorts viewer.
  final bool isShort;
  const YtVideo(this.id, this.title, this.channel, this.channelId, this.views, this.published, this.duration, this.thumbnail, {this.isShort = false});

  String get url => 'https://www.youtube.com/watch?v=$id';
  String get meta => [views, published].where((e) => e.isNotEmpty).join(' · ');

  /// The video id inside a watch / shorts / youtu.be link (the whole text when it is already an id).
  static String idOf(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !u.host.contains('.')) return url;
    final v = u.queryParameters['v'];
    if (v != null && v.isNotEmpty) return v;
    final segs = u.pathSegments;
    if (segs.length >= 2 && (segs[0] == 'shorts' || segs[0] == 'live' || segs[0] == 'embed')) return segs[1];
    if (u.host == 'youtu.be' && segs.isNotEmpty) return segs.first;
    return url;
  }

  factory YtVideo.fromSearch(SearchItem i) {
    final id = idOf(i.url);
    return YtVideo(id, i.title, i.uploader ?? '', '', '', '', i.duration ?? 0, i.thumbnail ?? 'https://i.ytimg.com/vi/$id/mqdefault.jpg', isShort: i.isShort);
  }

  factory YtVideo.fromMap(Map m) => YtVideo(
        m['id'].toString(),
        (m['title'] ?? '').toString(),
        (m['channel'] ?? '').toString(),
        (m['channelId'] ?? '').toString(),
        (m['views'] ?? '').toString(),
        (m['published'] ?? '').toString(),
        (m['duration'] as num?)?.toInt() ?? 0,
        (m['thumbnail'] ?? 'https://i.ytimg.com/vi/${m['id']}/mqdefault.jpg').toString(),
        isShort: m['short'] == true,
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
        if (isShort) 'short': true,
      };

  /// Same shape the download and listen sheets already understand.
  SearchItem toSearchItem() => SearchItem(title, url, thumbnail, channel.isEmpty ? null : channel, duration > 0 ? duration : null, kind: isShort ? 'short' : 'video');
}

class YtChannel {
  final String id, title, thumbnail;
  const YtChannel(this.id, this.title, this.thumbnail);
}

/// A playlist card (search results, a channel's "Playlists" tab).
class YtPlaylist {
  final String id, title, channel, count, thumbnail;
  const YtPlaylist(this.id, this.title, this.channel, this.count, this.thumbnail);

  String get url => 'https://www.youtube.com/playlist?list=$id';

  /// Same shape the download sheet understands (it recognises the playlist link and lists the contents).
  SearchItem toSearchItem() => SearchItem(title, url, thumbnail.isEmpty ? null : thumbnail, channel.isEmpty ? null : channel, null,
      kind: 'playlist', count: count.isEmpty ? null : count);

  factory YtPlaylist.fromMap(Map m) => YtPlaylist(
        m['id'].toString(),
        (m['title'] ?? '').toString(),
        (m['channel'] ?? '').toString(),
        (m['count'] ?? '').toString(),
        _https((m['thumbnail'] ?? '').toString()),
      );

  static String _https(String u) => u.startsWith('//') ? 'https:$u' : u;
}

class YtPage {
  final List<YtVideo> videos;
  final List<YtChannel> channels;
  final String? next;
  final List<YtPlaylist> playlists;
  const YtPage(this.videos, this.channels, this.next, [this.playlists = const []]);
  static const empty = YtPage([], [], null);

  /// The shorts among [videos].
  List<YtVideo> get shorts => [for (final v in videos) if (v.isShort) v];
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

  /// A channel's playlists (the "Playlists" tab).
  static Future<YtPage> fetchChannelPlaylists(String channelId, {String? continuation}) =>
      fetch('channelPlaylists', query: channelId, continuation: continuation);

  /// Shorts for the viewer: searches for short videos about [topic] and keeps only the shorts.
  static Future<YtPage> fetchShorts(String topic, {String? continuation}) async {
    final p = await fetch('search', query: '#shorts $topic', continuation: continuation);
    return YtPage([for (final v in p.videos) if (v.isShort || (v.duration > 0 && v.duration <= 62)) v], const [], p.next);
  }

  /// kind: home | subs | channels | channel | channelPlaylists | search.
  static Future<YtPage> fetch(String kind, {String? query, String? continuation}) async {
    if (kind == 'search' && query != null && AdultGuard.isAdultQuery(query)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final raw = await _m.invokeMethod<String>('ytFeed', {'kind': kind, 'query': query, 'continuation': continuation});
    final j = jsonDecode(raw!) as Map;
    final videos = <YtVideo>[];
    final channels = <YtChannel>[];
    final playlists = <YtPlaylist>[];
    for (final e in (j['items'] as List).whereType<Map>()) {
      if (e['kind'] == 'playlist') {
        if (AdultGuard.isAdultResult(title: e['title']?.toString(), uploader: e['channel']?.toString())) continue;
        if ((e['title'] ?? '').toString().isNotEmpty) playlists.add(YtPlaylist.fromMap(e));
      } else if (e['kind'] == 'channel') {
        if (AdultGuard.isAdultText((e['title'] ?? '').toString())) continue;
        channels.add(YtChannel(e['id'].toString(), (e['title'] ?? '').toString(), (e['thumbnail'] ?? '').toString()));
      } else if ((e['title'] ?? '').toString().isNotEmpty) {
        if (AdultGuard.isAdultResult(title: e['title']?.toString(), uploader: e['channel']?.toString())) continue;
        videos.add(YtVideo.fromMap(e));
      }
    }
    final next = j['continuation']?.toString();
    return YtPage(videos, channels, (next == null || next == 'null' || next.isEmpty) ? null : next, playlists);
  }
}
