import 'dart:convert';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/safety/adult_guard.dart';
import 'yt_api.dart';

// ------------------------------------------------------------------ small JSON helpers (pure, unit tested)

/// YouTube text objects: {simpleText}, {content} or {runs:[{text}]}.
String ytText(dynamic o) {
  if (o is String) return o;
  if (o is! Map) return '';
  final s = o['simpleText'];
  if (s is String && s.isNotEmpty) return s;
  final c = o['content'];
  if (c is String && c.isNotEmpty) return c;
  final runs = o['runs'];
  if (runs is List) return runs.map((r) => r is Map ? (r['text'] ?? '').toString() : '').join();
  return '';
}

String _https(String u) => u.startsWith('//') ? 'https:$u' : u;

/// The last (largest) url of a {thumbnails:[{url}]} or {sources:[{url}]} object or a plain list.
String ytLastImage(dynamic o) {
  dynamic list = o;
  if (o is Map) list = o['thumbnails'] ?? o['sources'];
  if (list is List && list.isNotEmpty) {
    final last = list.last;
    if (last is Map && last['url'] is String) return _https(last['url'] as String);
  }
  return '';
}

/// "1:02:14" -> 3734; anything else -> 0.
int ytSeconds(String? t) {
  if (t == null || t.trim().isEmpty) return 0;
  final parts = t.trim().split(':');
  var total = 0;
  for (final p in parts) {
    final n = int.tryParse(_latin(p.trim()));
    if (n == null) return 0;
    total = total * 60 + n;
  }
  return total;
}

String _latin(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}

/// First value stored under [key] anywhere inside [node] (depth first), or null.
dynamic ytFind(dynamic node, String key) {
  if (node is Map) {
    if (node.containsKey(key)) return node[key];
    for (final v in node.values) {
      final r = ytFind(v, key);
      if (r != null) return r;
    }
  } else if (node is List) {
    for (final v in node) {
      final r = ytFind(v, key);
      if (r != null) return r;
    }
  }
  return null;
}

Map? _map(dynamic o) => o is Map ? o : null;
List _list(dynamic o) => o is List ? o : const [];

// ------------------------------------------------------------------ item parsers

const _videoKeys = {'videoRenderer', 'compactVideoRenderer', 'gridVideoRenderer', 'videoWithContextRenderer', 'reelItemRenderer', 'playlistVideoRenderer'};

YtVideo? _videoRenderer(Map v, {bool short = false}) {
  final id = (v['videoId'] ?? '').toString();
  if (id.isEmpty) return null;
  final owner = _map(v['ownerText']) ?? _map(v['shortBylineText']) ?? _map(v['longBylineText']);
  final runs = owner == null ? const [] : _list(owner['runs']);
  final channelId = runs.isNotEmpty ? (ytFind(runs.first, 'browseId') ?? '').toString() : '';
  var len = ytText(v['lengthText']);
  if (len.isEmpty) {
    for (final o in _list(v['thumbnailOverlays'])) {
      final r = _map(_map(o)?['thumbnailOverlayTimeStatusRenderer']);
      if (r != null) {
        len = ytText(r['text']);
        break;
      }
    }
  }
  var title = ytText(v['title']);
  if (title.isEmpty) title = ytText(v['headline']);
  var views = ytText(v['shortViewCountText']);
  if (views.isEmpty) views = ytText(v['viewCountText']);
  final thumb = ytLastImage(v['thumbnail']);
  return YtVideo(id, title, ytText(owner), channelId, views, ytText(v['publishedTimeText']), ytSeconds(len),
      thumb.isEmpty ? 'https://i.ytimg.com/vi/$id/mqdefault.jpg' : thumb,
      isShort: short);
}

