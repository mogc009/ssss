import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/media_tools/media_range.dart';

void main() {
  test('native Arabic errors are shown as they are, without the exception class', () {
    final e = PlatformException(code: 'ENGINE', message: 'IllegalStateException: تعذر القص: الملف تالف أو مش مكتمل <- IOException: x');
    expect(toolError(e), 'تعذر القص: الملف تالف أو مش مكتمل');
  });

  test('plain English failures fall back to the generic friendly message', () {
    final e = PlatformException(code: 'ENGINE', message: 'RuntimeException: boom');
    expect(toolError(e), isNotEmpty);
    expect(toolError(e), isNot(contains('RuntimeException')));
  });
}
