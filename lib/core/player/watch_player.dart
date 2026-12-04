import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart' show VideoPlayerValue;

class WatchPlayer extends ValueNotifier<VideoPlayerValue> {
  static const channel = MethodChannel('ibetoo/watch');
  WatchPlayer() : super(VideoPlayerValue(duration: Duration.zero));
  int? texture;
  bool firstFrame = false;
  bool _closed = false;
  Timer? _timer;
  bool _reading = false;
  bool _ready = false;

  Future<void> open(
    String url,
    Map<String, String> headers, {
    String audio = '',
    Duration? start,
    bool waitForFirstFrame = false,
    bool autoPlay = false,
    bool fastStart = false,
  }) async {
    final id = texture ?? await channel.invokeMethod<int>('create', {'fastStart': fastStart});
    if (id == null) throw StateError('تعذر إنشاء المشغّل');
    if (_closed) {
      await channel.invokeMethod<void>('dispose', {'id': id});
      throw StateError('تم إغلاق المشغّل');
    }
    texture = id;
    _timer?.cancel();
    _timer = null;
    _ready = false;
    firstFrame = false;
    await channel.invokeMethod<void>('source', {'id': id, 'url': url, 'audio': audio, 'headers': headers, 'position': start?.inMilliseconds ?? 0, 'autoPlay': autoPlay});
    await _waitUntilReady(waitForFirstFrame);
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      if (_closed || _reading) return;
      try { await _read(); } catch (e) {
        if (!_closed) value = value.copyWith(errorDescription: e.toString());
        _timer?.cancel();
      }
    });
  }

  Future<void> _waitUntilReady(bool waitForFirstFrame) async {
    final clock = Stopwatch()..start();
    while (!_closed && clock.elapsed < const Duration(seconds: 12)) {
      await _read();
      if (!_closed && _ready && (!waitForFirstFrame || firstFrame)) return;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    throw TimeoutException('فتح المشغّل');
  }

  /// Buffers near the previous player's current position while it still plays.
  Future<void> alignWith(WatchPlayer previous) async {
    final players = {'id': texture, 'previous': previous.texture};
    await channel.invokeMethod<void>('align', players);
    await _waitUntilReady(true);
  }

  /// Takes over at the current native position and preserves the previous play/pause intent.
  Future<void> takeOver(WatchPlayer previous, {bool audioOnly = false}) async {
    if (_closed || previous._closed) throw StateError('تم إغلاق المشغّل');
    await channel.invokeMethod<void>('handoff', {'id': texture, 'previous': previous.texture, 'audioOnly': audioOnly});
  }

  Future<void> _read() async {
    _reading = true;
    try {
      final s = await channel.invokeMapMethod<String, dynamic>('state', {'id': texture});
      if (_closed || s == null) return;
      _ready = s['ready'] == true;
      firstFrame = s['frame'] == true;
      value = VideoPlayerValue(duration: Duration(milliseconds: s['duration'] as int),
          position: Duration(milliseconds: s['position'] as int), isPlaying: s['playing'] == true,
          size: Size((s['width'] as int).toDouble(), (s['height'] as int).toDouble()),
          isInitialized: _ready || value.isInitialized, isBuffering: s['buffering'] == true);
    } finally { _reading = false; }
  }

  Future<void> play() => channel.invokeMethod('play', {'id': texture});
  Future<void> pause() => channel.invokeMethod('pause', {'id': texture});
  Future<void> seekTo(Duration t) => channel.invokeMethod('seek', {'id': texture, 'position': t.inMilliseconds});
  Future<void> audio(bool on) => channel.invokeMethod('audio', {'id': texture, 'enabled': on});

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    if (texture != null) unawaited(channel.invokeMethod<void>('dispose', {'id': texture}));
    super.dispose();
  }
}
