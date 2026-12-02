import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';

void main() {
  test('PreviewStream.fromInfo reads headers, qualities and audio tracks', () {
    final s = PreviewStream.fromInfo({
      'stream': 'https://x/v.mp4',
      'ua': 'UA',
      'referer': '',
      'height': 720,
      'qualities': [
        {'height': 1080, 'muxed': false, 'url': 'https://x/v', 'audioUrl': 'https://x/a'},
        {'height': 720, 'muxed': true},
      ],
      'audioTracks': [
        {'id': 'en', 'name': 'English', 'isDefault': true},
        {'id': 'ar', 'name': 'Arabic', 'isDefault': false},
      ],
    });
    expect(s.url, 'https://x/v.mp4');
    expect(s.headers, {'User-Agent': 'UA'});
    expect(s.height, 720);
    expect(s.qualities.first.muxed, false);
    expect(s.qualities.first.audioUrl, 'https://x/a');
    expect(s.qualities.first.url, 'https://x/v');
    expect(s.audioTracks.length, 2);
    expect(s.audioTracks.last.name, 'Arabic');
  });

  test('PreviewStream.fromInfo rejects an empty stream', () {
    expect(() => PreviewStream.fromInfo({'stream': ''}), throwsException);
  });
}
