import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/player/player_state.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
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
/// Swipe it sideways to close.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final p = ref.watch(playerProvider);
    final item = p.active ? ref.watch(downloadsProvider.select((l) => downloadForUri(l, p.uri))) : null;
    final isVideo = !p.stream && (item == null ? true : !item.audio);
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
          : Dismissible(
              key: ValueKey('mini-${p.uri}'),
              // The player state removes this widget; keep it in the tree until then.
              confirmDismiss: (_) async {
                await notifier.stop();
                return false;
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Sp.sm, 0, Sp.sm, Sp.xs),
                child: Material(
                  color: vk.surfaceElevated,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(Rd.xl),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => isVideo ? notifier.openVideo(p.uri) : openFullPlayer(context),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                        height: 52,
                        child: Row(children: [
                          const SizedBox(width: Sp.sm),
                          MediaThumb(url: item?.thumbnail ?? (p.art.isEmpty ? null : p.art), width: 38, height: 38, audio: !isVideo),
                          const SizedBox(width: Sp.md),
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(item?.title ?? p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelLarge),
                              Text(
                                p.stream ? 'بث صوتي · صوت فقط' : (isVideo ? 'فيديو · اضغط لفتح الشاشة' : 'قيد التشغيل'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.tt.bodySmall?.copyWith(fontSize: 11),
                              ),
                            ]),
                          ),
                          if (p.playing) EqualizerBars(playing: true, color: vk.accent, bars: 3, height: 14),
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: p.playing ? 'إيقاف مؤقت' : 'تشغيل',
                              icon: Ico(p.playing ? VI.pause_rounded : VI.play_arrow_rounded, size: 20),
                              onPressed: notifier.toggle,
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'إغلاق',
                              icon: Ico(VI.close_rounded, size: 18, color: vk.textTertiary),
                              onPressed: notifier.stop,
                            ),
                          ),
                        ]),
                      ),
                      LinearProgressIndicator(value: p.progress, minHeight: 2, backgroundColor: vk.separator, color: vk.primary),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}
