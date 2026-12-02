import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/icons/vk_icons.dart';

void main() {
  test('every icon path parses and stays on the 24 grid', () {
    final src = File('lib/core/icons/vk_icons.dart').readAsStringSync();
    final paths = RegExp(r"VIcon\(\s*'([^']+)'").allMatches(src).map((m) => m.group(1)!).toList();
    expect(paths.length, greaterThanOrEqualTo(100));
    for (final d in paths) {
      final b = parseSvgPath(d).getBounds();
      expect(b.isEmpty, isFalse, reason: d);
      expect(b.left, greaterThanOrEqualTo(-2), reason: d);
      expect(b.top, greaterThanOrEqualTo(-2), reason: d);
      expect(b.right, lessThanOrEqualTo(26), reason: d);
      expect(b.bottom, lessThanOrEqualTo(26), reason: d);
    }
  });
}
