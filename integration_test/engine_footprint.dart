import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void registerEngineFootprintTest(IntegrationTestWidgetsFlutterBinding binding) {
  testWidgets('bundled engine version and real storage footprint are readable', (_) async {
    const bridge = MethodChannel('vidora/engine');
    final before = await bridge.invokeMapMethod<String, int>('storageUsage');
    final engine = await bridge.invokeMapMethod<String, Object?>('engineStatus');
    final after = await bridge.invokeMapMethod<String, int>('storageUsage');
    expect(engine?['version'], matches(RegExp(r'^\d{4}\.\d{2}\.\d{2}')));
    expect(after?['apk'], greaterThan(0));
    expect(after?['engine'], greaterThan(0));
    expect(after?['freeBytes'], greaterThan(0));
    (binding.reportData ??= <String, dynamic>{}).addAll({
      'debug_fixture_android_apk_bytes': after!['apk'],
      'debug_fixture_engine_before_bytes': before!['engine'],
      'debug_fixture_engine_after_bytes': after['engine'],
      if ((after['appBytes'] ?? -1) >= 0) 'debug_fixture_installed_app_bytes': after['appBytes'],
    });
  });
}
