import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/player/music_player_screen.dart';

/// Lets playback helpers open screens from anywhere.
final navigatorKey = GlobalKey<NavigatorState>();

const _native = MethodChannel('vidora/engine');

/// Plays a downloaded file: video opens the full-screen player, audio opens the music player.
Future<void> playMedia({required String uri, required bool audio, List<Map<String, String>>? queue, int? start}) async {
  final args = <String, Object?>{
    'uri': uri,
    'audio': audio,
    if (queue != null) 'queue': queue,
    if (start != null) 'start': start,
  };
  if (!audio) {
    await _native.invokeMethod('play', args);
    return;
  }
  await _native.invokeMethod('playAudio', args);
  await showMusicPlayerWhenReady(uri);
}

/// Waits (briefly) until the playback service reports the item, then shows the music player.
Future<void> showMusicPlayerWhenReady(String id) async {
  for (var i = 0; i < 25; i++) {
    final s = await _native.invokeMapMethod<String, dynamic>('player', {'op': 'state'});
    if (s != null && s['active'] == true && s['uri'] == id) break;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final context = navigatorKey.currentContext;
  if (context != null && context.mounted) await openFullPlayer(context);
}
