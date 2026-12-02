import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';
import 'package:vidora/features/youtube/yt_api.dart';

void main() {
  group('SearchItem kinds', () {
    test('a plain video stays a video', () {
      final i = SearchItem.fromJson({'id': 'abc123', 'title': 'x', 'duration': 90});
      expect(i.kind, 'video');
      expect(i.isPlaylist, isFalse);
      expect(i.isShort, isFalse);
      expect(i.url, 'https://www.youtube.com/watch?v=abc123');
      expect(i.thumbnail, contains('abc123'));
    });

    test('a playlist result keeps its link, count and first video', () {
      final i = SearchItem.fromJson({
        'id': 'PL1',
        'title': 'قائمة',
        'kind': 'playlist',
        'count': '24',
        'first': 'vid1',
        'webpage_url': 'https://www.youtube.com/playlist?list=PL1',
        'thumbnail': '',
      });
      expect(i.isPlaylist, isTrue);
      expect(i.count, '24');
      expect(i.url, 'https://www.youtube.com/playlist?list=PL1');
      expect(i.firstUrl, 'https://www.youtube.com/watch?v=vid1');
      // an empty thumbnail must not hide the fallback logic
      expect(i.thumbnail, isNull);
    });

    test('a short result is flagged', () {
      final i = SearchItem.fromJson({'id': 's1', 'title': 't', 'kind': 'short', 'webpage_url': 'https://www.youtube.com/shorts/s1'});
      expect(i.isShort, isTrue);
      expect(i.firstUrl, isNull);
      expect(i.count, isNull);
    });

    test('unknown kinds fall back to video', () {
      expect(SearchItem.fromJson({'id': 'q', 'title': 't', 'kind': 'weird'}).kind, 'video');
    });
  });

  group('YtVideo helpers', () {
    test('idOf reads watch, shorts, youtu.be and bare ids', () {
      expect(YtVideo.idOf('https://www.youtube.com/watch?v=AAA&list=PL'), 'AAA');
      expect(YtVideo.idOf('https://www.youtube.com/shorts/BBB'), 'BBB');
      expect(YtVideo.idOf('https://youtu.be/CCC'), 'CCC');
      expect(YtVideo.idOf('DDD'), 'DDD');
    });

    test('fromSearch keeps the short flag and the id', () {
      final s = SearchItem('t', 'https://www.youtube.com/shorts/ZZZ', null, 'ch', null, kind: 'short');
      final v = YtVideo.fromSearch(s);
      expect(v.id, 'ZZZ');
      expect(v.isShort, isTrue);
      expect(v.toSearchItem().isShort, isTrue);
      expect(v.thumbnail, contains('ZZZ'));
    });

    test('map round trip keeps isShort only when set', () {
      const v = YtVideo('a', 't', 'c', 'cid', '1K', 'اليوم', 30, 'th', isShort: true);
      expect(YtVideo.fromMap(v.toMap()).isShort, isTrue);
      const w = YtVideo('a', 't', 'c', 'cid', '1K', 'اليوم', 30, 'th');
      expect(w.toMap().containsKey('short'), isFalse);
      expect(YtVideo.fromMap(w.toMap()).isShort, isFalse);
    });
  });

  group('YtPlaylist', () {
    test('link, search item and protocol-relative thumbnail', () {
      final p = YtPlaylist.fromMap({'id': 'PLx', 'title': 'T', 'channel': 'C', 'count': '12', 'thumbnail': '//i.ytimg.com/a.jpg'});
      expect(p.url, 'https://www.youtube.com/playlist?list=PLx');
      expect(p.thumbnail, 'https://i.ytimg.com/a.jpg');
      final s = p.toSearchItem();
      expect(s.isPlaylist, isTrue);
      expect(s.count, '12');
      expect(s.uploader, 'C');
    });

    test('page keeps playlists and exposes its shorts', () {
      const page = YtPage(
        [YtVideo('a', 't', '', '', '', '', 20, 'th', isShort: true), YtVideo('b', 't', '', '', '', '', 200, 'th')],
        [],
        null,
        [YtPlaylist('p', 't', '', '', '')],
      );
      expect(page.shorts.map((v) => v.id), ['a']);
      expect(page.playlists.length, 1);
      expect(YtPage.empty.playlists, isEmpty);
    });
  });
}
