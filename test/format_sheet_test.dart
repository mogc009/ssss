import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vidora/core/engine/engine.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/formats/format_choice.dart';
import 'package:vidora/features/formats/format_preview.dart';
import 'package:vidora/features/formats/format_sheet.dart';
import 'package:video_player/video_player.dart';

const engine = MethodChannel('vidora/engine');
const progress = MethodChannel('vidora/progress');
const preview = Preview('https://media.example/clip.mp4', {}, false);

Map<String, Object?> source(int height) => {
  'height': height,
  'vcodec': 'h264',
  'acodec': 'aac',
  'ext': 'mp4',
  'protocol': 'https',
  'url': preview.url,
  'filesize': 12 * 1048576,
};

Widget host(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: ThemeData(extensions: const [VkTokens.dark]),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: child),
    ),
  ),
);

class TestVideoController extends VideoPlayerController {
  TestVideoController() : super.networkUrl(Uri.parse(preview.url));

  final initialized = Completer<void>();
  int played = 0;
  int disposed = 0;

  @override
  Future<void> initialize() => initialized.future;

  @override
  Future<void> play() async {
    played++;
  }

  @override
  Future<void> dispose() async {
    disposed++;
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only a known single muxed source has an exact byte count', () {
    final single = MediaInfo.fromJson({
      'formats': [source(720)],
    }, preview.url).options.first;
    expect(single.bytes, 12 * 1048576);
    expect(single.bytesExact, isTrue);
    expect(formatDownloadSize(single, null), isNot(startsWith('≈')));
    final several = MediaInfo.fromJson({
      'formats': [source(720), source(360)],
    }, preview.url).options.first;
    expect(several.bytesExact, isFalse);
    expect(formatDownloadSize(several, null), startsWith('≈'));
    const unknown = DownloadOption('360p', false, 'format', null, 360);
    expect(formatDownloadSize(unknown, null), 'الحجم غير معروف');
    expect(formatDownloadSize(unknown, 60), startsWith('≈'));
  });

  test(
    'quality recommendation honors the user and never defaults to oversized capture',
    () {
      const options = [
        DownloadOption('1080p', false, 'high', null, 1080),
        DownloadOption('720p', false, 'medium', null, 720),
        DownloadOption('m4a', true, 'audio', null, null, 'm4a'),
        DownloadOption('mp3', true, 'audio', null, null, 'mp3', 128),
      ];
      expect(
        recommendedFormatIndex(options, audio: false, preference: '480'),
        1,
      );
      expect(
        recommendedFormatIndex(options, audio: false, preference: 'best'),
        0,
      );
      expect(
        recommendedFormatIndex(options, audio: true, preference: '720'),
        2,
      );
      expect(
        recommendedFormatIndex(options, audio: true, preference: 'audio'),
        3,
      );
    },
  );

  testWidgets(
    'preview allocates lazily and closing during initialization disposes once',
    (tester) async {
      final video = TestVideoController();
      var resolved = 0, created = 0;
      await tester.pumpWidget(
        host(
          FormatPreview(
            source: () async {
              resolved++;
              return preview;
            },
            controllerFactory: (_) {
              created++;
              return video;
            },
          ),
        ),
      );
      expect(resolved, 0);
      expect(created, 0);
      await tester.tap(find.byKey(const ValueKey('format-play-preview')));
      await tester.pump();
      expect(created, 1);
      expect(video.played, 0);
      await tester.tap(find.byKey(const ValueKey('format-stop-preview')));
      await tester.pump();
      video.initialized.complete();
      await tester.pumpAndSettle();
      expect(video.played, 0);
      expect(video.disposed, 1);
      expect(find.byKey(const ValueKey('format-play-preview')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(video.disposed, 1);
    },
  );

  testWidgets('resolving preview is cancellable and bounded', (tester) async {
    final source = Completer<Preview>();
    var created = 0;
    await tester.pumpWidget(
      host(
        FormatPreview(
          source: () => source.future,
          controllerFactory: (_) {
            created++;
            return TestVideoController();
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('format-play-preview')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 13));
    expect(find.text('جرّب المعاينة تاني'), findsOneWidget);
    source.complete(preview);
    await tester.pumpAndSettle();
    expect(created, 0);
  });

  testWidgets(
    'mobile sheet starts collapsed; selected audio reaches the native queue',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final added = <Map<String, dynamic>>[];
      messenger.setMockMethodCallHandler(progress, (_) async => null);
      messenger.setMockMethodCallHandler(engine, (call) async {
        switch (call.method) {
          case 'info':
            return jsonEncode({
              'title': 'Known media',
              'duration': 60,
              'formats': [source(1080), source(720), source(360)],
            });
          case 'snapshot':
            return <String>[];
          case 'inspect':
            return <String, int>{};
          case 'insert':
            added.add(
              jsonDecode((call.arguments['rows'] as List).single as String)
                  as Map<String, dynamic>,
            );
            return 1;
          default:
            return null;
        }
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(engine, null);
        messenger.setMockMethodCallHandler(progress, null);
      });
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              return TextButton(
                onPressed: () => showFormatSheet(
                  context,
                  'https://example.com/media/sheet-test',
                ),
                child: const Text('افتح'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.text('الجودة المقترحة'), findsOneWidget);
      expect(find.text('720p'), findsOneWidget);
      expect(find.text('1080p'), findsNothing);
      expect(find.text('معاينة الفيديو'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('format-audio-mode')));
      await tester.pumpAndSettle();
      expect(find.text('تحميل الصوت'), findsOneWidget);
      await tester.ensureVisible(find.text('كل الجودات'));
      await tester.tap(find.text('كل الجودات'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('MP3 · 128K'));
      await tester.tap(find.text('MP3 · 128K'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تحميل الصوت'));
      await tester.pumpAndSettle();
      expect(added.single['audio'], isTrue);
      expect(added.single['afmt'], 'mp3');
      expect(added.single['abr'], 128);
      expect(tester.takeException(), isNull);
    },
  );
}
