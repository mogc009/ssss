import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/browser/sniffer.dart';

void main() {
  group('classifyUrl', () {
    test('files and playlists', () {
      expect(classifyUrl('https://cdn.example.com/v/movie.mp4'), SniffClass.file);
      expect(classifyUrl('https://cdn.example.com/master.m3u8'), SniffClass.hlsPlaylist);
      expect(classifyUrl('https://cdn.example.com/manifest.mpd'), SniffClass.dash);
      expect(classifyUrl('https://cdn.example.com/v.mp4?token=abc'), SniffClass.file);
    });
    test('segments', () {
      expect(classifyUrl('https://cdn.example.com/v/seg-12.ts'), SniffClass.segment);
      expect(classifyUrl('https://cdn.example.com/v.mp4?range=0-100'), SniffClass.segment);
    });
    test('trackers are junk', () {
      expect(classifyUrl('https://stats.doubleclick.net/x.mp4'), SniffClass.junk);
      expect(classifyUrl('not a url'), SniffClass.junk);
    });
  });

  test('normalizeMediaUrl drops throw-away parameters', () {
    final a = normalizeMediaUrl('https://cdn.example.com/v.mp4?id=1&range=0-100');
    final b = normalizeMediaUrl('https://cdn.example.com/v.mp4?id=1&range=100-200');
    expect(a, b);
    expect(a, isNot(contains('range')));
    expect(a, contains('id=1'));
  });

  group('SniffedMedia.tryParse', () {
    test('valid entry', () {
      final m = SniffedMedia.tryParse({'u': 'https://x.example.com/a/v.mp4', 'k': 'v', 'p': 'https://x.example.com/p.jpg'})!;
      expect(m.extension, 'mp4');
      expect(m.fileName, 'v.mp4');
      expect(m.audio, isFalse);
      expect(m.poster, isNotEmpty);
    });
    test('untrusted data is dropped', () {
      expect(SniffedMedia.tryParse({'u': 'https://x.example.com/v.mp4', 'k': 'x'}), isNull);
      expect(SniffedMedia.tryParse({'u': 'ftp://x.example.com/v.mp4', 'k': 'v'}), isNull);
      expect(SniffedMedia.tryParse('text'), isNull);
      expect(SniffedMedia.tryParse({'u': 5, 'k': 'v'}), isNull);
    });
    test('an insecure poster is ignored', () {
      final m = SniffedMedia.tryParse({'u': 'https://x.example.com/v.mp4', 'k': 'v', 'p': 'http://x.example.com/p.jpg'})!;
      expect(m.poster, '');
    });
  });

  test('decodeBridgeMessage', () {
    expect(decodeBridgeMessage('{"a":1}'), {'a': 1});
    expect(decodeBridgeMessage('[1]'), isNull);
    expect(decodeBridgeMessage('not json'), isNull);
  });
}
