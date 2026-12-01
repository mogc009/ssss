import '../../core/icons/vk_icons.dart';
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
            trailing: (cur - s).abs() < 0.01 ? Ico(VI.check_rounded, color: ctx.vk.accent) : null,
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
            leading: Ico(VI.bedtime_outlined, color: ctx.vk.accent),
            title: 'بعد $m دقيقة',
            onTap: () {
              n.sleepIn(m);
              Navigator.pop(ctx);
            },
          ),
        if (left > 0)
          VkCell(
            leading: Ico(VI.timer_off_outlined, color: ctx.vk.danger),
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
            child: i == cur ? Ico(VI.equalizer_rounded, color: vk.accent) : Text('${i + 1}', textAlign: TextAlign.center, style: ctx.tt.bodySmall),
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

  Widget _cover(String? art, double side, PlayerSnapshot p, PlayerNotifier n) {
    final vk = context.vk;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [vk.primary, const Color(0xFFB8860B)])),
      child: Ico(VI.music_note_rounded, size: 48, color: vk.onPrimary),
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
          scale: p.playing ? 1 : 0.92,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          child: Container(
            width: side,
            height: side,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 28, offset: Offset(0, 12))],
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

  /// Plain 44px tap target with a small line icon, as in the approved mock.
  Widget _btn(VIcon icon, String tip, VoidCallback? tap, {Color? color, double size = 22}) {
    final vk = context.vk;
    return SizedBox(
      width: 44,
      height: 44,
      child: IconButton(
        padding: EdgeInsets.zero,
        tooltip: tip,
        onPressed: tap,
        icon: Ico(icon, size: size, color: tap == null ? vk.textDisabled : (color ?? vk.text)),
      ),
    );
  }

  Widget _action(VIcon icon, String label, bool on, VoidCallback tap) {
    final vk = context.vk;
    return Expanded(
      child: Pressable(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Ico(icon, size: 20, color: on ? vk.accent : vk.text),
            const SizedBox(height: 4),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: on ? vk.accent : vk.textSecondary)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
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
    final byWidth = screen.width - 72;
    final byHeight = screen.height * 0.38;
    final side = (byWidth < byHeight ? byWidth : byHeight).clamp(140.0, 360.0).toDouble();
    final art = (item?.thumbnail?.isNotEmpty ?? false) ? item!.thumbnail : (p.art.isEmpty ? null : p.art);
    final title = item?.title ?? p.title;
    final subtitle = p.stream
        ? (p.artist.isEmpty ? 'استماع مباشر · صوت فقط' : '${p.artist} · صوت فقط')
        : (item?.label ?? p.artist);
    final dark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: vk.bg),
      child: Scaffold(
        backgroundColor: vk.bg,
        body: GestureDetector(
          onVerticalDragUpdate: (d) => _pull += d.delta.dy,
          onVerticalDragEnd: (d) {
            if (_pull > 110 || (d.primaryVelocity ?? 0) > 800) Navigator.of(context).maybePop();
            _pull = 0;
          },
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.xl),
              child: Column(children: [
                Row(children: [
                  _btn(VI.keyboard_arrow_down_rounded, 'تصغير', () => Navigator.pop(context), size: 24),
                  Expanded(
                    child: Column(children: [
                      Text(p.stream ? 'بث صوتي' : 'قيد التشغيل', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
                      if (p.count > 1) Text('${p.index + 1} من ${p.count}', style: context.tt.labelSmall?.copyWith(color: vk.textTertiary)),
                    ]),
                  ),
                  _btn(VI.queue_music_rounded, 'قائمة التشغيل', _queueSheet),
                ]),
                const Spacer(),
                _cover(art, side, p, n),
                const Spacer(),
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 19, fontWeight: FontWeight.w700)),
                      if (subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                        ),
                    ]),
                  ),
                  const SizedBox(width: Sp.md),
                  EqualizerBars(playing: p.playing, color: vk.accent, height: 18),
                ]),
                if (p.error.isNotEmpty)
                  TextButton.icon(
                    onPressed: n.retry,
                    icon: Ico(VI.refresh_rounded, size: 18, color: vk.accent),
                    label: Text('التشغيل اتقطع · حاول تاني', style: TextStyle(color: vk.accent)),
                  ),
                const SizedBox(height: Sp.lg),
                // Timelines read left to right in every language.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(children: [
                    SizedBox(
                      height: 22,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          activeTrackColor: vk.primary,
                          inactiveTrackColor: vk.separator,
                          thumbColor: vk.primary,
                          overlayColor: vk.primary.withAlpha(40),
                          trackShape: const RoundedRectSliderTrackShape(),
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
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
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(children: [
                        Text(_clock(value.round()), style: context.tt.labelSmall?.copyWith(fontSize: 10.5, color: vk.textSecondary)),
                        const Spacer(),
                        Text(_clock(p.dur), style: context.tt.labelSmall?.copyWith(fontSize: 10.5, color: vk.textSecondary)),
                      ]),
                    ),
                    const SizedBox(height: Sp.md),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _btn(VI.shuffle_rounded, 'عشوائي', () => n.setShuffle(!p.shuffle), size: 20, color: p.shuffle ? vk.accent : vk.textSecondary),
                      const SizedBox(width: 6),
                      _btn(VI.skip_previous_rounded, 'السابق', p.hasPrev || p.pos > 3000 ? n.prev : null, size: 22),
                      const SizedBox(width: 10),
                      Pressable(
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          n.toggle();
                        },
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(color: vk.primary, shape: BoxShape.circle),
                          child: p.buffering
                              ? Padding(padding: const EdgeInsets.all(18), child: CircularProgressIndicator(strokeWidth: 2.5, color: vk.onPrimary))
                              : AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                  child: Ico(p.playing ? VI.pause_rounded : VI.play_arrow_rounded, key: ValueKey(p.playing), size: 26, color: vk.onPrimary),
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _btn(VI.skip_next_rounded, 'التالي', p.hasNext ? n.next : null, size: 22),
                      const SizedBox(width: 6),
                      _btn(p.repeat == 1 ? VI.repeat_one_rounded : VI.repeat_rounded, 'تكرار', n.cycleRepeat, size: 20, color: p.repeat == 0 ? vk.textSecondary : vk.accent),
                    ]),
                  ]),
                ),
                const SizedBox(height: Sp.xl),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                  decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator)),
                  child: Row(children: [
                    _action(VI.bedtime_outlined, p.sleepLeft > 0 ? _clock(p.sleepLeft) : 'مؤقت النوم', p.sleepLeft > 0, _sleepSheet),
                    _action(VI.speed_rounded, p.speed == 1 ? 'السرعة' : '${p.speed}x', p.speed != 1, _speedSheet),
                    _action(VI.queue_music_rounded, 'القائمة', false, _queueSheet),
                  ]),
                ),
                const SizedBox(height: Sp.lg),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
