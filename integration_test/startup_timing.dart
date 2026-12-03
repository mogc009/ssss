import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vidora/core/engine/engine.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/downloads/downloads_provider.dart';
import 'package:vidora/features/library/library_screen.dart';
import 'package:vidora/features/search/search_cache.dart';
import 'package:vidora/features/search/search_screen.dart';

void registerStartupTimingTest(IntegrationTestWidgetsFlutterBinding binding) {
  testWidgets('cached search and a populated library paint their first visible result', (tester) async {
    const engine = MethodChannel('vidora/engine');
    const progress = MethodChannel('vidora/progress');
    const query = 'timing search fixture';
    const searchTitle = 'Cached result for timing';
    const libraryTitle = 'Newest library fixture';
    const itemCount = 500;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final refresh = Completer<String?>();
    var refreshStarted = false;
    final rows = List<String>.generate(itemCount, (i) => jsonEncode(DownloadItem(
      id: 'timing-$i', title: i == 0 ? libraryTitle : 'Library fixture $i',
      url: 'local://timing-$i', path: '/tmp/library-fixture-$i.mp4',
      label: '720p', selector: 'b', audio: false, createdAt: itemCount - i,
      status: DlStatus.done, progress: 1,
    ).toJson()));
    messenger.setMockMethodCallHandler(progress, (_) async => null);
    messenger.setMockMethodCallHandler(engine, (call) async {
      if (call.method == 'ytFeed') {
        refreshStarted = true;
        return refresh.future;
      }
      if (call.method == 'snapshot') return rows;
      return null;
    });
    addTearDown(() {
      if (!refresh.isCompleted) refresh.complete('{"items":[]}');
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockMethodCallHandler(progress, null);
    });

    Widget screen(Widget body) => ProviderScope(child: MaterialApp(
      theme: ThemeData(extensions: const [VkTokens.dark]),
      home: Scaffold(body: body),
    ));

    Future<int> visibleIn(Stopwatch clock, String label) async {
      final finder = find.text(label).hitTestable();
      while (finder.evaluate().isEmpty && clock.elapsed < const Duration(seconds: 15)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(finder, findsOneWidget);
      return clock.elapsedMilliseconds;
    }

    final prefs = await SharedPreferences.getInstance();
    final originalCache = prefs.getString(SearchCache.storageKey);
    addTearDown(() async {
      if (originalCache == null) {
        await prefs.remove(SearchCache.storageKey);
      } else {
        await prefs.setString(SearchCache.storageKey, originalCache);
      }
    });
    await SearchCache(prefs).store(query, CachedSearchPage(items: [
      SearchItem(searchTitle, 'https://example.test/video', null, null, 12),
    ]));

    await tester.pumpWidget(screen(const SearchScreen()));
    await tester.pump();
    final searchClock = Stopwatch()..start();
    openSearch(query);
    final searchMs = await visibleIn(searchClock, searchTitle);
    expect(refreshStarted, isTrue);
    expect(refresh.isCompleted, isFalse);
    await tester.pumpWidget(const SizedBox());
    refresh.complete('{"items":[]}');

    final libraryClock = Stopwatch()..start();
    await tester.pumpWidget(screen(const LibraryScreen()));
    final libraryMs = await visibleIn(libraryClock, libraryTitle);
    final scope = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    await scope.read(downloadsProvider.notifier).ready;
    await tester.pumpWidget(const SizedBox());

    (binding.reportData ??= <String, dynamic>{}).addAll({
      'cached_search_result_ms': searchMs,
      'library_first_item_ms': libraryMs,
      'library_test_items': itemCount,
    });
  });
}
