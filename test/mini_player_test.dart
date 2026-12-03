import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/player/mini_player.dart';

void main() {
  testWidgets('video mini-player attaches the shared frame and reopens a paused session', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    const engine = MethodChannel('vidora/engine');
    const progress = MethodChannel('vidora/progress');
    const video = MethodChannel('ibetoo/mini_video');
    const uri = 'content://media/external/video/media/42';
    final commands = <MethodCall>[];
    final textures = <MethodCall>[];
    messenger.setMockMethodCallHandler(progress, (_) async => null);
    messenger.setMockMethodCallHandler(engine, (call) async {
      if (call.method == 'player' && call.arguments['op'] == 'state') {
        return {
          'active': true, 'video': true, 'uri': uri, 'title': 'Local video',
          'videoWidth': 320, 'videoHeight': 180, 'pos': 1500, 'dur': 4000,
        };
      }
      commands.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(video, (call) async {
      textures.add(call);
      return call.method == 'attach' ? 7 : null;
    });
    addTearDown(() {
      for (final channel in [engine, progress, video]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    await tester.pumpWidget(ProviderScope(child: MaterialApp(
      theme: _theme,
      home: const Scaffold(bottomNavigationBar: MiniPlayer()),
    )));
    await tester.pumpAndSettle();
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 7);
    expect(find.byTooltip('تشغيل'), findsOneWidget);
    await tester.tap(find.text('Local video'));
    await tester.pump();
    final open = commands.singleWhere((call) => call.method == 'play');
    expect(open.arguments, {'uri': uri, 'audio': false, 'resumePlayer': true});

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final attach = textures.firstWhere((call) => call.method == 'attach');
    expect(textures.last.method, 'detach');
    expect(textures.last.arguments, attach.arguments);
  });
}

final _theme = ThemeData(extensions: const [VkTokens.dark]);
