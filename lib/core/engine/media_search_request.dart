import 'package:flutter/services.dart';

/// Owns native calls for a single search or result-page load.
class MediaSearchRequest {
  static const _engine = MethodChannel('vidora/engine');
  static int _next = 0;

  final String id = 'search-${DateTime.now().microsecondsSinceEpoch}-${_next++}';
  bool _cancelled = false;

  void checkActive() {
    if (_cancelled) throw StateError('Search cancelled');
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _engine.invokeMethod<void>('cancelSearch', id).ignore();
  }
}
