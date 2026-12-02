import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/safety/adult_guard.dart';
import '../downloads/downloads_provider.dart';
import 'auto_download.dart';

/// Runs once shortly after the app opens: checks the watched channels, then removes any
/// auto-queued item that the full adult guard rejects (the background path only has a small filter).
Future<void> autoDownloadOnStart(ProviderContainer container) async {
  try {
    await Future<void>.delayed(const Duration(seconds: 20));
    final subs = await AutoDownloads.list();
    if (subs.isEmpty) return;
    try {
      await AutoDownloads.checkNow();
    } catch (_) {}
    final groups = {for (final s in subs) s.title};
    final notifier = container.read(downloadsProvider.notifier);
    await notifier.ready;
    final bad = container
        .read(downloadsProvider)
        .where((d) => d.status != DlStatus.done && groups.contains(d.group) && AdultGuard.isAdultResult(title: d.title, url: d.url))
        .toList();
    for (final d in bad) {
      await notifier.remove(d);
    }
  } catch (_) {}
}
