import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';

void main() {
  test('engine failure copy explains what to do and preserves current engine', () {
    String explain(String cause) =>
        engineUpdateError(PlatformException(code: 'ENGINE', message: cause));
    expect(explain('not enough space'), contains('فضّي مساحة'));
    expect(explain('HTTP error 503'), contains('المصدر مش متاح'));
    expect(explain('release checksum mismatch'), contains('ماعدّتش الفحص'));
    expect(explain('engine update busy'), contains('بعد ما يخلص'));
    expect(explain('failed'), contains('المحرك الحالي ما اتغيّرش'));
    expect(friendlyUpdate('ALREADY_UP_TO_DATE'), contains('مفيش تحديث جديد'));
  });
}