YtVideo? _videoLockup(Map l) {
  final id = (l['contentId'] ?? '').toString();
  if (id.isEmpty) return null;
  final meta = _map(_map(l['metadata'])?['lockupMetadataViewModel']);
  final title = ytText(meta?['title']);
  final rows = _list(_map(_map(meta?['metadata'])?['contentMetadataViewModel'])?['metadataRows']);
  var channel = '', views = '', published = '';
  for (var i = 0; i < rows.length; i++) {
    final parts = _list(_map(rows[i])?['metadataParts']).map((p) => ytText(_map(p)?['text'])).toList();
    if (i == 0 && channel.isEmpty) {
      channel = parts.isEmpty ? '' : parts.first;
    } else if (parts.isNotEmpty) {
      views = parts[0];
      published = parts.length > 1 ? parts[1] : '';
    }
  }
  var dur = 0;
  final tvm = _map(_map(l['contentImage'])?['thumbnailViewModel']);
  for (final o in _list(tvm?['overlays'])) {
    for (final b in _list(_map(_map(o)?['thumbnailBottomOverlayViewModel'])?['badges'])) {
      final t = (_map(_map(b)?['thumbnailBadgeViewModel'])?['text'] ?? '').toString();
      if (ytSeconds(t) > 0) dur = ytSeconds(t);
    }
  }
  final thumb = ytLastImage(_map(tvm?['image'])?['sources']);
  return YtVideo(id, title, channel, '', views, published, dur, thumb.isEmpty ? 'https://i.ytimg.com/vi/$id/mqdefault.jpg' : thumb);
}

YtPlaylist? _playlistRenderer(Map p) {
  final id = (p['playlistId'] ?? '').toString();
  if (id.isEmpty) return null;
  final thumbs = _list(p['thumbnails']).isNotEmpty ? _map(_list(p['thumbnails']).first) : _map(p['thumbnail']);
  var count = (p['videoCount'] ?? '').toString();
  if (count.isEmpty) count = ytText(p['videoCountText']);
  return YtPlaylist(id, ytText(p['title']), ytText(p['shortBylineText']), count, ytLastImage(thumbs));
}

YtPlaylist? _playlistLockup(Map l) {
  final id = (l['contentId'] ?? '').toString();
  if (id.isEmpty) return null;
  final meta = _map(_map(l['metadata'])?['lockupMetadataViewModel']);
  final tvm = _map(_map(_map(_map(l['contentImage'])?['collectionThumbnailViewModel'])?['primaryThumbnail'])?['thumbnailViewModel']);
  var count = '';
  for (final o in _list(tvm?['overlays'])) {
    for (final b in _list(_map(_map(o)?['thumbnailOverlayBadgeViewModel'])?['thumbnailBadges'])) {
      final t = (_map(_map(b)?['thumbnailBadgeViewModel'])?['text'] ?? '').toString();
      if (t.isNotEmpty && count.isEmpty) count = t;
    }
  }
  return YtPlaylist(id, ytText(meta?['title']), '', count, ytLastImage(_map(tvm?['image'])?['sources']));
}

YtVideo? _shortLockup(Map s) {
  final id = (ytFind(_map(s['onTap']), 'videoId') ?? '').toString();
  if (id.isEmpty) return null;
  final om = _map(s['overlayMetadata']);
  var thumb = ytLastImage(_map(s['thumbnail']));
  if (thumb.isEmpty) thumb = ytLastImage(_map(_map(s['thumbnailViewModel'])?['image']));
  return YtVideo(id, ytText(om?['primaryText']), '', '', ytText(om?['secondaryText']), '', 0, thumb.isEmpty ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : thumb,
      isShort: true);
}

/// What one page of an innertube answer holds.
class YtTabPage {
  final List<YtVideo> videos;
  final List<YtPlaylist> playlists;
  final String? next;
  const YtTabPage(this.videos, this.playlists, this.next);
  static const empty = YtTabPage([], [], null);
  List<YtVideo> get shorts => [for (final v in videos) if (v.isShort) v];
  bool get isEmpty => videos.isEmpty && playlists.isEmpty;
}

