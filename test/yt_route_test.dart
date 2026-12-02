import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/yt_route.dart';

void main() {
  YtRoute c(String u) => classifyYoutubeUrl(u);
  test('playlists', () {
    expect(c('https://m.youtube.com/playlist?list=PLabc123'), const YtRoute(YtRouteKind.playlist, 'PLabc123'));
    expect(c('https://www.youtube.com/playlist'), YtRoute.none);
    expect(c('https://www.youtube.com/watch?list=PLx'), const YtRoute(YtRouteKind.playlist, 'PLx'));
  });
  test('videos', () {
    expect(c('https://m.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ'), const YtRoute(YtRouteKind.watch, 'dQw4w9WgXcQ'));
    expect(c('https://youtu.be/dQw4w9WgXcQ'), const YtRoute(YtRouteKind.watch, 'dQw4w9WgXcQ'));
    expect(c('https://www.youtube.com/shorts/dQw4w9WgXcQ'), const YtRoute(YtRouteKind.watch, 'dQw4w9WgXcQ'));
    expect(c('https://www.youtube.com/watch?v=bad'), YtRoute.none);
  });
  test('channels', () {
    expect(c('https://www.youtube.com/@hodoo'), const YtRoute(YtRouteKind.channel, '@hodoo'));
    expect(c('https://m.youtube.com/channel/UC1234567890'), const YtRoute(YtRouteKind.channel, 'UC1234567890'));
    expect(c('https://www.youtube.com/c/hodoo'), const YtRoute(YtRouteKind.channel, '@hodoo'));
  });
  test('others are left alone', () {
    expect(c('https://m.youtube.com/'), YtRoute.none);
    expect(c('https://www.youtube.com/results?search_query=x'), YtRoute.none);
    expect(c('https://music.youtube.com/watch?v=dQw4w9WgXcQ'), YtRoute.none);
    expect(c('https://example.com/watch?v=dQw4w9WgXcQ'), YtRoute.none);
  });
}
