import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/player/listen_history.dart';

ListenEntry e(String url, {int at = 1, String title = 't'}) => ListenEntry(id: ListenEntry.idOf(url), url: url, title: title, addedAt: at);

void main() {
  test('idOf extracts YouTube ids and keeps other addresses', () {
    expect(ListenEntry.idOf('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5'), 'dQw4w9WgXcQ');
    expect(ListenEntry.idOf('https://youtu.be/dQw4w9WgXcQ?si=x'), 'dQw4w9WgXcQ');
    expect(ListenEntry.idOf('https://youtube.com/shorts/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(ListenEntry.idOf('https://example.com/a.mp4'), 'https://example.com/a.mp4');
  });

  test('upsert puts the newest first and dedupes by id', () {
    var l = <ListenEntry>[];
    l = ListenHistory.upsert(l, e('https://youtu.be/aaaaaaaaaaa', at: 1));
    l = ListenHistory.upsert(l, e('https://youtu.be/bbbbbbbbbbb', at: 2));
    l = ListenHistory.upsert(l, e('https://www.youtube.com/watch?v=aaaaaaaaaaa', at: 3, title: 'again'));
    expect(l.length, 2);
    expect(l.first.id, 'aaaaaaaaaaa');
    expect(l.first.title, 'again');
    expect(l.last.id, 'bbbbbbbbbbb');
  });

  test('upsert never grows past the cap', () {
    var l = <ListenEntry>[];
    for (var i = 0; i < ListenHistory.cap + 25; i++) {
      l = ListenHistory.upsert(l, e('https://example.com/$i', at: i));
    }
    expect(l.length, ListenHistory.cap);
    expect(l.first.url, 'https://example.com/${ListenHistory.cap + 24}');
  });

  test('encode and decode round trip, and bad data is ignored', () {
    final l = [
      const ListenEntry(id: 'x', url: 'https://youtu.be/x', title: 'عنوان', channel: 'قناة', thumb: 'https://i/x.jpg', durationMs: 5000, positionMs: 1200, addedAt: 9),
    ];
    final back = ListenHistory.decode(ListenHistory.encode(l));
    expect(back.length, 1);
    expect(back.first.title, 'عنوان');
    expect(back.first.channel, 'قناة');
    expect(back.first.durationMs, 5000);
    expect(back.first.positionMs, 1200);
    expect(ListenHistory.decode('not json'), isEmpty);
    expect(ListenHistory.decode('[1,{"x":2},{"url":"https://a.b/c"}]').length, 1);
    expect(ListenHistory.decode(null), isEmpty);
  });
}
