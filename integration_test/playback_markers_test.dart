import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/player/markers_sheet.dart';

void registerPlaybackMarkerTest() {
  testWidgets('markers survive closing and reopening the marker sheet and seek to saved time', (tester) async {
    const markerChannel = MethodChannel('vidora/engine');
    const openButton = ValueKey('open-markers');
    final uri = 'content://ibetoo.test/markers/${DateTime.now().microsecondsSinceEpoch}';
    const position = 3200;
    const label = 'بداية الشرح';
    int? seekPosition;

    Future<List<Map>?> listMarkers() => markerChannel.invokeListMethod<Map>(
        'mediaMarkers', {'op': 'list', 'uri': uri});
    addTearDown(() async {
      await markerChannel.invokeMethod<void>(
          'mediaMarkers', {'op': 'remove', 'uri': uri, 'position': position});
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        key: openButton,
        onPressed: () => showPlaybackMarkers(context, uri: uri, position: position,
          seek: (position) async { seekPosition = position; }),
        child: const Text('افتح العلامات'),
      ),
    ))));

    Future<void> openMarkers() async {
      await tester.tap(find.byKey(openButton));
      await tester.pumpAndSettle();
    }

    await openMarkers();
    expect(await listMarkers(), isEmpty);
    await tester.enterText(find.byType(TextField), label);
    await tester.tap(find.byTooltip('إضافة علامة'));
    await tester.pumpAndSettle();
    expect(find.text(label), findsOneWidget);
    expect(await listMarkers(), [
      {'position': position, 'label': label},
    ]);

    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(seekPosition, position);
    expect(find.text(label), findsNothing);

    await openMarkers();
    expect(find.text(label), findsOneWidget);
    await tester.tap(find.byTooltip('إزالة العلامة'));
    await tester.pumpAndSettle();
    expect(find.text(label), findsNothing);
    expect(await listMarkers(), isEmpty);
  });
}
