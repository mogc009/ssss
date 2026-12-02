import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/youtube/yt_api.dart';
import 'package:vidora/features/youtube/yt_description.dart';

void main() {
  group('YtPage.parse (search / related pages)', () {
    final raw = jsonEncode({
      'items': [
        {'kind': 'video', 'id': 'abcdefghijk', 'title': 'Relaxing piano', 'channel': 'Calm', 'channelId': 'UC1', 'views': '2M views', 'published': '3 months ago', 'duration': 3734, 'thumbnail': 'https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg', 'avatar': '//yt3.ggpht.com/a.jpg'},
        {'kind': 'video', 'id': 'shortvid001', 'title': 'Night short', 'short': true, 'duration': 0},
        {'kind': 'playlist', 'id': 'PL123', 'title': 'Sad songs', 'channel': 'Calm', 'count': '280', 'thumbnail': '//i.ytimg.com/p.jpg', 'first': 'abcdefghijk'},
        {'kind': 'channel', 'id': 'UC9', 'title': 'Calm channel', 'thumbnail': '//yt3.ggpht.com/c.jpg', 'subs': '450K subscribers'},
        {'kind': 'video', 'id': 'noTitle0000', 'title': ''},
      ],
      'continuation': 'TOKEN',
    });

    test('splits videos, shorts, playlists and channels', () {
      final p = YtPage.parse(raw);
      expect(p.videos.length, 2); // the untitled one is dropped
      expect(p.longVideos.map((v) => v.id), ['abcdefghijk']);
      expect(p.shorts.map((v) => v.id), ['shortvid001']);
      expect(p.playlists.single.id, 'PL123');
      expect(p.channels.single.subs, '450K subscribers');
      expect(p.next, 'TOKEN');
    });

    test('keeps avatars, first video of a playlist and fixes // urls', () {
      final p = YtPage.parse(raw);
      expect(p.videos.first.avatar, 'https://yt3.ggpht.com/a.jpg');
      expect(p.playlists.single.thumbnail, 'https://i.ytimg.com/p.jpg');
      expect(p.playlists.single.firstId, 'abcdefghijk');
      expect(p.playlists.single.toSearchItem().firstUrl, 'https://www.youtube.com/watch?v=abcdefghijk');
      expect(p.channels.single.thumbnail, 'https://yt3.ggpht.com/c.jpg');
    });

    test('a null / "null" continuation means the last page', () {
      expect(YtPage.parse(jsonEncode({'items': [], 'continuation': null})).next, isNull);
      expect(YtPage.parse(jsonEncode({'items': [], 'continuation': 'null'})).next, isNull);
    });
  });

  group('YtWatchData.parse', () {
    final text = 'قائمة: https://example.com/list\nالفصول 0:00 مقدمة';
    final raw = jsonEncode({
      'items': [
        {'kind': 'video', 'id': 'relatedvid01', 'title': 'Related one', 'channel': 'X'},
      ],
      'continuation': 'REL',
      'details': {
        'title': 'Main video',
        'views': '2M views',
        'date': 'Jan 1',
        'likes': '3.2K',
        'liked': true,
        'channel': 'Calm',
        'channelId': 'UC1',
        'channelAvatar': '//yt3.ggpht.com/a.jpg',
        'subscribers': '450K',
        'subscribed': false,
        'subParams': 'SUBP',
        'unsubParams': 'UNSUBP',
        'description': {
          'text': text,
          'links': [
            {'start': 7, 'len': 24, 'type': 'url', 'value': 'https://example.com/list'},
            {'start': 900, 'len': 5, 'type': 'url', 'value': 'https://out.of/range'}, // outside the text: dropped
          ],
        },
      },
    });

    test('details, related page and description links', () {
      final d = YtWatchData.parse(raw);
      expect(d.details.title, 'Main video');
      expect(d.details.liked, isTrue);
      expect(d.details.subscribed, isFalse);
      expect(d.details.channelAvatar, 'https://yt3.ggpht.com/a.jpg');
      expect(d.details.subParams, 'SUBP');
      expect(d.related.videos.single.id, 'relatedvid01');
      expect(d.related.next, 'REL');
      expect(d.details.description.links.length, 1);
    });

    test('a page without details still parses', () {
      final d = YtWatchData.parse(jsonEncode({'items': [], 'continuation': null}));
      expect(d.details.title, '');
      expect(d.related.videos, isEmpty);
    });

    test('copyWith flips like / subscribe only', () {
      final d = YtWatchData.parse(raw).details.copyWith(liked: false, subscribed: true);
      expect(d.liked, isFalse);
      expect(d.subscribed, isTrue);
      expect(d.title, 'Main video');
    });
  });

  group('splitDescription', () {
    test('finds addresses, timestamps and hashtags without any link data', () {
      final parts = splitDescription(const YtDescription('Intro 0:00 then 1:02:03 see https://a.com/x. #موسيقى_هادية and #tag!', []));
      final tap = parts.where((p) => p.tappable).toList();
      expect(tap.map((p) => p.type), ['seek', 'seek', 'url', 'hashtag', 'hashtag']);
      expect(tap[0].value, '0');
      expect(tap[1].value, '3723');
      expect(tap[2].text, 'https://a.com/x'); // the sentence dot is not part of the address
      expect(tap[3].value, 'موسيقى_هادية');
      expect(tap[4].value, 'tag');
      // nothing is lost: the parts put back together are the original text
      expect(parts.map((p) => p.text).join(), 'Intro 0:00 then 1:02:03 see https://a.com/x. #موسيقى_هادية and #tag!');
    });

    test('server links win over the automatic ones and keep their real value', () {
      const text = 'Shop: example.com/s… and 5:00';
      final parts = splitDescription(const YtDescription(text, [YtLink(6, 14, 'url', 'https://example.com/shop?id=1')]));
      final first = parts.firstWhere((p) => p.tappable);
      expect(first.text, 'example.com/s…');
      expect(first.value, 'https://example.com/shop?id=1');
      expect(parts.where((p) => p.type == 'seek').single.value, '300');
      expect(parts.map((p) => p.text).join(), text);
    });

    test('overlapping or out of range links are ignored safely', () {
      const text = 'abcdef';
      final parts = splitDescription(const YtDescription(text, [YtLink(0, 4, 'url', 'u1'), YtLink(2, 2, 'url', 'u2'), YtLink(5, 9, 'url', 'u3')]));
      expect(parts.map((p) => p.text).join(), text);
      expect(parts.where((p) => p.tappable).length, 1);
    });

    test('numbers that only look like times are plain text', () {
      final parts = splitDescription(const YtDescription('Version 12:3456 and ratio 1:2', []));
      expect(parts.every((p) => !p.tappable), isTrue);
    });

    test('ytClockSeconds', () {
      expect(ytClockSeconds('12:30'), 750);
      expect(ytClockSeconds('1:00:00'), 3600);
      expect(ytClockSeconds('x:1'), isNull);
    });
  });
}
