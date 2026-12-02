import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vidora/engine');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('retry can request a fresh link and cancellation targets only its lookup', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'playbackLookup') return {'stream': 'https://example.com/video'};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final lookup = PlaybackLookup();
    final stream = await lookup.resolve('https://youtu.be/abcdefghijk', 480, fallback: true);
    expect(stream.url, 'https://example.com/video');
    expect(calls.single.arguments['fallback'], true);
    final id = calls.single.arguments['id'];
    lookup.cancel();
    lookup.cancel();
    await expectLater(lookup.resolve('https://youtu.be/abcdefghijk', 480), throwsStateError);
    expect(calls.map((c) => c.method), ['playbackLookup', 'cancelPlaybackLookup']);
    expect(calls.last.arguments, id);
    expect(PlaybackLookup().id, isNot(id));
  });
}
