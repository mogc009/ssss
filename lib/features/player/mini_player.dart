import 'dart:async';
import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final isVideo = item == null ? p.video : !item.audio;
    final notifier = ref.read(playerProvider.notifier);
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    final artwork = item?.thumbnail ?? (p.art.isEmpty ? null : p.art);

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
                          if (visible && isVideo && p.video && p.error.isEmpty)
                            _MiniVideoPreview(artwork: artwork, width: p.videoWidth, height: p.videoHeight)
                          else
                            MediaThumb(url: artwork, width: isVideo ? 62 : 38, height: 38, audio: !isVideo),
                          const SizedBox(width: Sp.md),
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(item?.title ?? p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelLarge),
                              Text(
                                p.error.isNotEmpty ? 'حصل خطأ في التشغيل' : p.buffering ? 'جارٍ التجهيز…' : isVideo ? 'فيديو' : p.stream ? 'بث صوتي' : 'صوت',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.tt.bodySmall?.copyWith(fontSize: 11),
                              ),
                            ]),
                          ),
                          if (p.playing && !isVideo) EqualizerBars(playing: true, color: vk.accent, bars: 3, height: 14),
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: p.error.isNotEmpty ? 'إعادة المحاولة' : p.playWhenReady ? 'إيقاف مؤقت' : 'تشغيل',
                              icon: Ico(p.error.isNotEmpty ? VI.refresh_rounded : p.playWhenReady ? VI.pause_rounded : VI.play_arrow_rounded, size: 20),
                              onPressed: p.error.isNotEmpty ? notifier.retry : notifier.toggle,
                            ),
                          ),
                          if (p.hasNext)
                            SizedBox(width: 44, height: 44, child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'التالي',
                              icon: const Ico(VI.skip_next_rounded, size: 20),
                              onPressed: notifier.next,
                            )),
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

class _MiniVideoPreview extends StatefulWidget {
  final String? artwork;
  final int width, height;
  const _MiniVideoPreview({this.artwork, required this.width, required this.height});

  @override
  State<_MiniVideoPreview> createState() => _MiniVideoPreviewState();
}

class _MiniVideoPreviewState extends State<_MiniVideoPreview> with WidgetsBindingObserver {
  static const _channel = MethodChannel('ibetoo/mini_video');
  static int _nextOwner = 0;
  final int _owner = _nextOwner++;
  int? _texture;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_attach());
  }

  Future<void> _attach() async {
    final request = ++_request;
    try {
      final texture = await _channel.invokeMethod<int>('attach', {'owner': _owner});
      if (mounted && request == _request) setState(() => _texture = texture);
    } on PlatformException {
      // The cover remains visible if this Android configuration cannot attach a surface.
    } on MissingPluginException {
      // The cover also works outside Android.
    }
  }

  void _detach() {
    _request++;
    unawaited(_channel.invokeMethod<void>('detach', {'owner': _owner}).catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_attach());
    } else if (_texture != null) {
      _detach();
      setState(() => _texture = null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texture = _texture;
    if (texture == null || widget.width <= 0 || widget.height <= 0) {
      return MediaThumb(url: widget.artwork, width: 62, height: 38);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.md),
      child: ColoredBox(
        color: Colors.black,
        child: SizedBox(width: 62, height: 38, child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(width: widget.width.toDouble(), height: widget.height.toDouble(), child: Texture(textureId: texture)),
        )),
      ),
    );
  }
}
