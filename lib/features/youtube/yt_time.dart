/// YouTube only gives relative publish text ("قبل 3 أيام"). This turns it into an approximate
/// moment so uploads can be ordered and shown with a date. It is always labelled as approximate;
/// nothing here pretends to be an exact timestamp.
class YtWhen {
  final DateTime at;

  /// True when the unit was minutes or hours, so a clock time is meaningful.
  final bool hasClock;
  const YtWhen(this.at, this.hasClock);
}

const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';

String _digits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = _arabicDigits.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}

// (word fragment, unit in seconds, dual-form word meaning exactly two)
const _units = <(String, int, String)>[
  ('ثانية', 1, 'ثانيتين'),
  ('ثواني', 1, 'ثانيتين'),
  ('ثوان', 1, 'ثانيتين'),
  ('دقيقة', 60, 'دقيقتين'),
  ('دقائق', 60, 'دقيقتين'),
  ('ساعة', 3600, 'ساعتين'),
  ('ساعات', 3600, 'ساعتين'),
  ('يوم', 86400, 'يومين'),
  ('أيام', 86400, 'يومين'),
  ('أسبوع', 604800, 'أسبوعين'),
  ('أسابيع', 604800, 'أسبوعين'),
  ('شهر', 2592000, 'شهرين'),
  ('أشهر', 2592000, 'شهرين'),
  ('شهور', 2592000, 'شهرين'),
  ('سنة', 31536000, 'سنتين'),
  ('سنوات', 31536000, 'سنتين'),
  ('عام', 31536000, 'عامين'),
  ('second', 1, ''),
  ('minute', 60, ''),
  ('hour', 3600, ''),
  ('day', 86400, ''),
  ('week', 604800, ''),
  ('month', 2592000, ''),
  ('year', 31536000, ''),
];

/// Parses "قبل 3 أيام", "قبل ساعتين", "3 days ago", "Streamed 2 hours ago"... or returns null.
YtWhen? parsePublished(String text, {DateTime? now}) {
  final t = _digits(text.trim().toLowerCase());
  if (t.isEmpty) return null;
  // longest fragments first so "ساعات" is not read as "ساعة"
  final order = [..._units]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  for (final u in order) {
    final dualHit = u.$3.isNotEmpty && t.contains(u.$3);
    if (!dualHit && !t.contains(u.$1)) continue;
    var n = 1;
    if (dualHit) {
      n = 2;
    } else {
      final m = RegExp(r'\d+').firstMatch(t);
      if (m != null) n = int.parse(m.group(0)!);
    }
    final base = now ?? DateTime.now();
    return YtWhen(base.subtract(Duration(seconds: n * u.$2)), u.$2 <= 3600);
  }
  return null;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "قبل 3 ساعات · ≈ 2026/12/02 14:10" (clock only for minutes/hours; date only for days and more).
String publishedLabel(String relative, YtWhen? w) {
  if (w == null) return relative;
  final d = '${w.at.year}/${_two(w.at.month)}/${_two(w.at.day)}';
  final clock = w.hasClock ? ' ${_two(w.at.hour)}:${_two(w.at.minute)}' : '';
  return '$relative · ≈ $d$clock';
}
