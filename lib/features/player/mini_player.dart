import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/player/player_state.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import 'music_player_screen.dart';

/// Finds the download that owns the file currently playing (for artwork and the audio/video kind).
DownloadItem? downloadForUri(List<DownloadItem> all, String uri) {
  for (final d in all) {
    if (d.path == uri) return d;
  }
  return null;
}

/// Persistent mini-player shown above the bottom navigation whenever something is loaded.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final p = ref.watch(playerProvider);
    final item = p.active ? downloadForUri(ref.watch(downloadsProvider), p.uri) : null;
    final isVideo = item == null ? true : !item.audio;
    final notifier = ref.read(playerProvider.notifier);

    return AnimatedSwitcher(
      duration: Mo.sheet,
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => SizeTransition(
        sizeFactor: anim,
        axisAlignment: -1,
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: !p.active
          ? const SizedBox(key: ValueKey('mini-off'), width: double.infinity)
          : Material(
              key: const ValueKey('mini-on'),
              color: vk.surfaceElevated,
              child: InkWell(
                onTap: () => isVideo ? notifier.openVideo(p.uri) : openFullPlayer(context),
                child: Container(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: vk.separator, width: 0.5))),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    LinearProgressIndicator(value: p.progress, minHeight: 2, backgroundColor: vk.separator, color: vk.primary),
                    SizedBox(
                      height: 60,
                      child: Row(children: [
                        const SizedBox(width: Sp.md),
                        MediaThumb(url: item?.thumbnail, width: 40, height: 40, audio: !isVideo),
                        const SizedBox(width: Sp.md),
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(item?.title ?? p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                            Text(isVideo ? 'فيديو · اضغط لفتح الشاشة' : 'قيد التشغيل', maxLines: 1, style: context.tt.bodySmall),
                          ]),
                        ),
                        IconButton(
                          tooltip: p.playing ? 'إيقاف مؤقت' : 'تشغيل',
                          icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28),
                          onPressed: notifier.toggle,
                        ),
                        IconButton(
                          tooltip: 'إغلاق',
                          icon: Icon(Icons.close_rounded, color: vk.textTertiary),
                          onPressed: notifier.stop,
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }
}
