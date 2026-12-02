import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/update/update_service.dart';

void main() {
  test('NativeUpdateStatus fraction and confirm flag', () {
    const s = NativeUpdateStatus(state: 'confirm', done: 50, total: 200, confirm: true);
    expect(s.fraction, 0.25);
    expect(s.confirm, isTrue);
    const idle = NativeUpdateStatus(state: 'idle', done: 0, total: 0);
    expect(idle.fraction, isNull);
    expect(idle.confirm, isFalse);
  });
}
