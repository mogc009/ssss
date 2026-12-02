import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/downloads/schedule_sheet.dart' show fmtClock, fmtWhen;

void main() {
  test('fmtClock uses a 12-hour clock with ص / م', () {
    expect(fmtClock(DateTime(2026, 12, 2, 14, 5)), '2:05 م');
    expect(fmtClock(DateTime(2026, 12, 2, 0, 0)), '12:00 ص');
    expect(fmtClock(DateTime(2026, 12, 2, 12, 30)), '12:30 م');
    expect(fmtClock(DateTime(2026, 12, 2, 23, 59)), '11:59 م');
    expect(fmtClock(DateTime(2026, 12, 2, 9, 30)), '9:30 ص');
  });

  test('fmtWhen names today, tomorrow and later days', () {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day, 9, 30);
    expect(fmtWhen(today), 'النهارده  9:30 ص');
    final tomorrow = DateTime(n.year, n.month, n.day + 1, 9, 30);
    expect(fmtWhen(tomorrow), contains('9:30 ص'));
    final later = DateTime(n.year, n.month, n.day + 3, 9, 30);
    expect(fmtWhen(later), contains('/'));
  });
}
