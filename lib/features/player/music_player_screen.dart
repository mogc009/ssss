import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/player/player_state.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import 'mini_player.dart';

/// Slides the full player up from the bottom (300 ms).
Future<void> openFullPlayer(BuildContext context) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    transitionDuration: Mo.sheet,
    reverseTransitionDuration: Mo.sheet,
    pageBuilder: (_, __, ___) => const MusicPlayerScreen(),
    transitionsBuilder: (_, anim, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)).animate(anim),
      child: child,
    ),
  ));
}

String _clock(int ms) => fmtDuration((ms / 1000).round());

class MusicPlayerScreen extends ConsumerStatefulWidget {
  const MusicPlayerScreen({super.key});
  @override
  ConsumerState<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends ConsumerState<MusicPlayerScreen> {
  double? _drag; // slider value while the user is scrubbing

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
        for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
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
        for (final m in const [10, 15, 30, 45, 60])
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

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final p = ref.watch(playerProvider);
    final n = ref.read(playerProvider.notifier);
    final item = p.active ? downloadForUri(ref.watch(downloadsProvider), p.uri) : null;

    if (!p.active) {
      // Playback was closed (mini-player ✕ or sleep timer): leave this screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
    }

    final maxMs = p.dur <= 0 ? 1.0 : p.dur.toDouble();
    final value = (_drag ?? p.pos.toDouble()).clamp(0.0, maxMs).toDouble();
    final side = MediaQuery.of(context).size.width - Sp.xl * 2;

    return Scaffold(
      backgroundColor: vk.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.xl),
          child: Column(children: [
            Row(children: [
              IconButton(tooltip: 'تصغير', icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30), onPressed: () => Navigator.pop(context)),
              Expanded(
                child: Center(
                  child: Text(p.count > 1 ? 'قيد التشغيل · ${p.index + 1}/${p.count}' : 'قيد التشغيل', style: context.tt.labelLarge),
                ),
              ),
              IconButton(tooltip: 'قائمة التشغيل', icon: const Icon(Icons.queue_music_rounded), onPressed: _queueSheet),
            ]),
            const Spacer(),
            ClipRRect(
              borderRadius: BorderRadius.circular(Rd.xl),
              child: SizedBox(
                width: side.clamp(200.0, 360.0).toDouble(),
                height: side.clamp(200.0, 360.0).toDouble(),
                child: MediaThumb(url: item?.thumbnail, width: double.infinity, height: double.infinity, audio: true),
              ),
            ),
            const Spacer(),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(item?.title ?? p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium),
            ),
            const SizedBox(height: Sp.sm),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: vk.primary,
                inactiveTrackColor: vk.separator,
                thumbColor: vk.primary,
                overlayColor: vk.primary.withAlpha(40),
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
            Row(children: [
              Text(_clock(value.round()), style: context.tt.bodySmall),
              const Spacer(),
              Text(_clock(p.dur), style: context.tt.bodySmall),
            ]),
            const SizedBox(height: Sp.md),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(
                tooltip: 'عشوائي',
                icon: Icon(Icons.shuffle_rounded, color: p.shuffle ? vk.accent : vk.textTertiary),
                onPressed: () => n.setShuffle(!p.shuffle),
              ),
              IconButton(iconSize: 36, tooltip: 'السابق', icon: const Icon(Icons.skip_previous_rounded), onPressed: p.hasPrev || p.pos > 3000 ? n.prev : null),
              Material(
                color: vk.primary,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: n.toggle,
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: p.buffering
                        ? Padding(padding: const EdgeInsets.all(22), child: CircularProgressIndicator(strokeWidth: 3, color: vk.onPrimary))
                        : Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 40, color: vk.onPrimary),
                  ),
                ),
              ),
              IconButton(iconSize: 36, tooltip: 'التالي', icon: const Icon(Icons.skip_next_rounded), onPressed: p.hasNext ? n.next : null),
              IconButton(
                tooltip: 'تكرار',
                icon: Icon(p.repeat == 1 ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: p.repeat == 0 ? vk.textTertiary : vk.accent),
                onPressed: n.cycleRepeat,
              ),
            ]),
            const SizedBox(height: Sp.lg),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              VkChip(label: p.speed == 1 ? 'السرعة 1x' : 'السرعة ${p.speed}x', icon: Icons.speed_rounded, selected: p.speed != 1, onTap: _speedSheet),
              const SizedBox(width: Sp.sm),
              VkChip(
                label: p.sleepLeft > 0 ? 'النوم ${_clock(p.sleepLeft)}' : 'مؤقت النوم',
                icon: Icons.bedtime_outlined,
                selected: p.sleepLeft > 0,
                onTap: _sleepSheet,
              ),
            ]),
            const SizedBox(height: Sp.lg),
          ]),
        ),
      ),
    );
  }
}
