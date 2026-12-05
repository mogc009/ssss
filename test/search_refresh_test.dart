import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vidora/core/theme/vk_tokens.dart';
import 'package:vidora/features/search/search_cache.dart';
import 'package:vidora/features/search/search_screen.dart';
import 'package:vidora/features/youtube/yt_api.dart';

const _engine = MethodChannel('vidora/engine');

String _page(String title) => jsonEncode({
      'items': [
        {'id': 'abcdefghijk', 'title': title, 'thumbnail': ''},
      ],
    });

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(extensions: const [VkTokens.dark]),
    home: const Scaffold(body: SearchScreen()),
  ));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cached results are visible during refresh and survive a network failure', (tester) async {
    final cachePage = CachedSearchPage(
      youtube: const YtPage([YtVideo('abcdefghijk', 'Saved video', '', '', '', '', 0, '')], [], 'stale-token'),
    );
    SharedPreferences.setMockInitialValues({
      SearchCache.storageKey: jsonEncode({'piano lessons': cachePage}),
    });
    final response = Completer<String>();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_engine, (call) async {
      if (call.method == 'ytFeed' && call.arguments['query'] == 'Piano lessons') return response.future;
      throw PlatformException(code: 'offline');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_engine, null));

    await _open(tester);
    openSearch('Piano lessons');
    await tester.pump();
    expect(find.text('Saved video'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    response.completeError(PlatformException(code: 'offline'));
    await tester.pumpAndSettle();
    expect(find.text('Saved video'), findsOneWidget);
    expect(find.text('النتائج المحفوظة · تعذّر التحديث'), findsOneWidget);
  });

  testWidgets('a newer query cancels the old request and owns the visible results', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final old = Completer<String>();
    final cancelled = <String>[];
    String? oldId;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_engine, (call) async {
      if (call.method == 'cancelSearch') {
        cancelled.add(call.arguments as String);
        return null;
      }
      if (call.method != 'ytFeed') return null;
      final query = call.arguments['query'];
      if (query == 'old question') {
        oldId = call.arguments['searchId'] as String;
        return old.future;
      }
      if (query == 'new question' && call.arguments['kind'] == 'search') return _page('New answer');
      return jsonEncode({'items': []});
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_engine, null));

    await _open(tester);
    openSearch('old question');
    await tester.pump();
    expect(oldId, isNotNull);
    openSearch('new question');
    await tester.pumpAndSettle();
    expect(cancelled, [oldId]);
    expect(find.text('New answer'), findsOneWidget);

    old.complete(_page('Stale answer'));
    await tester.pumpAndSettle();
    expect(find.text('New answer'), findsOneWidget);
    expect(find.text('Stale answer'), findsNothing);
  });
}
