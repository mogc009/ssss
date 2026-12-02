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

// ---------------------------------------------------------------------------------------------
// Queue helpers for item menus. Items are {'uri': path, 'title': name}, the same shape as playMedia's queue.

void _toast(String message) {
  final c = navigatorKey.currentContext;
  if (c == null) return;
  ScaffoldMessenger.maybeOf(c)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
}

Future<void> _enqueue(List<Map<String, String>> items, bool next) async {
  if (items.isEmpty) return;
  try {
    await _native.invokeMethod('player', {'op': 'enqueue', 'items': items, 'next': next});
    _toast(next
        ? (items.length == 1 ? 'هيتشغل بعد الحالي' : 'هيتشغلوا ${items.length} بعد الحالي')
        : (items.length == 1 ? 'اتضاف لقائمة التشغيل' : 'اتضافوا ${items.length} لقائمة التشغيل'));
  } catch (_) {
    _toast('مقدرتش أضيف للقائمة');
  }
}

/// Adds audio files to the end of the play queue (starts playing if nothing is).
Future<void> enqueueAudio(List<Map<String, String>> items) => _enqueue(items, false);

/// Puts audio files right after the current one.
Future<void> playNext(List<Map<String, String>> items) => _enqueue(items, true);

/// "تشغيل الكل": plays a whole list of audio files, optionally in random order, and opens the player.
Future<void> playAllAudio(List<Map<String, String>> items, {bool shuffle = false}) async {
  if (items.isEmpty) return;
  var start = 0;
  if (shuffle && items.length > 1) start = DateTime.now().microsecondsSinceEpoch % items.length;
  try {
    await _native.invokeMethod('player', {'op': 'shuffle', 'value': shuffle});
  } catch (_) {}
  await playMedia(uri: items[start]['uri']!, audio: true, queue: items, start: 0);
}
