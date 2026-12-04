import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The local response is intentionally truncated once, then serves only the
/// remainder of the same entity. This exercises the real queue and file saver.
void registerDownloadResumeTest() {
  testWidgets('interrupted direct download resumes the partial bytes', (
    tester,
  ) async {
    const engine = MethodChannel('vidora/engine');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const prefixLength = 128 * 1024;
    const length = 512 * 1024;
    const etag = '"journey-file-v1"';
    final payload = List<int>.generate(length, (i) => i % 251, growable: false);
    final requests = <(String?, String?)>[];
    server.listen((request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      requests.add((range, request.headers.value(HttpHeaders.ifRangeHeader)));
      final response = request.response;
      response.headers
        ..contentType = ContentType.binary
        ..set(HttpHeaders.etagHeader, etag)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (requests.length == 1) {
        response.contentLength = length;
        final socket = await response.detachSocket(writeHeaders: true);
        socket.add(payload.sublist(0, prefixLength));
        await socket.flush();
        await socket.close();
        return;
      }
      if (range != 'bytes=$prefixLength-') {
        response.statusCode = HttpStatus.badRequest;
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $prefixLength-${length - 1}/$length',
      );
      response.contentLength = length - prefixLength;
      response.add(payload.sublist(prefixLength));
      await response.close();
    });

    final download = {
      'url': 'http://127.0.0.1:${server.port}/resume.bin',
      'filename': 'journey-resume.bin',
    };
    final id = await engine.invokeMethod<String>('fileDownload', download);
    expect(await engine.invokeMethod<String>('fileDownload', download), id);
    expect(id, isNotNull);
    addTearDown(() => engine.invokeMethod<void>('discard', {'id': id}));
    var row = <String, dynamic>{};
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 35)) {
      final items = await engine.invokeListMethod<String>('snapshot') ?? [];
      row = items
          .map((value) => jsonDecode(value) as Map<String, dynamic>)
          .firstWhere((item) => item['id'] == id, orElse: () => {});
      if (row['status'] == 'done' || row['status'] == 'error') break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(requests, [(null, null), ('bytes=$prefixLength-', etag)]);
    expect(row['status'], 'done', reason: row['error'] as String?);
    expect(row['bytes'], length);
    // A confirmed published destination is reused, not copied under a new name.
    expect(await engine.invokeMethod<String>('fileDownload', download), id);
    expect(requests, hasLength(2));
  });
  testWidgets('oversized direct download is rejected before the body is read', (
    tester,
  ) async {
    const engine = MethodChannel('vidora/engine');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var connections = 0;
    final sockets = <Socket>[];
    addTearDown(() async {
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close(force: true);
    });
    server.listen((request) async {
      connections++;
      final response = request.response;
      response.headers.contentType = ContentType.binary;
      response.contentLength = 1 << 50;
      sockets.add(await response.detachSocket(writeHeaders: true));
    });
    final id = await engine.invokeMethod<String>('fileDownload', {
      'url': 'http://127.0.0.1:${server.port}/oversized.bin',
      'filename': 'journey-oversized.bin',
    });
    expect(id, isNotNull);
    addTearDown(() => engine.invokeMethod<void>('discard', {'id': id}));
    var row = <String, dynamic>{};
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 8)) {
      final items = await engine.invokeListMethod<String>('snapshot') ?? [];
      row = items
          .map((value) => jsonDecode(value) as Map<String, dynamic>)
          .firstWhere((item) => item['id'] == id, orElse: () => {});
      if (row['status'] == 'done' || row['status'] == 'error') break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(row['status'], 'error', reason: row['error'] as String?);
    expect(row['error'], contains('المساحة مش كفاية'));
    expect(connections, 1);
  });
}
