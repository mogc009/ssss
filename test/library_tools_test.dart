import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/downloads/downloads_provider.dart';
import 'package:vidora/features/library/library_duplicates.dart';
import 'package:vidora/features/library/library_filter.dart';
import 'package:vidora/features/library/library_screen.dart';

const _video = DownloadItem(
  id: 'a',
  title: 'أغنية الشِّتاء',
  url: 'https://example.com/watch?v=private-token',
  label: '٧٢٠p',
  selector: 'bv',
  audio: false,
  createdAt: 100,
  bytes: 2300,
  path: '/media/Winter_clip.mp4',
  status: DlStatus.done,
);
const _copy = DownloadItem(
  id: 'b',
  title: 'لقطة محفوظة',
  url: 'https://example.net/video',
  label: '720p',
  selector: 'bv',
  audio: false,
  createdAt: 101,
  bytes: 2300,
  path: 'content://media/external/video/media/2',
  status: DlStatus.done,
);
const _audio = DownloadItem(
  id: 'c',
  title: 'صوت البحر',
  url: 'https://example.org/audio',
  label: 'MP3 / 128',
  selector: 'ba',
  audio: true,
  createdAt: 102,
  bytes: 1800,
  path: 'content://media/external/audio/media/3',
  status: DlStatus.done,
  name: 'Sea recording',
);
const _waiting = DownloadItem(
  id: 'd',
  title: 'أغنية الشِّتاء 720',
  url: 'https://example.com/2',
  label: '720p',
  selector: 'bv',
  audio: false,
  createdAt: 103,
  path: '/tmp/winter.part',
);

void main() {
  test(
    'Arabic marks and Arabic/Persian digits normalize; terms span metadata',
    () {
      expect(normalizeLibrarySearch('  إِتّـصَال-٧۲۰P  '), 'اتصال 720p');
      const all = [_audio, _waiting, _video, _copy];
      List<DownloadItem> search(
        String query, {
        int tab = 0,
        Set<String>? paths,
      }) => filterLibraryMedia(
        all,
        tab: tab,
        order: LibraryOrder.largest,
        query: query,
        matchingPaths: paths,
      );
      expect(search('اغنية الشتا 720 example.com'), [_video]);
      expect(search('winter clip'), [_video]);
      expect(search('sea صوت', tab: 2), [_audio]);
      expect(search('secret private-token'), isEmpty);
      expect(search('', paths: {_video.path!, _copy.path!}), [_video, _copy]);
      expect(search('', tab: 2, paths: {_video.path!, _copy.path!}), isEmpty);
    },
  );

  test('an alias repeated as the same URI is not a group by itself', () {
    final response = LibraryDuplicates.fromResponse({
      'groups': [
        [_video.path, _video.path],
        [_video.path, _copy.path],
        [7],
      ],
      'unreadable': 1,
    });
    expect(response.visibleGroupNumbers({_video.path!, _copy.path!}), {
      _video.path!: 1,
      _copy.path!: 1,
    });
    expect(response.visibleGroupNumbers({_video.path!}), isEmpty);
    expect(response.unreadable, 1);
  });

  testWidgets(
    'library search, exact match filter and clear work without deleting',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final messenger = tester.binding.defaultBinaryMessenger;
      const engine = MethodChannel('vidora/engine');
      const progress = MethodChannel('vidora/progress');
      final scanned = <String>{};
      final methods = <String>[];
      messenger.setMockMethodCallHandler(progress, (_) async => null);
      messenger.setMockMethodCallHandler(engine, (call) async {
        methods.add(call.method);
        if (call.method == 'snapshot') {
          return [
            _video,
            _copy,
            _audio,
            _waiting,
          ].map((item) => jsonEncode(item.toJson())).toList();
        }
        if (call.method == 'deviceMedia' &&
            call.arguments['op'] == 'libraryDuplicates') {
          scanned.addAll((call.arguments['paths'] as List).cast<String>());
          return {
            'groups': [
              [_video.path, _copy.path],
            ],
            'unreadable': 0,
          };
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(engine, null);
        messenger.setMockMethodCallHandler(progress, null);
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(extensions: const [VkTokens.dark]),
            home: const Scaffold(body: LibraryScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(_audio.title), findsOneWidget);
      await tester.tap(find.byTooltip('بحث في المكتبة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'اغنية 720');
      await tester.pumpAndSettle();
      expect(find.text(_video.title), findsOneWidget);
      expect(find.text(_copy.title), findsNothing);
      await tester.tap(find.byTooltip('امسح البحث'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('النسخ المكررة'));
      await tester.pumpAndSettle();
      expect(scanned, {_video.path, _copy.path, _audio.path});
      expect(find.text('مجموعة مطابقة 1'), findsNWidgets(2));
      expect(find.text(_audio.title), findsNothing);
      expect(methods, isNot(contains('remove')));
      await tester.tap(find.text('النسخ المكررة'));
      await tester.pumpAndSettle();
      expect(find.text(_audio.title), findsOneWidget);
    },
  );
}
