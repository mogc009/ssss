import '../../core/engine/media_search_request.dart';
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

  /// The channel's round picture (empty when the source did not carry one).
  final String avatar;
  const YtVideo(this.id, this.title, this.channel, this.channelId, this.views, this.published, this.duration, this.thumbnail, {this.isShort = false, this.avatar = ''});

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
        avatar: _https((m['avatar'] ?? '').toString()),
      );

  static String _https(String u) => u.startsWith('//') ? 'https:$u' : u;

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
        if (avatar.isNotEmpty) 'avatar': avatar,
      };

  /// Same shape the download and listen sheets already understand.
  SearchItem toSearchItem() => SearchItem(title, url, thumbnail, channel.isEmpty ? null : channel, duration > 0 ? duration : null, kind: isShort ? 'short' : 'video');
}

class YtChannel {
  final String id, title, thumbnail;

  /// "450 ألف مشترك" as YouTube writes it (empty when unknown).
  final String subs;
  const YtChannel(this.id, this.title, this.thumbnail, {this.subs = ''});
}

/// A playlist card (search results, a channel's "Playlists" tab).
class YtPlaylist {
  final String id, title, channel, count, thumbnail;

  /// Id of the first video of the list (empty when unknown): lets the UI offer "one video only".
  final String firstId;
  const YtPlaylist(this.id, this.title, this.channel, this.count, this.thumbnail, {this.firstId = ''});

  String get url => 'https://www.youtube.com/playlist?list=$id';

  /// Same shape the download sheet understands (it recognises the playlist link and lists the contents).
  SearchItem toSearchItem() => SearchItem(title, url, thumbnail.isEmpty ? null : thumbnail, channel.isEmpty ? null : channel, null,
      kind: 'playlist', count: count.isEmpty ? null : count, firstUrl: firstId.isEmpty ? null : 'https://www.youtube.com/watch?v=$firstId');

  factory YtPlaylist.fromMap(Map m) => YtPlaylist(
        m['id'].toString(),
        (m['title'] ?? '').toString(),
        (m['channel'] ?? '').toString(),
        (m['count'] ?? '').toString(),
        _https((m['thumbnail'] ?? '').toString()),
        firstId: (m['first'] ?? '').toString(),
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

  /// Reads the JSON the native feed returns (`items` + `continuation`); adult results are dropped here.
  factory YtPage.parse(String raw, {bool prefetch = true}) {
    final page = YtPage._fromJson(jsonDecode(raw) as Map);
    // the first results are looked up in the background, so tapping one starts playing at once
    final firsts = [for (final v in page.videos.take(4)) v.url];
    if (prefetch && firsts.isNotEmpty) Engine.prefetch(firsts).ignore();
    return page;
  }

  factory YtPage._fromJson(Map j) {
    final videos = <YtVideo>[];
    final channels = <YtChannel>[];
    final playlists = <YtPlaylist>[];
    for (final e in ((j['items'] as List?) ?? const []).whereType<Map>()) {
      if (e['kind'] == 'playlist') {
        if (AdultGuard.isAdultResult(title: e['title']?.toString(), uploader: e['channel']?.toString())) continue;
        if ((e['title'] ?? '').toString().isNotEmpty) playlists.add(YtPlaylist.fromMap(e));
      } else if (e['kind'] == 'channel') {
        if (AdultGuard.isAdultText((e['title'] ?? '').toString())) continue;
        var thumb = (e['thumbnail'] ?? '').toString();
        if (thumb.startsWith('//')) thumb = 'https:$thumb';
        channels.add(YtChannel(e['id'].toString(), (e['title'] ?? '').toString(), thumb, subs: (e['subs'] ?? '').toString()));
      } else if ((e['title'] ?? '').toString().isNotEmpty) {
        if (AdultGuard.isAdultResult(title: e['title']?.toString(), uploader: e['channel']?.toString())) continue;
        videos.add(YtVideo.fromMap(e));
      }
    }
    final next = j['continuation']?.toString();
    return YtPage(videos, channels, (next == null || next == 'null' || next.isEmpty) ? null : next, playlists);
  }

  /// The shorts among [videos].
  List<YtVideo> get shorts => [for (final v in videos) if (v.isShort) v];

  /// The regular videos among [videos] (no shorts).
  List<YtVideo> get longVideos => [for (final v in videos) if (!v.isShort) v];
}

/// The result tabs of a YouTube search.
enum YtSearchType { all, videos, playlists, shorts, channels }

/// A tappable part of a description: a link, a timestamp (`seek`), a hashtag, a channel or another video.
class YtLink {
  final int start, len;
  final String type, value;
  const YtLink(this.start, this.len, this.type, this.value);
}

class YtDescription {
  final String text;
  final List<YtLink> links;
  const YtDescription(this.text, this.links);
  static const empty = YtDescription('', []);
}

/// Everything the watch page shows besides the player and the related videos.
class YtWatchDetails {
  final String title, views, date, likes, channel, channelId, channelAvatar, subscribers, subParams, unsubParams;
  final bool liked, subscribed;
  final YtDescription description;
  const YtWatchDetails({
    this.title = '',
    this.views = '',
    this.date = '',
    this.likes = '',
    this.liked = false,
    this.channel = '',
    this.channelId = '',
    this.channelAvatar = '',
    this.subscribers = '',
    this.subscribed = false,
    this.subParams = '',
    this.unsubParams = '',
    this.description = YtDescription.empty,
  });

