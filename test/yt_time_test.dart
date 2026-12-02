import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/youtube/yt_time.dart';

void main() {
  final now = DateTime(2026, 12, 2, 12, 0);

  test('Arabic relative text in days has no clock', () {
    final w = parsePublished('قبل 3 أيام', now: now)!;
    expect(w.at, now.subtract(const Duration(days: 3)));
    expect(w.hasClock, isFalse);
  });

  test('Arabic digits are understood', () {
    final w = parsePublished('قبل ٣ أيام', now: now)!;
    expect(w.at, now.subtract(const Duration(days: 3)));
  });

  test('minutes and hours carry a clock', () {
    final m = parsePublished('قبل 5 دقائق', now: now)!;
    expect(m.at, now.subtract(const Duration(minutes: 5)));
    expect(m.hasClock, isTrue);
    final h = parsePublished('قبل ساعتين', now: now)!;
    expect(h.at, now.subtract(const Duration(hours: 2)));
    expect(h.hasClock, isTrue);
  });

  test('dual forms mean two', () {
    expect(parsePublished('قبل يومين', now: now)!.at, now.subtract(const Duration(days: 2)));
  });

  test('English text works too', () {
    expect(parsePublished('3 days ago', now: now)!.at, now.subtract(const Duration(days: 3)));
    final s = parsePublished('Streamed 2 hours ago', now: now)!;
    expect(s.at, now.subtract(const Duration(hours: 2)));
    expect(s.hasClock, isTrue);
  });

  test('older text is ordered correctly', () {
    final week = parsePublished('قبل 2 أسابيع', now: now)!;
    final day = parsePublished('قبل 3 أيام', now: now)!;
    expect(week.at.isBefore(day.at), isTrue);
  });

  test('unknown or empty text gives null', () {
    expect(parsePublished('', now: now), isNull);
    expect(parsePublished('xyz', now: now), isNull);
  });

  test('the label is marked approximate and adds a clock only when meaningful', () {
    final day = YtWhen(DateTime(2026, 12, 2, 14, 10), false);
    final hour = YtWhen(DateTime(2026, 12, 2, 14, 10), true);
    expect(publishedLabel('قبل 3 أيام', day), 'قبل 3 أيام · ≈ 2026/12/02');
    expect(publishedLabel('قبل ساعتين', hour), 'قبل ساعتين · ≈ 2026/12/02 14:10');
    expect(publishedLabel('قبل شهر', null), 'قبل شهر');
  });
}
