import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/diagnostics/logger.dart';

void main() {
  setUp(() {
    DiagLog.clear();
    DiagLog.now = () => DateTime(2026, 12, 2, 10, 0, 0);
  });

  group('sanitize', () {
    test('link query strings are removed', () {
      final s = DiagLog.sanitize('failed https://example.com/watch?v=abc&sig=SECRET now');
      expect(s, contains('https://example.com/watch?'));
      expect(s, isNot(contains('SECRET')));
      expect(s, isNot(contains('v=abc')));
    });
    test('secrets, e-mails, numbers and tokens are removed', () {
      expect(DiagLog.sanitize('cookie=abc123'), isNot(contains('abc123')));
      expect(DiagLog.sanitize('mail me at a.b@example.com'), contains('<email>'));
      expect(DiagLog.sanitize('id 123456789012'), contains('<number>'));
      expect(DiagLog.sanitize('t ${'a' * 40}'), contains('<token>'));
    });
    test('long lines are capped', () {
      expect(DiagLog.sanitize('x ' * 500).length, lessThanOrEqualTo(401));
    });
  });

  test('ring buffer keeps only the newest lines', () {
    for (var i = 0; i < DiagLog.maxLines + 50; i++) {
      DiagLog.add('t', 'problem number $i');
    }
    expect(DiagLog.length, DiagLog.maxLines);
    expect(DiagLog.lines.last, contains('problem number ${DiagLog.maxLines + 49}'));
    expect(DiagLog.lines.first, isNot(contains('problem number 0 ')));
  });

  test('the same problem in a row is counted, not repeated', () {
    DiagLog.add('t', 'same');
    DiagLog.add('t', 'same');
    expect(DiagLog.length, 1);
    expect(DiagLog.lines.single, contains('(×2)'));
    DiagLog.add('t', 'other');
    expect(DiagLog.length, 2);
  });

  test('report contains the summary and the problems', () {
    DiagLog.add('engine', 'boom');
    final r = DiagLog.report(summary: {'النسخة': '1.2.3', 'الجهاز': 'android'});
    expect(r, contains('النسخة: 1.2.3'));
    expect(r, contains('engine: boom'));
  });

  test('empty report says so, and clear empties the buffer', () {
    expect(DiagLog.report(summary: const {}), contains('مفيش مشاكل'));
    DiagLog.add('t', 'x');
    DiagLog.clear();
    expect(DiagLog.length, 0);
  });
}
