import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import 'downloads_provider.dart';

/// "٢:٠٠ ص" style clock text, independent of any locale setup.
String fmtClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'ص' : 'م'}';
}

String fmtWhen(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day).difference(today).inDays;
  final label = day == 0 ? 'النهارده' : (day == 1 ? 'بكرة' : '${t.day}/${t.month}');
  return '$label  ${fmtClock(t)}';
}

DateTime _nextAt(int hour, int minute) {
  final now = DateTime.now();
  var t = DateTime(now.year, now.month, now.day, hour, minute);
  if (!t.isAfter(now.add(const Duration(minutes: 1)))) t = t.add(const Duration(days: 1));
  return t;
}

/// Asks when a download should start. Returns null when the person closes the sheet.
Future<DateTime?> pickScheduleTime(BuildContext context) {
  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final vk = ctx.vk;
      final now = DateTime.now();
      final quick = <(String, VIcon, DateTime)>[
        ('بعد ساعة', VI.schedule_rounded, now.add(const Duration(hours: 1))),
        ('بعد 3 ساعات', VI.schedule_rounded, now.add(const Duration(hours: 3))),
        ('الليلة 2:00 ص', VI.bedtime_outlined, _nextAt(2, 0)),
        ('الفجر 5:00 ص', VI.sun_rounded, _nextAt(5, 0)),
      ];
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.lg),
          Text('يبدأ التحميل امتى؟', style: ctx.tt.titleMedium),
          const SizedBox(height: 2),
          Text('هيشتغل في الوقت ده حتى لو التطبيق مقفول', style: ctx.tt.bodySmall),
          const SizedBox(height: Sp.md),
          for (final q in quick)
            Pressable(
              onTap: () => Navigator.pop(ctx, q.$3),
              child: Container(
                margin: const EdgeInsets.only(bottom: Sp.sm),
                padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.md),
                decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Row(children: [
                  Ico(q.$2, color: vk.accent),
                  const SizedBox(width: Sp.md),
                  Expanded(child: Text(q.$1, style: ctx.tt.bodyLarge)),
                  Text(fmtWhen(q.$3), style: ctx.tt.labelMedium?.copyWith(color: vk.textSecondary)),
                ]),
              ),
            ),
          const SizedBox(height: Sp.xs),
          VkButton(
            label: 'وقت مخصص',
            icon: VI.calendar_rounded,
            mode: VkButtonMode.outline,
            onPressed: () async {
              final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))));
              if (t != null && ctx.mounted) Navigator.pop(ctx, _nextAt(t.hour, t.minute));
            },
          ),
        ]),
      );
    },
  );
}

/// Schedules the given downloads and tells the person when they will start.
Future<bool> scheduleDownloads(BuildContext context, List<String> ids) async {
  if (ids.isEmpty) return false;
  final at = await pickScheduleTime(context);
  if (at == null) return false;
  try {
    await Engine.scheduleAdd(ids, at);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('اتجدول التحميل · ${fmtWhen(at)}')));
    }
    return true;
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    return false;
  }
}

/// The list of waiting schedules, with a way to cancel each and to schedule everything that is pending.
Future<void> showScheduleManager(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ScheduleManager(),
  );
}

class _ScheduleManager extends ConsumerStatefulWidget {
  const _ScheduleManager();
  @override
  ConsumerState<_ScheduleManager> createState() => _ScheduleManagerState();
}

class _ScheduleManagerState extends ConsumerState<_ScheduleManager> {
  List<ScheduleEntry> _list = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Engine.scheduleList();
    if (mounted) setState(() => _list = l);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = ref.watch(downloadsProvider);
    final scheduled = {for (final e in _list) ...e.ids};
    final waiting = all.where((d) => d.status != DlStatus.done && !scheduled.contains(d.id)).toList();
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: Sp.lg),
        Text('جدولة التحميل', style: context.tt.titleMedium),
        const SizedBox(height: Sp.md),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            if (_list.isEmpty)
              Container(
                padding: const EdgeInsets.all(Sp.lg),
                decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Row(children: [
                  Ico(VI.schedule_rounded, color: vk.textTertiary, size: 24),
                  const SizedBox(width: Sp.md),
                  Expanded(child: Text('مفيش تحميلات مجدولة. ضيف تحميل من زر الساعة في شاشة الجودات، أو جدول اللي في الانتظار من تحت.', style: context.tt.bodySmall)),
                ]),
              ),
            for (final e in _list)
              Container(
                margin: const EdgeInsets.only(bottom: Sp.sm),
                padding: const EdgeInsetsDirectional.fromSTEB(Sp.md, Sp.sm, Sp.xs, Sp.sm),
                decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Row(children: [
                  Ico(VI.schedule_rounded, color: vk.accent),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fmtWhen(e.at), style: context.tt.titleSmall),
                      Text('${e.ids.length} تحميل', style: context.tt.bodySmall),
                    ]),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Engine.scheduleCancel(e.sid, resume: true);
                      await _load();
                    },
                    child: const Text('ابدأ دلوقتي'),
                  ),
                  IconButton(
                    tooltip: 'إلغاء الجدولة',
                    icon: Ico(VI.close_rounded, color: vk.textSecondary),
                    onPressed: () async {
                      await Engine.scheduleCancel(e.sid);
                      await _load();
                    },
                  ),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: Sp.md),
        VkButton(
          label: waiting.isEmpty ? 'مفيش تحميلات في الانتظار' : 'جدولة ${waiting.length} تحميل في الانتظار',
          icon: VI.schedule_rounded,
          onPressed: waiting.isEmpty
              ? null
              : () async {
                  final ok = await scheduleDownloads(context, [for (final d in waiting) d.id]);
                  if (ok) await _load();
                },
        ),
      ]),
    );
  }
}
