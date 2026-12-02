import 'package:flutter/material.dart';
import '../formats/format_sheet.dart';
import '../youtube/yt_api.dart';
import '../youtube/yt_channel_screen.dart';
import '../youtube/yt_watch_screen.dart';

/// Where a YouTube address typed or tapped inside the in-app browser should really go.
enum YtRouteKind { none, playlist, watch, channel }

class YtRoute {
  final YtRouteKind kind;

  /// Playlist id, video id, channel id (`UC...`) or handle (`@name`), depending on [kind].
  final String id;
  const YtRoute(this.kind, [this.id = '']);
  static const none = YtRoute(YtRouteKind.none);

  @override
  bool operator ==(Object o) => o is YtRoute && o.kind == kind && o.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
  @override
  String toString() => 'YtRoute($kind, $id)';
}

final _vid = RegExp(r'^[\w-]{11}$');

/// Pure classifier: playlists, single videos (watch / shorts / live / youtu.be) and channels are
/// shown by the app's native pages because the YouTube website either refuses them in the
/// in-app browser ("نوع قائمة التشغيل هذا غير قابل للعرض") or is slow there. Everything else is [YtRoute.none].
YtRoute classifyYoutubeUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return YtRoute.none;
  final h = u.host.toLowerCase();
  if (h.startsWith('music.')) return YtRoute.none;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (h == 'youtu.be') {
    return segs.isNotEmpty && _vid.hasMatch(segs.first) ? YtRoute(YtRouteKind.watch, segs.first) : YtRoute.none;
  }
  if (!(h == 'youtube.com' || h.endsWith('.youtube.com'))) return YtRoute.none;
  final path = u.path;
  final list = u.queryParameters['list'] ?? '';
  final v = u.queryParameters['v'] ?? '';
  if (path == '/playlist') return list.isNotEmpty ? YtRoute(YtRouteKind.playlist, list) : YtRoute.none;
  if (path == '/watch') {
    if (_vid.hasMatch(v)) return YtRoute(YtRouteKind.watch, v);
    return list.isNotEmpty ? YtRoute(YtRouteKind.playlist, list) : YtRoute.none;
  }
  if (segs.length >= 2 && (segs[0] == 'shorts' || segs[0] == 'live') && _vid.hasMatch(segs[1])) {
    return YtRoute(YtRouteKind.watch, segs[1]);
  }
  if (segs.isNotEmpty && segs[0].startsWith('@') && segs[0].length > 1) return YtRoute(YtRouteKind.channel, segs[0]);
  if (segs.length >= 2 && segs[0] == 'channel' && segs[1].isNotEmpty) return YtRoute(YtRouteKind.channel, segs[1]);
  if (segs.length >= 2 && (segs[0] == 'c' || segs[0] == 'user') && segs[1].isNotEmpty) return YtRoute(YtRouteKind.channel, '@${segs[1]}');
  return YtRoute.none;
}

/// Opens [r] with the native page. Returns false when there was nothing to open.
Future<bool> openYoutubeRoute(BuildContext context, YtRoute r) async {
  switch (r.kind) {
    case YtRouteKind.none:
      return false;
    case YtRouteKind.playlist:
      await showFormatSheet(context, 'https://www.youtube.com/playlist?list=${r.id}');
      return true;
    case YtRouteKind.watch:
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => YtWatchScreen(video: YtVideo(r.id, '', '', '', '', '', 0, 'https://i.ytimg.com/vi/${r.id}/hqdefault.jpg')),
      ));
      return true;
    case YtRouteKind.channel:
      var id = r.id;
      var title = r.id.startsWith('@') ? r.id : '';
      var thumb = '';
      if (id.startsWith('@')) {
        // A handle is not a channel id: find the channel through search.
        try {
          final page = await YtApi.fetch('search', query: id);
          if (page.channels.isNotEmpty) {
            final c = page.channels.first;
            id = c.id;
            title = c.title;
            thumb = c.thumbnail;
          } else {
            id = '';
          }
        } catch (_) {
          id = '';
        }
      }
      if (!context.mounted) return true;
      if (id.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح القناة، جرّب البحث عن اسمها')));
        return true;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => YtChannelScreen(channel: YtChannel(id, title, thumb))));
      return true;
  }
}
