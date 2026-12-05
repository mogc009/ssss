import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';

class LibraryThumbnail extends StatelessWidget {
  final DownloadItem file;
  final double width, height;
  const LibraryThumbnail({super.key, required this.file, required this.width, required this.height});

  static const _channel = MethodChannel('vidora/engine');
  static final _frames = LinkedHashMap<Object, (Future<Uint8List?>, DateTime)>();
  static final _pending = <Object, Future<Uint8List?>>{};

  Future<Uint8List?> _localFrame(String path, Object key) {
    final cached = _frames.remove(key);
    if (cached != null && DateTime.now().isBefore(cached.$2)) {
      _frames[key] = cached;
      return cached.$1;
    }
    return _pending.putIfAbsent(key, () {
      late final Future<Uint8List?> request;
      request = _load(path).then((frame) {
        final expiry = DateTime.now().add(frame == null ? const Duration(seconds: 5) : const Duration(minutes: 15));
        _frames[key] = (request, expiry);
        if (_frames.length > 60) _frames.remove(_frames.keys.first);
        return frame;
      }).whenComplete(() => _pending.remove(key));
      return request;
    });
  }

  Future<Uint8List?> _load(String path) async {
    try {
      return await _channel.invokeMethod<Uint8List>('deviceMedia', {'op': 'thumb', 'video': true, 'uri': path});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = MediaThumb(url: file.thumbnail, width: width, height: height, audio: file.audio);
    final path = file.path;
    if (file.audio || path == null) return fallback;
    final key = (path, file.id, file.bytes);
    return FutureBuilder<Uint8List?>(key: ValueKey(key), future: _localFrame(path, key), builder: (_, snapshot) {
      final image = snapshot.data;
      if (image == null) return fallback;
      return ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(
        image, width: width, height: height, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback,
      ));
    });
  }
}
