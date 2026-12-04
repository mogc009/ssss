import 'package:flutter/services.dart';

class LibraryDuplicates {
  const LibraryDuplicates(
    this.groups, {
    this.unreadable = 0,
    this.cancelled = false,
  });

  final List<List<String>> groups;
  final int unreadable;
  final bool cancelled;

  factory LibraryDuplicates.fromResponse(Map<Object?, Object?>? response) {
    if (response == null)
      throw const FormatException('Missing duplicate scan response');
    final groups = <List<String>>[];
    for (final entry in (response['groups'] as List? ?? const [])) {
      if (entry is! List) continue;
      final group = entry.whereType<String>().toSet().toList();
      if (group.length > 1) groups.add(group);
    }
    return LibraryDuplicates(
      groups,
      unreadable: (response['unreadable'] as num?)?.toInt() ?? 0,
      cancelled: response['cancelled'] == true,
    );
  }

  Map<String, int> visibleGroupNumbers(Set<String> existingPaths) {
    final visible = <String, int>{};
    for (var i = 0; i < groups.length; i++) {
      final present = groups[i].where(existingPaths.contains).toList();
      if (present.length > 1) {
        for (final path in present) {
          visible[path] = i + 1;
        }
      }
    }
    return visible;
  }
}

typedef LibraryScan = ({String token, Future<LibraryDuplicates> result});

class LibraryDuplicateScanner {
  static const _channel = MethodChannel('vidora/engine');
  static int _nextToken = 0;

  LibraryScan scan(Set<String> paths) {
    final token = 'library-${_nextToken++}';
    return (token: token, result: _scan(token, paths));
  }

  Future<LibraryDuplicates> _scan(String token, Set<String> paths) async {
    if (paths.length < 2) return const LibraryDuplicates([]);
    return LibraryDuplicates.fromResponse(
      await _channel.invokeMapMethod<Object?, Object?>('deviceMedia', {
        'op': 'libraryDuplicates',
        'token': token,
        'paths': paths.toList(),
      }),
    );
  }

  Future<void> cancel(String token) async {
    try {
      await _channel.invokeMethod<void>('deviceMedia', {
        'op': 'cancelLibraryDuplicates',
        'token': token,
      });
    } on PlatformException {
      // Leaving the screen still drops any result when the platform cannot stop the work.
    } on MissingPluginException {
      // Cancellation is advisory on a non-Android host.
    }
  }
}
