import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';
import 'package:vidora/core/engine/links.dart';

void main() {
  test('extracts a shared URL from Arabic text', () {
    expect(extractMediaLink('شوف ده https://example.com/a?v=1، دلوقتي'), 'https://example.com/a?v=1');
    expect(extractMediaLink('كلام عادي'), isNull);
    expect(extractMediaLink('https://'), isNull);
  });

  MediaInfo sample() => MediaInfo.fromJson({
        'duration': 100,
        'formats': [
          {'height': 360, 'vcodec': 'h264', 'filesize': 10 * 1048576},
          {'height': 720, 'vcodec': 'h264', 'filesize': 40 * 1048576},
          {'height': 360, 'vcodec': 'h264'},
          {'vcodec': 'none', 'acodec': 'aac', 'ext': 'm4a', 'filesize': 1048576},
        ]
      }, 'https://example.com');

  test('orders distinct video heights and includes audio options', () {
    final info = sample();
    expect(info.options.where((o) => !o.audio).map((o) => o.label), ['720p', '360p']);
    expect(info.options.where((o) => o.audio).length, 3);
  });

  test('size presets pick the right option', () {
    final o = sample().options;
    expect(pickWithin(o, 25 * 1048576)?.label, '360p');
    expect(pickWithin(o, 100 * 1048576)?.label, '720p');
    expect(pickWithin(o, 1000), isNull);
    expect(smallestVideo(o)?.label, '360p');
    expect(mobileBest(o)?.label, '360p');
    expect(bestVideo(o)?.label, '720p');
  });

  test('multi-file post exposes its items', () {
    final info = MediaInfo.fromJson({
      'title': 'post',
      'entries': [
        {'ext': 'jpg', 'url': 'https://x/1.jpg'},
        {'ext': 'mp4', 'vcodec': 'h264'},
      ]
    }, 'https://example.com/p/1');
    expect(info.items.length, 2);
    expect(info.items.first.video, isFalse);
    expect(info.items.last.video, isTrue);
  });

  test('explains links that cannot be analysed', () {
    expect(checkLink('').ok, isFalse);
    expect(checkLink('كلام عادي').problem?.canSearch, isTrue);
    expect(checkLink('https://abc').ok, isFalse);
    expect(checkLink('https://www.youtube.com/').problem?.canBrowse, isTrue);
    expect(checkLink('youtu.be/abc').url, 'https://youtu.be/abc');
    expect(checkLink('شوف https://example.com/v/1').ok, isTrue);
  });

  test('failure kinds and update messages', () {
    expect(failKind('OSError: No space left on device'), FailKind.space);
    expect(failKind('ERROR: Requested format is not available'), FailKind.format);
    expect(failKind('Unable to resolve host'), FailKind.network);
    expect(friendlyUpdate('ALREADY_UP_TO_DATE').contains('محدّث'), isTrue);
  });
}