/// Collects every video / playlist inside [root] in document order, and the paging token.
/// Only a `continuationItemRenderer` token counts as "next" (the sort chips carry their own tokens).
YtTabPage ytCollect(dynamic root) {
  final videos = <YtVideo>[];
  final lists = <YtPlaylist>[];
  final seen = <String>{};
  String? next;
  void walk(dynamic node) {
    if (node is Map) {
      node.forEach((k, v) {
        if (v is Map) {
          if (_videoKeys.contains(k)) {
            final r = _videoRenderer(v, short: k == 'reelItemRenderer');
            if (r != null && seen.add('v${r.id}')) videos.add(r);
            return;
          }
          if (k == 'shortsLockupViewModel') {
            final r = _shortLockup(v);
            if (r != null && seen.add('v${r.id}')) videos.add(r);
            return;
          }
          if (k == 'playlistRenderer' || k == 'gridPlaylistRenderer') {
            final r = _playlistRenderer(v);
            if (r != null && seen.add('p${r.id}')) lists.add(r);
            return;
          }
          if (k == 'lockupViewModel') {
            final type = (v['contentType'] ?? '').toString();
            if (type == 'LOCKUP_CONTENT_TYPE_PLAYLIST') {
              final r = _playlistLockup(v);
              if (r != null && seen.add('p${r.id}')) lists.add(r);
            } else if (type == 'LOCKUP_CONTENT_TYPE_VIDEO') {
              final r = _videoLockup(v);
              if (r != null && seen.add('v${r.id}')) videos.add(r);
            }
            return;
          }
          if (k == 'continuationItemRenderer') {
            final t = ytFind(v, 'token');
            if (t is String && t.isNotEmpty) next ??= t;
            return;
          }
        }
        walk(v);
      });
    } else if (node is List) {
      for (final v in node) {
        walk(v);
      }
    }
  }

  walk(root);
  return YtTabPage(videos, lists, next);
}

/// A titled row of the channel's home tab.
class YtSection {
  final String title;
  final List<YtVideo> videos;
  final List<YtPlaylist> playlists;
  const YtSection(this.title, this.videos, this.playlists);
  bool get isShorts => videos.isNotEmpty && videos.every((v) => v.isShort);
  bool get isEmpty => videos.isEmpty && playlists.isEmpty;
}

/// The shelves of a channel's home tab (latest videos, shorts, playlists...). Falls back to one untitled
/// section with everything found when the page has no shelves.
List<YtSection> ytSections(dynamic root) {
  final out = <YtSection>[];
  void add(String title, dynamic node) {
    final p = ytCollect(node);
    if (!p.isEmpty) out.add(YtSection(title, p.videos, p.playlists));
  }

  void walk(dynamic node) {
    if (node is Map) {
      node.forEach((k, v) {
        if ((k == 'shelfRenderer' || k == 'richShelfRenderer' || k == 'reelShelfRenderer') && v is Map) {
          var title = ytText(v['title']);
          if (title.isEmpty && k == 'reelShelfRenderer') title = 'Shorts';
          add(title, v);
        } else {
          walk(v);
        }
      });
    } else if (node is List) {
      for (final v in node) {
        walk(v);
      }
    }
  }

  walk(root);
  if (out.isEmpty) add('', root);
  return out;
}

// ------------------------------------------------------------------ channel header

class YtLink {
  final String title, url;
  const YtLink(this.title, this.url);
}

class YtTab {
  final String title;
  final String params;
  final bool selected;
  const YtTab(this.title, this.params, {this.selected = false});

  /// home | videos | shorts | playlists | about | other
  String get kind {
    final t = title.toLowerCase();
    if (t.contains('رئيسية') || t == 'home') return 'home';
    if (t.contains('shorts') || t.contains('شورت')) return 'shorts';
    if (t.contains('قوائم') || t.contains('playlist')) return 'playlists';
    if (t.contains('فيديو') || t.contains('video')) return 'videos';
    if (t.contains('حول') || t.contains('عن') || t.contains('about')) return 'about';
    return 'other';
  }
}

/// Params YouTube itself uses for the channel tabs (used when a page does not list them).
const ytTabParams = {
  'videos': 'EgZ2aWRlb3PyBgQKAjoA',
  'shorts': 'EgZzaG9ydHPyBgUKA5oBAA%3D%3D',
  'playlists': 'EglwbGF5bGlzdHPyBgQKAkIA',
};

class YtChannelInfo {
  final String id, title, handle, avatar, banner, subs, videoCount, description;
  final List<YtLink> links;
  final String joined, country, views;
  final bool subscribed;
  final List<YtTab> tabs;
  const YtChannelInfo({
    required this.id,
    this.title = '',
    this.handle = '',
    this.avatar = '',
    this.banner = '',
    this.subs = '',
    this.videoCount = '',
    this.description = '',
    this.links = const [],
    this.joined = '',
    this.country = '',
    this.views = '',
    this.subscribed = false,
    this.tabs = const [],
  });

