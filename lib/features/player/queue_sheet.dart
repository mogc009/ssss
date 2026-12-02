import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/player/player_state.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
import 'player_sheet.dart';

/// The play queue: tap to jump, drag the handle to reorder, swipe or ✕ to remove, repeat and shuffle on top.
Future<void> showQueueSheet(BuildContext context) {
  return showPlayerSheet(
    context,
    title: 'قائمة التشغيل',
    body: (_) => const _QueueBody(),
  );
}

class _QueueBody extends ConsumerStatefulWidget {
  const _QueueBody();
  @override
  ConsumerState<_QueueBody> createState() => _QueueBodyState();
}

class _QueueBodyState extends ConsumerState<_QueueBody> {
  List<QueueEntry> _items = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await ref.read(playerProvider.notifier).queue();
    if (mounted) {
      setState(() {
        _items = l;
        _loaded = true;
      });
    }
  }

  String _repeatLabel(int r) => r == 1 ? 'تكرار الملف' : (r == 2 ? 'تكرار الكل' : 'بدون تكرار');

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final n = ref.read(playerProvider.notifier);
    final p = ref.watch(playerProvider);
    // The queue changed from elsewhere (add to queue, next track after a shuffle...).
    ref.listen<int>(playerProvider.select((s) => s.count), (a, b) {
      if (b != _items.length) _load();
    });
    if (!p.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).maybePop();
      });
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
        child: Row(children: [
          Expanded(child: Text('${_items.length} ملف', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary))),
          _chip(
            icon: p.repeat == 1 ? VI.repeat_one_rounded : VI.repeat_rounded,
            label: _repeatLabel(p.repeat),
            on: p.repeat != 0,
            tap: n.cycleRepeat,
          ),
          const SizedBox(width: Sp.sm),
          _chip(icon: VI.shuffle_rounded, label: 'عشوائي', on: p.shuffle, tap: () => n.setShuffle(!p.shuffle)),
          const SizedBox(width: Sp.sm),
          _chip(
            icon: VI.delete_sweep_rounded,
            label: 'مسح',
            on: false,
            tap: _items.length <= 1
                ? null
                : () async {
                    HapticFeedback.mediumImpact();
                    await n.clearQueue();
                    await _load();
                  },
          ),
        ]),
      ),
      const SizedBox(height: Sp.sm),
      Flexible(
        child: !_loaded
            ? const Padding(padding: EdgeInsets.all(Sp.xl), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            : _items.isEmpty
                ? const Padding(padding: EdgeInsets.all(Sp.xl), child: Text('القائمة فاضية'))
                : ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: _items.length,
                    onReorder: (from, to) async {
                      if (to > from) to -= 1;
                      if (from == to) return;
                      final l = [..._items];
                      final moved = l.removeAt(from);
                      l.insert(to, moved);
                      setState(() => _items = l);
                      await n.moveInQueue(from, to);
                    },
                    itemBuilder: (ctx, i) {
                      final e = _items[i];
                      final now = i == p.index;
                      return Dismissible(
                        key: ValueKey('${e.uri}#$i'),
                        direction: now ? DismissDirection.none : DismissDirection.horizontal,
                        background: Container(color: vk.danger.withOpacity(0.15)),
                        onDismissed: (_) async {
                          setState(() => _items = [..._items]..removeAt(i));
                          await n.removeFromQueue(i);
                        },
                        child: Material(
                          color: now ? vk.primaryTint : Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              n.skipTo(i);
                              Navigator.pop(context);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 6),
                              child: Row(children: [
                                _thumb(e, now, vk),
                                const SizedBox(width: Sp.md),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ctx.tt.bodyMedium?.copyWith(color: now ? vk.accent : vk.text, fontWeight: now ? FontWeight.w700 : FontWeight.w500)),
                                    if (e.artist.isNotEmpty) Text(e.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: ctx.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                                  ]),
                                ),
                                if (!now)
                                  SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: IconButton(
                                      padding: EdgeInsets.zero,
                                      tooltip: 'إزالة',
                                      icon: Ico(VI.close_rounded, size: 18, color: vk.textSecondary),
                                      onPressed: () async {
                                        setState(() => _items = [..._items]..removeAt(i));
                                        await n.removeFromQueue(i);
                                      },
                                    ),
                                  ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: SizedBox(width: 36, height: 36, child: Center(child: Ico(VI.drag_indicator_rounded, size: 20, color: vk.textTertiary))),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }

  Widget _thumb(QueueEntry e, bool now, VkTokens vk) {
    final ph = Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
      child: now ? EqualizerBars(playing: true, color: vk.accent, height: 16) : Ico(VI.music_note_rounded, size: 20, color: vk.textTertiary),
    );
    if (e.art.isEmpty || now) return ph;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.lg),
      child: CachedNetworkImage(imageUrl: e.art, width: 42, height: 42, fit: BoxFit.cover, placeholder: (_, __) => ph, errorWidget: (_, __, ___) => ph),
    );
  }

  Widget _chip({required VIcon icon, required String label, required bool on, VoidCallback? tap}) {
    final vk = context.vk;
    final color = tap == null ? vk.textDisabled : (on ? vk.accent : vk.textSecondary);
    return Pressable(
      onTap: tap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: on ? vk.primaryTint : vk.surfaceAlt, borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ico(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(label, style: context.tt.labelSmall?.copyWith(color: color)),
        ]),
      ),
    );
  }
}