  factory YtWatchDetails.fromMap(Map d) {
    final desc = d['description'];
    final links = <YtLink>[];
    var text = '';
    if (desc is Map) {
      text = (desc['text'] ?? '').toString();
      for (final l in ((desc['links'] as List?) ?? const []).whereType<Map>()) {
        final start = (l['start'] as num?)?.toInt() ?? -1;
        final len = (l['len'] as num?)?.toInt() ?? 0;
        if (start < 0 || len <= 0 || start + len > text.length) continue;
        links.add(YtLink(start, len, (l['type'] ?? '').toString(), (l['value'] ?? '').toString()));
      }
    }
    String s(String k) => (d[k] ?? '').toString();
    var avatar = s('channelAvatar');
    if (avatar.startsWith('//')) avatar = 'https:$avatar';
    return YtWatchDetails(
      title: s('title'),
      views: s('views'),
      date: s('date'),
      likes: s('likes'),
      liked: d['liked'] == true,
      channel: s('channel'),
      channelId: s('channelId'),
      channelAvatar: avatar,
      subscribers: s('subscribers'),
      subscribed: d['subscribed'] == true,
      subParams: s('subParams'),
      unsubParams: s('unsubParams'),
      description: YtDescription(text, links),
    );
  }

  YtWatchDetails copyWith({bool? liked, String? likes, bool? subscribed}) => YtWatchDetails(
        title: title,
        views: views,
        date: date,
        likes: likes ?? this.likes,
        liked: liked ?? this.liked,
        channel: channel,
        channelId: channelId,
        channelAvatar: channelAvatar,
        subscribers: subscribers,
        subscribed: subscribed ?? this.subscribed,
        subParams: subParams,
        unsubParams: unsubParams,
        description: description,
      );
}

/// The `next` answer of a video: its details plus the first page of related videos.
class YtWatchData {
  final YtWatchDetails details;
  final YtPage related;
  const YtWatchData(this.details, this.related);

  factory YtWatchData.parse(String raw) {
    final j = jsonDecode(raw) as Map;
    final d = j['details'];
    return YtWatchData(d is Map ? YtWatchDetails.fromMap(d) : const YtWatchDetails(), YtPage._fromJson(j));
  }
}

class _Cached {
  final Object value;
  final DateTime at;
  _Cached(this.value) : at = DateTime.now();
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
      _clearSearchCache();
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
    _clearSearchCache();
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

  static final Map<String, _Cached> _cache = {};
  static void _clearSearchCache() => _cache.removeWhere((key, _) => key.startsWith('s|'));
  static const _ttl = Duration(minutes: 5);

  static T? _hit<T>(String key) {
    final c = _cache[key];
    if (c == null || DateTime.now().difference(c.at) > _ttl || c.value is! T) return null;
    return c.value as T;
  }