  YtChannelInfo copyWith({String? description, List<YtLink>? links, String? joined, String? country, String? views, String? subs, String? videoCount, bool? subscribed}) =>
      YtChannelInfo(
        id: id,
        title: title,
        handle: handle,
        avatar: avatar,
        banner: banner,
        subs: subs ?? this.subs,
        videoCount: videoCount ?? this.videoCount,
        description: description ?? this.description,
        links: links ?? this.links,
        joined: joined ?? this.joined,
        country: country ?? this.country,
        views: views ?? this.views,
        subscribed: subscribed ?? this.subscribed,
        tabs: tabs,
      );

  String paramsFor(String kind) {
    for (final t in tabs) {
      if (t.kind == kind && t.params.isNotEmpty) return t.params;
    }
    return ytTabParams[kind] ?? '';
  }
}

/// Reads the header, metadata and tab list of a channel's browse answer.
YtChannelInfo ytParseChannel(Map root, String fallbackId) {
  final meta = _map(_map(root['metadata'])?['channelMetadataRenderer']);
  final header = _map(root['header']);
  var title = (meta?['title'] ?? '').toString();
  var avatar = ytLastImage(meta?['avatar']);
  var banner = '', subs = '', videos = '', handle = '';
  var subscribed = false;

  final c4 = _map(header?['c4TabbedHeaderRenderer']);
  if (c4 != null) {
    if (title.isEmpty) title = ytText(c4['title']);
    if (avatar.isEmpty) avatar = ytLastImage(c4['avatar']);
    banner = ytLastImage(c4['banner']);
    subs = ytText(c4['subscriberCountText']);
    videos = ytText(c4['videosCountText']);
    handle = ytText(c4['channelHandleText']);
    final sb = _map(_map(c4['subscribeButton'])?['subscribeButtonRenderer']);
    subscribed = sb?['subscribed'] == true;
  }
  final ph = _map(_map(_map(header?['pageHeaderRenderer'])?['content'])?['pageHeaderViewModel']);
  if (ph != null) {
    if (title.isEmpty) title = ytText(_map(_map(ph['title'])?['dynamicTextViewModel'])?['text']);
    if (avatar.isEmpty) avatar = ytLastImage(ytFind(_map(ph['image']), 'sources'));
    banner = ytLastImage(ytFind(_map(ph['banner']), 'sources'));
    for (final row in _list(_map(_map(ph['metadata'])?['contentMetadataViewModel'])?['metadataRows'])) {
      for (final part in _list(_map(row)?['metadataParts'])) {
        final t = ytText(_map(part)?['text']).trim();
        if (t.isEmpty) continue;
        final low = t.toLowerCase();
        if (t.startsWith('@')) {
          handle = t;
        } else if (low.contains('مشترك') || low.contains('subscriber')) {
          subs = t;
        } else if (low.contains('فيديو') || low.contains('video')) {
          videos = t;
        }
      }
    }
  }
  if (handle.isEmpty) {
    final v = (meta?['vanityChannelUrl'] ?? '').toString();
    final i = v.lastIndexOf('/@');
    if (i >= 0) handle = v.substring(i + 1);
  }
  if (!subscribed) {
    final sb = ytFind(header, 'subscribeButtonRenderer');
    if (sb is Map && sb['subscribed'] == true) subscribed = true;
  }

  final tabs = <YtTab>[];
  for (final t in _list(_map(_map(root['contents'])?['twoColumnBrowseResultsRenderer'])?['tabs'])) {
    final r = _map(_map(t)?['tabRenderer']);
    if (r == null) continue;
    final params = (_map(_map(r['endpoint'])?['browseEndpoint'])?['params'] ?? '').toString();
    tabs.add(YtTab(ytText(r['title']), params, selected: r['selected'] == true));
  }
  final description = (meta?['description'] ?? '').toString();
  return YtChannelInfo(
    id: (meta?['externalId'] ?? fallbackId).toString(),
    title: title,
    handle: handle,
    avatar: avatar,
    banner: banner,
    subs: subs,
    videoCount: videos,
    description: description,
    links: ytLinksIn(description),
    subscribed: subscribed,
    tabs: tabs,
  );
}

