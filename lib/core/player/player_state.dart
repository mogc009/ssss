import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class PlayerSnapshot {
  final bool active, playing, playWhenReady, buffering, hasNext, hasPrev, shuffle, stream, video;
  final String uri, title, art, artist, error;
  final int pos, dur, index, count, repeat, sleepLeft, videoWidth, videoHeight;
  final double speed;
  const PlayerSnapshot({
    this.active = false,
    this.playing = false,
    this.playWhenReady = false,
    this.buffering = false,
    this.hasNext = false,
    this.hasPrev = false,
    this.shuffle = false,
    this.uri = '',
    this.title = '',
    this.pos = 0,
    this.dur = 0,
    this.index = 0,
    this.count = 0,
    this.repeat = 0,
    this.sleepLeft = 0,
    this.speed = 1,
    this.stream = false,
    this.video = false,
    this.videoWidth = 0,
    this.videoHeight = 0,
    this.art = '',
    this.artist = '',
    this.error = '',
  });

  factory PlayerSnapshot.fromMap(Map m) => PlayerSnapshot(
        active: m['active'] == true,
        playing: m['playing'] == true,
        playWhenReady: (m['playWhenReady'] ?? m['playing']) == true,
        buffering: m['buffering'] == true,
        hasNext: m['hasNext'] == true,
        hasPrev: m['hasPrev'] == true,
        shuffle: m['shuffle'] == true,
        uri: (m['uri'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        pos: (m['pos'] as num?)?.toInt() ?? 0,
        dur: (m['dur'] as num?)?.toInt() ?? 0,
        index: (m['index'] as num?)?.toInt() ?? 0,
        count: (m['count'] as num?)?.toInt() ?? 0,
        repeat: (m['repeat'] as num?)?.toInt() ?? 0,
        sleepLeft: (m['sleepLeft'] as num?)?.toInt() ?? 0,
        speed: (m['speed'] as num?)?.toDouble() ?? 1,
        stream: m['stream'] == true,
        video: m['video'] == true,
        videoWidth: (m['videoWidth'] as num?)?.toInt() ?? 0,
        videoHeight: (m['videoHeight'] as num?)?.toInt() ?? 0,
        art: (m['art'] ?? '').toString(),
        artist: (m['artist'] ?? '').toString(),
        error: (m['error'] ?? '').toString(),
      );

  PlayerSnapshot withPlaying(bool v) => PlayerSnapshot(
        active: active, playing: v, playWhenReady: v, buffering: buffering, hasNext: hasNext, hasPrev: hasPrev, shuffle: shuffle,
        uri: uri, title: title, pos: pos, dur: dur, index: index, count: count, repeat: repeat, sleepLeft: sleepLeft,
        speed: speed, stream: stream, video: video, videoWidth: videoWidth, videoHeight: videoHeight,
        art: art, artist: artist, error: error,
      );

  double get progress => dur <= 0 ? 0 : (pos / dur).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object o) =>
      o is PlayerSnapshot &&
      o.active == active &&
      o.playing == playing &&
      o.playWhenReady == playWhenReady &&
      o.buffering == buffering &&
      o.hasNext == hasNext &&
      o.hasPrev == hasPrev &&
      o.shuffle == shuffle &&
      o.uri == uri &&
      o.title == title &&
      o.pos == pos &&
      o.dur == dur &&
      o.index == index &&
      o.count == count &&
      o.repeat == repeat &&
      o.sleepLeft == sleepLeft &&
      o.speed == speed &&
      o.stream == stream &&
      o.video == video &&
      o.videoWidth == videoWidth &&
      o.videoHeight == videoHeight &&
      o.art == art &&
      o.artist == artist &&
      o.error == error;

  @override
  int get hashCode => Object.hash(active, playing, uri, pos, dur, index, count, repeat, speed, shuffle, sleepLeft);
}

class QueueEntry {
  final String uri, title, artist, art;
  const QueueEntry(this.uri, this.title, {this.artist = '', this.art = ''});
}

/// Mirrors the native playback service (the one behind the notification and lock screen).
/// Polls only while the app is in the foreground, and only rebuilds widgets that watch it.
class PlayerNotifier extends StateNotifier<PlayerSnapshot> with WidgetsBindingObserver {
  PlayerNotifier() : super(const PlayerSnapshot()) {
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  static const _ch = MethodChannel('vidora/engine');
  Timer? _timer;
  bool _busy = false;

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (t) {
      // Nothing loaded: look only every 1.2 seconds.
      if (state.active || t.tick % 3 == 0) refresh();
    });
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('player', {'op': 'state'});
      if (!mounted) return;
      final next = m == null ? const PlayerSnapshot() : PlayerSnapshot.fromMap(m);
      if (next != state) state = next;
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  Future<void> _opQuick(String op) async {
    try {
      await _ch.invokeMethod('player', {'op': op});
    } catch (_) {}
    unawaited(refresh());
  }

  Future<void> _op(String op, [Map<String, Object?> args = const {}]) async {
    try {
      await _ch.invokeMethod('player', {'op': op, ...args});
    } catch (_) {}
    await refresh();
  }

  /// Flips the play/pause icon at once; the native side confirms on the next poll.
  Future<void> toggle() {
    if (state.active) state = state.withPlaying(!state.playWhenReady);
    return _opQuick('toggle');
  }
  Future<void> next() => _op('next');
  Future<void> prev() => _op('prev');
  Future<void> seek(int ms) => _op('seek', {'ms': ms});
  Future<void> skipTo(int i) => _op('skipTo', {'index': i});
  Future<void> setSpeed(double v) => _op('speed', {'value': v});
  Future<void> setShuffle(bool v) => _op('shuffle', {'value': v});
  Future<void> cycleRepeat() => _op('repeat', {'value': (state.repeat + 1) % 3}); // off -> one -> all
  Future<void> stop() => _op('stop');
  Future<void> retry() => _op('retry');
  Future<void> sleepIn(int minutes) => _op('sleep', {'minutes': minutes});

  // ---- queue editing
  Future<void> moveInQueue(int from, int to) => _op('move', {'from': from, 'to': to});
  Future<void> removeFromQueue(int index) => _op('remove', {'index': index});

  /// Removes everything except the item that is playing.
  Future<void> clearQueue() => _op('clearQueue');

  Future<List<QueueEntry>> queue() async {
    try {
      final raw = await _ch.invokeListMethod<dynamic>('player', {'op': 'queue'}) ?? const <dynamic>[];
      return raw
          .whereType<Map>()
          .map((e) => QueueEntry(e['uri'].toString(), e['title'].toString(), artist: (e['artist'] ?? '').toString(), art: (e['art'] ?? '').toString()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Opens the native video screen for the current item (already loaded, so it does not restart).
  Future<void> openVideo(String uri) => _ch.invokeMethod('play', {'uri': uri, 'audio': false, 'resumePlayer': true});

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerSnapshot>((ref) => PlayerNotifier());