  static void _put(String key, Object v) {
    _cache[key] = _Cached(v);
    if (_cache.length > 60) _cache.remove(_cache.keys.first);
  }

  /// Searches like YouTube does: one type at a time (videos / playlists / shorts / channels) or everything mixed.
  /// Results are cached for five minutes, so switching tabs back and forth is instant.
  static Future<YtPage> search(String query, {YtSearchType type = YtSearchType.all, String? continuation, MediaSearchRequest? request, bool refresh = false}) async {
    request?.checkActive();
    final key = 's|${signedIn.value}|${type.name}|${query.toLowerCase()}|${continuation ?? ''}';
    final hit = _hit<YtPage>(key);
    if (!refresh && hit != null) return hit;
    YtPage page;
    switch (type) {
      case YtSearchType.all:
        page = await fetch('search', query: query, continuation: continuation, request: request);
      case YtSearchType.videos:
        page = await fetch('searchVideos', query: query, continuation: continuation, request: request);
      case YtSearchType.playlists:
        page = await fetch('searchPlaylists', query: query, continuation: continuation, request: request);
      case YtSearchType.channels:
        page = await fetch('searchChannels', query: query, continuation: continuation, request: request);
      case YtSearchType.shorts:
        // there is no shorts filter: search the topic as shorts and keep only the vertical ones, reading up to 3 pages
        var cur = await fetch('search', query: continuation == null ? '$query #shorts' : query, continuation: continuation, request: request);
        final found = <YtVideo>[...cur.shorts];
        var next = cur.next;
        for (var i = 0; i < 2 && found.length < 9 && next != null; i++) {
          cur = await fetch('search', query: query, continuation: next, request: request);
          found.addAll([for (final v in cur.shorts) if (!found.any((e) => e.id == v.id)) v]);
          next = cur.next;
        }
        page = YtPage(found, const [], next);
    }
    request?.checkActive();
    _put(key, page);
    return page;
  }

  /// The video page data: details + related videos (cached); [continuation] reads more related videos.
  static Future<YtWatchData> watch(String videoId) async {
    final key = 'w|$videoId';
    final hit = _hit<YtWatchData>(key);
    if (hit != null) return hit;
    final raw = await _m.invokeMethod<String>('ytFeed', {'kind': 'watch', 'query': videoId, 'continuation': null});
    final d = YtWatchData.parse(raw!);
    _put(key, d);
    return d;
  }

  static Future<YtPage> watchMore(String videoId, String continuation) => fetch('watch', query: videoId, continuation: continuation);

  /// Forgets the cached page of a video (after like / subscribe changed it).
  static void forgetWatch(String videoId) => _cache.remove('w|$videoId');

  static Future<void> _act(String kind, String id, [String? extra]) async {
    await _m.invokeMethod<String>('ytFeed', {'kind': kind, 'query': id, 'continuation': extra});
    forgetWatch(id);
  }

  /// Needs the Google sign-in: throws an error that [isAuthError] recognises when there is none.
  static Future<void> like(String videoId, bool on) => _act(on ? 'like' : 'unlike', videoId);
  static Future<void> subscribe(String channelId, bool on, {String params = ''}) => _act(on ? 'subscribe' : 'unsubscribe', channelId, params);
  static Future<void> saveToWatchLater(String videoId) => _act('watchlater', videoId);

  /// kind: home | subs | channels | channel | channelPlaylists | search | searchVideos | searchPlaylists | searchChannels | watch.
  static Future<YtPage> fetch(String kind, {String? query, String? continuation, MediaSearchRequest? request}) async {
    request?.checkActive();
    if (kind.startsWith('search') && query != null && AdultGuard.isAdultQuery(query)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    final raw = await _m.invokeMethod<String>('ytFeed', {
      'kind': kind, 'query': query, 'continuation': continuation, if (request != null) 'searchId': request.id,
    });
    request?.checkActive();
    return YtPage.parse(raw!, prefetch: !kind.startsWith('search') || kind == 'search' && continuation == null);

  }
}