/// The "About" panel (aboutChannelViewModel): description, joined date, country, views, external links.
YtChannelInfo ytApplyAbout(YtChannelInfo info, dynamic root) {
  final a = _map(ytFind(root, 'aboutChannelViewModel'));
  if (a == null) return info;
  final links = <YtLink>[];
  for (final l in _list(a['links'])) {
    final vm = _map(_map(l)?['channelExternalLinkViewModel']);
    if (vm == null) continue;
    final url = ytUnwrapRedirect(ytText(vm['link']));
    if (url.isEmpty) continue;
    links.add(YtLink(ytText(vm['title']).isEmpty ? url : ytText(vm['title']), url.startsWith('http') ? url : 'https://$url'));
  }
  final desc = ytText(a['description']);
  return info.copyWith(
    description: desc.isNotEmpty ? desc : info.description,
    links: links.isNotEmpty ? links : info.links,
    joined: ytText(a['joinedDateText']),
    country: ytText(a['country']),
    views: ytText(a['viewCountText']),
    subs: ytText(a['subscriberCountText']).isNotEmpty ? ytText(a['subscriberCountText']) : null,
    videoCount: ytText(a['videoCountText']).isNotEmpty ? ytText(a['videoCountText']) : null,
  );
}

/// The token that opens a channel's About panel (found in the engagement panel of the channel page).
String? ytAboutToken(dynamic root) {
  final e = ytFind(root, 'showEngagementPanelEndpoint');
  final t = ytFind(e, 'token');
  return t is String && t.isNotEmpty ? t : null;
}

/// youtube.com/redirect?...&q=<real url> -> the real url; other links unchanged.
String ytUnwrapRedirect(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null) return url.trim();
  if (u.host.endsWith('youtube.com') && u.path == '/redirect') {
    final q = u.queryParameters['q'];
    if (q != null && q.isNotEmpty) return q;
  }
  return url.trim();
}

/// Every http(s) link in [text] (trailing punctuation removed), as titled links.
List<YtLink> ytLinksIn(String text) {
  final out = <YtLink>[];
  final seen = <String>{};
  for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(text)) {
    var u = m.group(0)!;
    u = u.replaceAll(RegExp(r'[\)\]\}\.,;:!؟،]+$'), '');
    u = ytUnwrapRedirect(u);
    if (seen.add(u)) out.add(YtLink(Uri.tryParse(u)?.host.replaceFirst('www.', '') ?? u, u));
  }
  return out;
}

class YtSortChip {
  final String title, token;
  final bool selected;
  const YtSortChip(this.title, this.token, this.selected);
}

/// The sort chips of the Videos tab (newest / most popular...), each with the token that reloads the list.
List<YtSortChip> ytSortChips(dynamic root) {
  final out = <YtSortChip>[];
  void walk(dynamic n) {
    if (n is Map) {
      final c = n['chipCloudChipRenderer'];
      if (c is Map) {
        final tok = ytFind(c['navigationEndpoint'], 'token');
        if (tok is String && tok.isNotEmpty) out.add(YtSortChip(ytText(c['text']), tok, c['isSelected'] == true));
        return;
      }
      for (final v in n.values) {
        walk(v);
      }
    } else if (n is List) {
      for (final v in n) {
        walk(v);
      }
    }
  }

  walk(root);
  return out;
}

// ------------------------------------------------------------------ network

class YtChannelHome {
  final YtChannelInfo info;
  final List<YtSection> sections;
  final Map raw;
  const YtChannelHome(this.info, this.sections, this.raw);
}

class YtChannelApi {
  static const _m = MethodChannel('vidora/engine');

  /// Sends one innertube request through the native side. Uses the saved Google session when there is one,
  /// and quietly retries without it when the session was rejected (public pages do not need it).
  static Future<Map> raw(String endpoint, Map<String, dynamic> body, {bool auth = false}) async {
    Future<Map> go(bool a) async {
      final s = await _m.invokeMethod<String>('ytRaw', {'endpoint': endpoint, 'body': jsonEncode(body), 'auth': a});
      return jsonDecode(s!) as Map;
    }

    final wantAuth = auth && YtApi.signedIn.value;
    try {
      return await go(wantAuth);
    } on PlatformException catch (e) {
      if (wantAuth && (e.message ?? '').contains('AUTH ')) return go(false);
      rethrow;
    }
  }

