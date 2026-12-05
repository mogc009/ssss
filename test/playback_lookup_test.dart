import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/core/engine/engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vidora/engine');
  const page = 'https://youtu.be/abcdefghijk';
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    PlaybackLookup.clearCache();
  });

  test('equivalent video URLs share an in-flight request and cancellation is per viewer', () async {
    final calls = <MethodCall>[];
    final response = Completer<Map<String, String>>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'playbackLookup' ? await response.future : null;
    });

    final first = PlaybackLookup();
    final second = PlaybackLookup();
    final a = first.resolve(page, 480);
    final b = second.resolve('https://www.youtube.com/shorts/abcdefghijk', 480);
    final aCancelled = expectLater(a, throwsStateError);
    first.cancel();
    response.complete({'stream': 'https://example.test/video'});
    await aCancelled;
    expect((await b).url, 'https://example.test/video');
    expect(calls.map((c) => c.method), ['playbackLookup']);
    expect((await PlaybackLookup().resolve(page, 480)).url, 'https://example.test/video');
    expect(calls, hasLength(1));
  });

  test('cancelling the last viewer targets the shared native lookup', () async {
    final calls = <MethodCall>[];
    final response = Completer<Map<String, String>>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'playbackLookup') return response.future;
      return null;
    });

    final lookup = PlaybackLookup();
    final pending = lookup.resolve(page, 480);
    final cancelled = expectLater(pending, throwsStateError);
    lookup.cancel();
    lookup.cancel();
    response.complete({'stream': 'https://example.test/video'});
    await cancelled;
    await expectLater(lookup.resolve(page, 480), throwsStateError);
    expect(calls.map((c) => c.method), ['playbackLookup', 'cancelPlaybackLookup']);
    expect(calls.last.arguments, calls.first.arguments['id']);
  });

  test('expired links are never reused and forced refresh bypasses the cache', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'stream': calls.length == 1 ? 'https://example.test/video?expire=1' : 'https://example.test/video'};
    });

    await PlaybackLookup().resolve(page, 480);
    await PlaybackLookup().resolve(page, 480);
    await PlaybackLookup().resolve(page, 480);
    await PlaybackLookup().resolve(page, 480, fallback: true);
    expect(calls, hasLength(3));
    expect(calls.last.arguments['fallback'], true);
  });
}
