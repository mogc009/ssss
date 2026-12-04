import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/library/library_duplicates.dart';

void registerLibraryDuplicateTest() {
  testWidgets(
    'library hashes full files and ignores aliases or same-size different bytes',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp(
        'ibetoo-library-fixture',
      );
      try {
        final a = File('${dir.path}/first.mp4');
        final b = File('${dir.path}/copy.bin');
        final c = File('${dir.path}/same-size.mp4');
        final d = File('${dir.path}/different-size.mp4');
        final content = List<int>.generate(256 * 1024 + 3, (i) => i % 251);
        await a.writeAsBytes(content, flush: true);
        await b.writeAsBytes(content, flush: true);
        await c.writeAsBytes(
          [...content]..[content.length - 1] = 252,
          flush: true,
        );
        await d.writeAsBytes([1, 2, 3], flush: true);
        final scanner = LibraryDuplicateScanner();
        final scan = scanner.scan({
          a.path,
          a.uri.toString(),
          b.path,
          c.path,
          d.path,
          '${dir.path}/missing.mp4',
        });
        final result = await scan.result;
        expect(result.cancelled, isFalse);
        expect(result.groups, [
          [a.path, b.path],
        ]);
        expect(result.unreadable, 1);
        expect(await a.exists(), isTrue);
        expect(await b.exists(), isTrue);

        // The native scan accepts only local regular files, and never opens network URLs.
        const bridge = MethodChannel('vidora/engine');
        final unsupported = await bridge.invokeMapMethod<Object?, Object?>(
          'deviceMedia',
          {
            'op': 'libraryDuplicates',
            'token': 'integration-unsafe-url',
            'paths': ['https://example.invalid/remote.mp4', d.path],
          },
        );
        expect(unsupported?['unreadable'], 1);
        expect(unsupported?['groups'], isEmpty);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