  /// The channel page: header, tabs and the home tab's shelves.
  static Future<YtChannelHome> home(String channelId) async {
    final root = await raw('browse', {'browseId': channelId}, auth: true);
    final info = ytParseChannel(root, channelId);
    return YtChannelHome(info, ytSections(_selectedTabContent(root)), root);
  }

  static dynamic _selectedTabContent(Map root) {
    final tabs = _list(_map(_map(root['contents'])?['twoColumnBrowseResultsRenderer'])?['tabs']);
    for (final t in tabs) {
      final r = _map(_map(t)?['tabRenderer']);
      if (r != null && r['selected'] == true && r['content'] != null) return r['content'];
    }
    return root;
  }

  /// The About panel details; returns [info] unchanged when YouTube does not give them.
  static Future<YtChannelInfo> about(YtChannelInfo info, Map homeRaw) async {
    final tok = ytAboutToken(homeRaw);
    if (tok == null) return info;
    try {
      final r = await raw('browse', {'continuation': tok});
      return ytApplyAbout(info, r);
    } catch (_) {
      return info;
    }
  }

  /// One tab (videos / shorts / playlists) page; [continuation] pages on or re-sorts the list.
  static Future<YtTabPage> tab(String channelId, String params, {String? continuation}) async {
    final root = await raw('browse', continuation != null && continuation.isNotEmpty ? {'continuation': continuation} : {'browseId': channelId, 'params': params});
    return _guard(ytCollect(root));
  }

  /// The sort chips of the Videos tab: needs the first page's raw answer.
  static Future<(YtTabPage, List<YtSortChip>)> videosFirst(String channelId, String params) async {
    final root = await raw('browse', {'browseId': channelId, 'params': params});
    return (_guard(ytCollect(root)), ytSortChips(root));
  }

  static YtTabPage _guard(YtTabPage p) => YtTabPage(
        [for (final v in p.videos) if (!AdultGuard.isAdultResult(title: v.title, uploader: v.channel)) v],
        [for (final l in p.playlists) if (!AdultGuard.isAdultResult(title: l.title, uploader: l.channel)) l],
        p.next,
      );

  /// Subscribes / unsubscribes the signed-in account. Returns false when it did not go through.
  static Future<bool> setSubscribed(String channelId, bool on) async {
    try {
      await raw(on ? 'subscription/subscribe' : 'subscription/unsubscribe', {
        'channelIds': [channelId],
        if (on) 'params': 'EgIIAhgA',
      }, auth: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Shorts for the viewer: YouTube's own "Shorts" search filter (one fast request); falls back to the
  /// plain search used before when the filter gives nothing.
  static Future<YtPage> shorts(String topic, {String? continuation}) async {
    if (AdultGuard.isAdultQuery(topic)) {
      AdultGuard.warn();
      throw const AdultBlockedException();
    }
    try {
      final root = await raw('search', continuation != null && continuation.isNotEmpty ? {'continuation': continuation} : {'query': topic, 'params': 'EgIQCQ%3D%3D'});
      final p = _guard(ytCollect(root));
      final shorts = [for (final v in p.videos) if (v.isShort || (v.duration > 0 && v.duration <= 62)) v];
      if (shorts.isNotEmpty) return YtPage(shorts, const [], p.next);
    } on AdultBlockedException {
      rethrow;
    } catch (_) {}
    return YtApi.fetchShorts(topic, continuation: continuation);
  }

  /// A direct muxed stream for a video id from YouTube's player API (no Python start-up).
  static Future<PreviewStream> fastStream(String videoId) async {
    final r = (await _m.invokeMapMethod<String, dynamic>('ytPlayer', {'id': videoId})) ?? <String, dynamic>{};
    final url = r['stream']?.toString() ?? '';
    if (url.isEmpty) throw Exception('no stream');
    final ua = r['ua']?.toString() ?? '';
    return PreviewStream(url, {if (ua.isNotEmpty) 'User-Agent': ua});
  }

  /// Opens [url] in the phone's browser (or the app that owns the link).
  static Future<void> openLink(String url) async {
    try {
      await _m.invokeMethod<bool>('ytOpenLink', {'url': url});
    } catch (_) {}
  }
}
