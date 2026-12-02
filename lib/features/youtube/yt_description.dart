import 'yt_api.dart';

/// One piece of a description: plain text, or something tappable.
/// type: text | url | seek (value = seconds) | hashtag (value = the word without #) | channel (value = id) | video (value = id).
class YtDescPart {
  final String text, type, value;
  const YtDescPart(this.text, this.type, [this.value = '']);
  bool get tappable => type != 'text';

  @override
  bool operator ==(Object other) => other is YtDescPart && other.text == text && other.type == type && other.value == value;
  @override
  int get hashCode => Object.hash(text, type, value);
  @override
  String toString() => '$type:$text${value.isEmpty ? '' : '=>$value'}';
}

final RegExp _auto = RegExp(
  r'(?<url>https?://[^\s<>"\x27]+)|(?<time>(?<![\d:])(?:\d{1,2}:)?\d{1,2}:\d{2}(?![\d:]))|(?<tag>#[\p{L}\p{N}_]+)',
  unicode: true,
);

/// Seconds of "1:02:03" / "12:30" (null when it is not a time).
int? ytClockSeconds(String t) {
  final p = t.split(':').map(int.tryParse).toList();
  if (p.isEmpty || p.any((e) => e == null) || p.length > 3) return null;
  return p.fold<int>(0, (a, b) => a * 60 + b!);
}

/// Splits a description into text and tappable parts. YouTube's own links come first (their text can be
/// shortened, so the real address is kept in `value`); in the text between them plain addresses, timestamps
/// and hashtags are found too, so a description is fully tappable even when it carried no link data.
List<YtDescPart> splitDescription(YtDescription d) {
  final text = d.text;
  final out = <YtDescPart>[];
  void plain(String s) {
    var at = 0;
    for (final m in _auto.allMatches(s)) {
      if (m.start > at) out.add(YtDescPart(s.substring(at, m.start), 'text'));
      var hit = m.group(0)!;
      var end = m.end;
      if (m.namedGroup('url') != null) {
        // a trailing ". , ; : ! ? )" belongs to the sentence, not to the address
        while (hit.length > 8 && '.,;:!?)]'.contains(hit[hit.length - 1])) {
          hit = hit.substring(0, hit.length - 1);
          end--;
        }
        out.add(YtDescPart(hit, 'url', hit));
      } else if (m.namedGroup('time') != null) {
        final secs = ytClockSeconds(hit);
        out.add(secs == null ? YtDescPart(hit, 'text') : YtDescPart(hit, 'seek', secs.toString()));
      } else {
        out.add(YtDescPart(hit, 'hashtag', hit.substring(1)));
      }
      at = end;
    }
    if (at < s.length) out.add(YtDescPart(s.substring(at), 'text'));
  }

  final links = [...d.links]..sort((a, b) => a.start.compareTo(b.start));
  var at = 0;
  for (final l in links) {
    if (l.start < at || l.start + l.len > text.length) continue; // overlapping / out of range: skip
    if (l.start > at) plain(text.substring(at, l.start));
    out.add(YtDescPart(text.substring(l.start, l.start + l.len), l.type, l.value));
    at = l.start + l.len;
  }
  if (at < text.length) plain(text.substring(at));
  // neighbouring plain texts are merged (one run per paragraph is easier to select and lay out)
  final merged = <YtDescPart>[];
  for (final p in out) {
    if (p.type == 'text' && merged.isNotEmpty && merged.last.type == 'text') {
      merged[merged.length - 1] = YtDescPart(merged.last.text + p.text, 'text');
    } else {
      merged.add(p);
    }
  }
  return merged;
}
