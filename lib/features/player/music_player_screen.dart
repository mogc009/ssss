import 'dart:ui' show ImageFilter;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/player/player_state.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import '../downloads/downloads_provider.dart';
import 'mini_player.dart';

bool _playerOpen = false;

/// Slides the full player up from the bottom. Only one copy can be open.
Future<void> openFullPlayer(BuildContext context) async {
  if (_playerOpen) return;
  _playerOpen = true;
  try {
    await Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: Mo.sheet,
      pageBuilder: (_, __, ___) => const MusicPlayerScreen(),
      transitionsBuilder: (_, anim, __, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)).animate(anim),
        child: child,
      ),
    ));
  } finally {
    _playerOpen = false;
  }
}

String _clock(int ms) => fmtDuration((ms / 1000).round());

const _gold = Color(0xFFFCD535);
const _ink = Color(0xFF181A20);
const _soft = Color(0xB3FFFFFF);

/// Immersive music player: blurred artwork backdrop, swipe the cover to change track,
/// swipe down to close, double tap the cover to jump 10 seconds.
class MusicPlayerScreen extends ConsumerStatefulWidget {
  const MusicPlayerScreen({super.key});
  @override
  ConsumerState<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends ConsumerState<MusicPlayerScreen> {
  double? _drag; // slider value while the user is scrubbing
  double _swipe = 0;
  double _pull = 0;
  double _tapX = 0;
  bool _wasActive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(playerProvider.notifier).refresh();
    });
  }

  Future<void> _sheet(String title, Widget Function(BuildContext) body) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.only(top: Sp.md, bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.md),
            Text(title, style: ctx.tt.titleMedium),
            const SizedBox(height: Sp.sm),
            Flexible(child: body(ctx)),
          ]),
        );
      },
    );
  }

  Future<void> _speedSheet() {
    final n = ref.read(playerProvider.notifier);
    return _sheet('سرعة التشغيل', (ctx) {
      final cur = ref.read(playerProvider).speed;
      return ListView(shrinkWrap: true, children: [
        for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
          VkCell(
            title: s == 1.0 ? 'عادي (1x)' : '${s}x',
            trailing: (cur - s).abs() < 0.01 ? Icon(Icons.check_rounded, color: ctx.vk.accent) : null,
            onTap: () {
              n.setSpeed(s);
              Navigator.pop(ctx);
            },
          ),
      ]);
    });
  }

  Future<void> _sleepSheet() {
    final n = ref.read(playerProvider.notifier);
    return _sheet('مؤقت النوم', (ctx) {
      final left = ref.read(playerProvider).sleepLeft;
      return ListView(shrinkWrap: true, children: [
        for (final m in const [10, 15, 30, 45, 60, 90])
          VkCell(
            leading: Icon(Icons.bedtime_outlined, color: ctx.vk.accent),
            title: 'بعد $m دقيقة',
            onTap: () {
              n.sleepIn(m);
              Navigator.pop(ctx);
            },
          ),
        if (left > 0)
          VkCell(
            leading: Icon(Icons.timer_off_outlined, color: ctx.vk.danger),
            title: 'إلغاء المؤقت (باقي ${_clock(left)})',
            onTap: () {
              n.sleepIn(0);
              Navigator.pop(ctx);
            },
          ),
      ]);
    });
  }

  Future<void> _queueSheet() async {
    final n = ref.read(playerProvider.notifier);
    final items = await n.queue();
    if (!mounted) return;
    await _sheet('قائمة التشغيل (${items.length})', (ctx) {
      final cur = ref.read(playerProvider).index;
      final vk = ctx.vk;
      return ListView.builder(
        shrinkWrap: true,
        itemCount: items.length,
        itemBuilder: (_, i) => VkCell(
          leading: SizedBox(
            width: 28,
            child: i == cur ? Icon(Icons.equalizer_rounded, color: vk.accent) : Text('${i + 1}', textAlign: TextAlign.center, style: ctx.tt.bodySmall),
          ),
          title: items[i].title,
          titleLines: 1,
          onTap: () {
            n.skipTo(i);
            Navigator.pop(ctx);
          },
        ),
      );
    });
  }

  Widget _backdrop(String? art) {
    return Stack(fit: StackFit.expand, children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A3524), Color(0xFF181A20), Color(0xFF0E0F13)]),
        ),
      ),
      if (art != null && art.isNotEmpty)
        // A tiny decode is enough under a heavy blur, and the boundary keeps it from repainting.
        RepaintBoundary(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: ImageFiltered(
              key: ValueKey(art),
              imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
              child: CachedNetworkImage(
                imageUrl: art,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                memCacheWidth: 120,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      const ColoredBox(color: Color(0x99000000)),
    ]);
  }

  Widget _cover(String? art, double side, PlayerSnapshot p, PlayerNotifier n) {
    final placeholder = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFCD535), Color(0xFFB8860B)]),
      ),
      child: Icon(Icons.music_note_rounded, size: side * 0.42, color: _ink),
    );
    return GestureDetector(
      onHorizontalDragUpdate: (d) => setState(() => _swipe += d.delta.dx),
      onHorizontalDragEnd: (_) {
        // Swiping towards the left brings the next track.
        if (_swipe < -70 && p.hasNext) n.next();
        if (_swipe > 70 && p.hasPrev) n.prev();
        setState(() => _swipe = 0);
      },
      onDoubleTapDown: (d) => _tapX = d.localPosition.dx,
      onDoubleTap: () {
        final forward = _tapX > side / 2;
        final target = (p.pos + (forward ? 10000 : -10000)).clamp(0, p.dur > 0 ? p.dur : 0).toInt();
        HapticFeedback.lightImpact();
        n.seek(target);
      },
      child: AnimatedContainer(
        duration: Duration(milliseconds: _swipe == 0 ? 320 : 0),
        curve: Curves.easeOutBack,
        transform: Matrix4.translationValues(_swipe * 0.6, 0, 0),
        child: AnimatedScale(
          scale: p.playing ? 1 : 0.86,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          child: Container(
            width: side,
            height: side,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 36, offset: Offset(0, 18))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: SizedBox.expand(
                  key: ValueKey(art ?? p.uri),
                  child: art == null || art.isEmpty
                      ? placeholder
                      : CachedNetworkImage(
                          imageUrl: art,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => placeholder,
                          errorWidget: (_, __, ___) => placeholder,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label, bool on, VoidCallback tap) => Pressable(
        onTap: tap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(color: on ? _gold : const Color(0x26FFFFFF), borderRadius: BorderRadius.circular(Rd.pill)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: on ? _ink : Colors.white),
            const SizedBox(width: 6),
            Text(label, style: context.tt.labelMedium?.copyWith(color: on ? _ink : Colors.white)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(playerProvider);
    final n = ref.read(playerProvider.notifier);
    final item = p.active ? ref.watch(downloadsProvider.select((l) => downloadForUri(l, p.uri))) : null;

    if (p.active) {
      _wasActive = true;
    } else if (_wasActive) {
      // Playback was closed (mini-player ✕ or sleep timer): leave this screen.
      _wasActive = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
      });
    }

    final maxMs = p.dur <= 0 ? 1.0 : p.dur.toDouble();
    final value = (_drag ?? p.pos.toDouble()).clamp(0.0, maxMs).toDouble();
    final screen = MediaQuery.of(context).size;
    final byWidth = screen.width - 64;
    final byHeight = screen.height * 0.40;
    final side = (byWidth < byHeight ? byWidth : byHeight).clamp(140.0, 400.0).toDouble();
    final art = (item?.thumbnail?.isNotEmpty ?? false) ? item!.thumbnail : (p.art.isEmpty ? null : p.art);
    final title = item?.title ?? p.title;
    final subtitle = p.stream
        ? (p.artist.isEmpty ? 'استماع مباشر · صوت فقط' : '${p.artist} · صوت فقط')
        : (item?.label ?? p.artist);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: const Color(0xFF0E0F13)),
      child: Scaffold(
        backgroundColor: _ink,
        body: GestureDetector(
          onVerticalDragUpdate: (d) => _pull += d.delta.dy,
          onVerticalDragEnd: (d) {
            if (_pull > 110 || (d.primaryVelocity ?? 0) > 800) Navigator.of(context).maybePop();
            _pull = 0;
          },
          child: Stack(fit: StackFit.expand, children: [
            _backdrop(art),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.xl),
                child: Column(children: [
                  Row(children: [
                    IconButton(
                      tooltip: 'تصغير',
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Column(children: [
                        Text(p.stream ? 'بث صوتي' : 'قيد التشغيل', style: context.tt.labelLarge?.copyWith(color: Colors.white)),
                        if (p.count > 1) Text('${p.index + 1} من ${p.count}', style: context.tt.labelSmall?.copyWith(color: _soft)),
                      ]),
                    ),
                    IconButton(tooltip: 'قائمة التشغيل', icon: const Icon(Icons.queue_music_rounded, color: Colors.white), onPressed: _queueSheet),
                  ]),
                  const Spacer(),
                  _cover(art, side, p, n),
                  const Spacer(),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(color: Colors.white, fontSize: 20)),
                        if (subtitle.isNotEmpty)
                          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(color: _soft)),
                      ]),
                    ),
                    const SizedBox(width: Sp.md),
                    EqualizerBars(playing: p.playing, color: _gold, height: 24),
                  ]),
                  if (p.error.isNotEmpty)
                    TextButton.icon(
                      onPressed: n.retry,
                      icon: const Icon(Icons.refresh_rounded, color: _gold),
                      label: const Text('التشغيل اتقطع · حاول تاني', style: TextStyle(color: _gold)),
                    ),
                  const SizedBox(height: Sp.sm),
                  // Timelines read left to right in every language.
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 5,
                          activeTrackColor: _gold,
                          inactiveTrackColor: const Color(0x40FFFFFF),
                          thumbColor: Colors.white,
                          overlayColor: _gold.withAlpha(50),
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                        ),
                        child: Slider(
                          min: 0,
                          max: maxMs,
                          value: value,
                          onChanged: p.dur <= 0 ? null : (v) => setState(() => _drag = v),
                          onChangeEnd: (v) async {
                            await n.seek(v.round());
                            if (mounted) setState(() => _drag = null);
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                        child: Row(children: [
                          Text(_clock(value.round()), style: context.tt.bodySmall?.copyWith(color: _soft)),
                          const Spacer(),
                          Text(_clock(p.dur), style: context.tt.bodySmall?.copyWith(color: _soft)),
                        ]),
                      ),
                      const SizedBox(height: Sp.md),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        IconButton(
                          tooltip: 'عشوائي',
                          icon: Icon(Icons.shuffle_rounded, color: p.shuffle ? _gold : _soft),
                          onPressed: () => n.setShuffle(!p.shuffle),
                        ),
                        IconButton(
                          iconSize: 40,
                          tooltip: 'السابق',
                          color: Colors.white,
                          disabledColor: const Color(0x55FFFFFF),
                          icon: const Icon(Icons.skip_previous_rounded),
                          onPressed: p.hasPrev || p.pos > 3000 ? n.prev : null,
                        ),
                        Pressable(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            n.toggle();
                          },
                          child: Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              color: _gold,
                              shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: _gold.withAlpha(p.playing ? 110 : 40), blurRadius: 28)],
                            ),
                            child: p.buffering
                                ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 3, color: _ink))
                                : AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                    child: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                        key: ValueKey(p.playing), size: 44, color: _ink),
                                  ),
                          ),
                        ),
                        IconButton(
                          iconSize: 40,
                          tooltip: 'التالي',
                          color: Colors.white,
                          disabledColor: const Color(0x55FFFFFF),
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: p.hasNext ? n.next : null,
                        ),
                        IconButton(
                          tooltip: 'تكرار',
                          icon: Icon(p.repeat == 1 ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: p.repeat == 0 ? _soft : _gold),
                          onPressed: n.cycleRepeat,
                        ),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: Sp.lg),
                  Wrap(alignment: WrapAlignment.center, spacing: Sp.sm, runSpacing: Sp.sm, children: [
                    _pill(Icons.speed_rounded, p.speed == 1 ? 'السرعة 1x' : 'السرعة ${p.speed}x', p.speed != 1, _speedSheet),
                    _pill(Icons.bedtime_outlined, p.sleepLeft > 0 ? 'النوم ${_clock(p.sleepLeft)}' : 'مؤقت النوم', p.sleepLeft > 0, _sleepSheet),
                  ]),
                  const SizedBox(height: Sp.lg),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
