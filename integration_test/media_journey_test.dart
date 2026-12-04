import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:video_player/video_player.dart';
import 'package:vidora/core/player/watch_player.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/youtube/yt_api.dart';
import 'package:vidora/features/youtube/yt_shorts_screen.dart';
import 'download_resume.dart';
import 'engine_footprint.dart';
import 'library_duplicates.dart';
import 'playback_markers_test.dart';
import 'startup_timing.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerEngineFootprintTest(binding);
  registerDownloadResumeTest();
  registerLibraryDuplicateTest();
  registerPlaybackMarkerTest();
  registerStartupTimingTest(binding);
  const engine = MethodChannel('vidora/engine');
  testWidgets('first frame, quality switch, audio mode, ten Shorts, converted audio', (tester) async {
    final dir = await Directory.systemTemp.createTemp('media-journey');
    addTearDown(() => dir.delete(recursive: true));
    Future<File> fixture(String name, String value) =>
        File('${dir.path}/$name.mp4').writeAsBytes(base64Decode(value));
    final low = await fixture('low', const String.fromEnvironment('LOW'));
    final high = await fixture('high', const String.fromEnvironment('HIGH'));
    Future<void> until(bool Function() check) async {
      final clock = Stopwatch()..start();
      while (!check() && clock.elapsed < const Duration(seconds: 20)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(check(), isTrue);
    }

    final player = WatchPlayer();
    final clock = Stopwatch()..start();
    await player.open(low.uri.toString(), {});
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Texture(textureId: player.texture!)));
    await player.play();
    await until(() => player.firstFrame);
    final firstFrameMs = clock.elapsedMilliseconds;
    (binding.reportData ??= <String, dynamic>{})['first_frame_ms'] = firstFrameMs;
    debugPrint('Media journey first frame observed in $firstFrameMs ms');
    await until(() => player.value.position > Duration.zero);
    final fixtureBytes = await low.readAsBytes();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      final response = request.response;
      final range = RegExp(r'^bytes=(\d+)-').firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
      final offset = range == null ? 0 : int.parse(range.group(1)!);
      if (offset >= fixtureBytes.length) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${fixtureBytes.length}');
      } else {
        response.headers.contentType = ContentType('video', 'mp4');
        response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        if (range != null) {
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(HttpHeaders.contentRangeHeader,
              'bytes $offset-${fixtureBytes.length - 1}/${fixtureBytes.length}');
        }
        response.contentLength = fixtureBytes.length - offset;
        response.add(fixtureBytes.sublist(offset));
      }
      await response.close();
    });
    await player.pause();
    final online = WatchPlayer();
    try {
      final onlineClock = Stopwatch()..start();
      await online.open('http://127.0.0.1:${http.port}/low.mp4', {},
          autoPlay: true, fastStart: true, waitForFirstFrame: true);
      expect(online.firstFrame, isTrue);
      await until(() => online.value.isPlaying);
      binding.reportData!['remote_fixture_first_frame_ms'] = onlineClock.elapsedMilliseconds;
    } finally {
      online.dispose();
    }
    await player.play();
    await until(() => player.value.isPlaying);
    final invalid = WatchPlayer();
    try {
      await expectLater(
        invalid.open(File('${dir.path}/missing.mp4').uri.toString(), {}, waitForFirstFrame: true),
        throwsA(isA<PlatformException>()),
      );
      expect(player.value.isPlaying, isTrue);
    } finally {
      invalid.dispose();
    }

    final next = WatchPlayer();
    final pos = player.value.position;
    await next.open(high.uri.toString(), {}, start: pos, waitForFirstFrame: true);
    expect(player.value.isPlaying, isTrue);
    expect(next.firstFrame, isTrue);
    expect(next.value.isPlaying, isFalse);
    await next.alignWith(player);
    await next.takeOver(player);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Texture(textureId: next.texture!)));
    await until(() => next.value.isPlaying && !player.value.isPlaying && next.value.size.height == 180 && next.value.position >= pos);
    player.dispose();
    await next.audio(true);
    final start = next.value.position;
    await until(() => next.value.position > start);
    await next.audio(false);
    next.dispose();

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(engine, (call) async {
      if (call.method == 'playbackLookup') return {'stream': low.uri.toString()};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(engine, null));
    final items = List.generate(13, (i) => YtVideo('video${i.toString().padLeft(6, '0')}', 'Short $i', 'Channel', '', '', '', 4, 'https://example.invalid/cover', isShort: true));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(extensions: const [VkTokens.dark]),
        home: YtShortsScreen(initial: items)));
    for (var i = 0; i < 10; i++) {
      if (i > 0) {
        await tester.fling(find.byType(PageView), const Offset(0,-450), 1400);
        await tester.pump(const Duration(milliseconds: 600));
      }
      await until(() => find.text('Short $i').hitTestable().evaluate().isNotEmpty &&
          tester.widgetList<VideoPlayer>(find.byType(VideoPlayer)).any((w) => w.controller.value.isPlaying));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
    messenger.setMockMethodCallHandler(engine, null);
    final out = await engine.invokeMapMethod<String,dynamic>('mediaConvert', {
      'op':'start','job':'journey','uri':low.path,'mode':'audio','fmt':'m4a','name':'journey-audio','durationMs':4000,
    });
    final audio = WatchPlayer();
    await audio.open(out!['path'] as String, {});
    await audio.play();
    await until(() => audio.value.position.inMilliseconds > 100);
    audio.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
