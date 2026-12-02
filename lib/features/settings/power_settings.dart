import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

const _ch = MethodChannel('vidora/engine');

/// "٨:٣٠ م" style clock text for minutes since midnight.
String fmtMinutes(int m) {
  final h24 = (m ~/ 60) % 24;
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h:${(m % 60).toString().padLeft(2, '0')} ${h24 < 12 ? 'ص' : 'م'}';
}

String _speed(int kb) => kb == 0 ? 'بلا حد' : (kb >= 1024 ? '${(kb / 1024).toStringAsFixed(kb % 1024 == 0 ? 0 : 1)} MB/s' : '$kb KB/s');

/// Battery, charger, quiet-hours and speed-schedule rules. They are stored natively, so they work with the app closed.
class PowerSettingsScreen extends ConsumerStatefulWidget {
  const PowerSettingsScreen({super.key});
  @override
  ConsumerState<PowerSettingsScreen> createState() => _PowerSettingsScreenState();
}

class _PowerSettingsScreenState extends ConsumerState<PowerSettingsScreen> {
  Map<String, dynamic> _r = const {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('powerGet') ?? const {};
      if (mounted) setState(() { _r = m; _loaded = true; });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  bool _b(String k) => _r[k] == true;
  int _i(String k, int d) => (_r[k] as num?)?.toInt() ?? d;

  Future<void> _set(Map<String, Object> change) async {
    setState(() => _r = {..._r, ...change});
    try {
      await _ch.invokeMethod('powerSet', {'rules': change});
    } catch (_) {}
  }

  Widget _icon(VIcon i) {
    final vk = context.vk;
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: vk.accent.withOpacity(0.10), borderRadius: BorderRadius.circular(Rd.lg)),
      child: Ico(i, color: vk.accent, size: 22),
    );
  }

  Future<int?> _pickTime(int current) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: (current ~/ 60) % 24, minute: current % 60));
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Future<int?> _pickSpeed(String title, int current) {
    const options = [0, 128, 256, 512, 1024, 2048, 4096];
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md, top: Sp.md),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.md),
            Text(title, style: ctx.tt.titleMedium),
            const SizedBox(height: Sp.sm),
            for (final o in options)
              ListTile(
                title: Text(_speed(o)),
                trailing: o == current ? Ico(VI.check_rounded, color: vk.accent, size: 20) : null,
                onTap: () => Navigator.pop(ctx, o),
              ),
          ]),
        );
      },
    );
  }

  Widget _timeCell(String title, String key, int def, void Function(int) onSet) {
    final v = _i(key, def);
    return VkCell(
      leading: _icon(VI.schedule_rounded),
      title: title,
      subtitle: fmtMinutes(v),
      trailing: Ico(VI.chevron_left_rounded, color: context.vk.textSecondary, size: 18),
      onTap: () async {
        final t = await _pickTime(v);
        if (t != null) onSet(t);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final saverPct = _i('saverPct', 20);
    final wifiOnly = ref.watch(settingsProvider.select((x) => x.wifiOnly));
    return Scaffold(
      backgroundColor: vk.bg,
      appBar: AppBar(toolbarHeight: 48, title: const Text('السرعة والبطارية', style: TextStyle(fontSize: 16)), backgroundColor: vk.surface, elevation: 0),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: Sp.xl), children: [
              VkGroup(header: 'الطاقة', children: [
                VkCell(
                  leading: _icon(VI.battery_charging_full_rounded),
                  title: 'التحميل أثناء الشحن فقط',
                  subtitle: 'التحميلات تستنى لحد ما توصّل الشاحن',
                  trailing: Switch(value: _b('chargeOnly'), onChanged: (v) => _set({'chargeOnly': v})),
                  onTap: () => _set({'chargeOnly': !_b('chargeOnly')}),
                ),
                VkCell(
                  leading: _icon(VI.bolt_rounded),
                  title: 'وضع توفير البطارية',
                  subtitle: 'يوقف التحميل لو البطارية أقل من $saverPct% ومش بتشحن، ويكمّل لوحده لما تشحن',
                  trailing: Switch(value: _b('saver'), onChanged: (v) => _set({'saver': v})),
                  onTap: () => _set({'saver': !_b('saver')}),
                ),
                if (_b('saver'))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.md),
                    child: Row(children: [
                      for (final p in const [15, 20, 30, 40])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: Sp.sm),
                          child: ChoiceChip(label: Text('$p%'), selected: saverPct == p, onSelected: (_) => _set({'saverPct': p})),
                        ),
                    ]),
                  ),
              ]),
              VkGroup(header: 'الشبكة', children: [
                VkCell(
                  leading: _icon(VI.wifi_rounded),
                  title: 'واي فاي فقط',
                  subtitle: 'يوقف التحميل تلقائيًا لما تتحول لبيانات الموبايل',
                  trailing: Switch(value: wifiOnly, onChanged: ref.read(settingsProvider.notifier).setWifiOnly),
                  onTap: () => ref.read(settingsProvider.notifier).setWifiOnly(!wifiOnly),
                ),
              ]),
              VkGroup(header: 'ساعات الهدوء', children: [
                VkCell(
                  leading: _icon(VI.bedtime_outlined),
                  title: 'لا تبدأ تحميلات في وقت معين',
                  subtitle: _b('quiet') ? 'من ${fmtMinutes(_i('quietFrom', 480))} إلى ${fmtMinutes(_i('quietTo', 840))}' : 'مغلق',
                  trailing: Switch(value: _b('quiet'), onChanged: (v) => _set({'quiet': v})),
                  onTap: () => _set({'quiet': !_b('quiet')}),
                ),
                if (_b('quiet')) ...[
                  _timeCell('من الساعة', 'quietFrom', 480, (t) => _set({'quietFrom': t})),
                  _timeCell('إلى الساعة', 'quietTo', 840, (t) => _set({'quietTo': t})),
                ],
              ]),
              VkGroup(header: 'جدول السرعة', children: [
                VkCell(
                  leading: _icon(VI.speed_rounded),
                  title: 'سرعة مختلفة حسب الوقت',
                  subtitle: _b('sched')
                      ? 'من ${fmtMinutes(_i('schedFrom', 0))} إلى ${fmtMinutes(_i('schedTo', 420))}: ${_speed(_i('schedInKb', 0))} · باقي اليوم: ${_speed(_i('schedOutKb', 1024))}'
                      : 'مثلًا بالليل بلا حد وبالنهار ١ ميجا',
                  trailing: Switch(value: _b('sched'), onChanged: (v) => _set({'sched': v})),
                  onTap: () => _set({'sched': !_b('sched')}),
                ),
                if (_b('sched')) ...[
                  _timeCell('بداية الفترة السريعة', 'schedFrom', 0, (t) => _set({'schedFrom': t})),
                  _timeCell('نهاية الفترة السريعة', 'schedTo', 420, (t) => _set({'schedTo': t})),
                  VkCell(
                    leading: _icon(VI.speed_rounded),
                    title: 'السرعة داخل الفترة',
                    subtitle: _speed(_i('schedInKb', 0)),
                    trailing: Ico(VI.chevron_left_rounded, color: vk.textSecondary, size: 18),
                    onTap: () async {
                      final v = await _pickSpeed('السرعة داخل الفترة', _i('schedInKb', 0));
                      if (v != null) _set({'schedInKb': v});
                    },
                  ),
                  VkCell(
                    leading: _icon(VI.speed_rounded),
                    title: 'السرعة خارج الفترة',
                    subtitle: _speed(_i('schedOutKb', 1024)),
                    trailing: Ico(VI.chevron_left_rounded, color: vk.textSecondary, size: 18),
                    onTap: () async {
                      final v = await _pickSpeed('السرعة خارج الفترة', _i('schedOutKb', 1024));
                      if (v != null) _set({'schedOutKb': v});
                    },
                  ),
                ],
              ]),
            ]),
    );
  }
}

/// A chip for the Downloads header that appears while a rule holds the queue.
class PowerHoldChip extends StatefulWidget {
  const PowerHoldChip({super.key});
  @override
  State<PowerHoldChip> createState() => _PowerHoldChipState();
}

class _PowerHoldChipState extends State<PowerHoldChip> {
  String _why = '';
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _poll();
    _t = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final s = await _ch.invokeMethod<String>('powerStatus') ?? '';
      if (mounted && s != _why) setState(() => _why = s);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_why.isEmpty) return const SizedBox.shrink();
    final vk = context.vk;
    return Container(
      margin: const EdgeInsets.fromLTRB(Sp.md, Sp.sm, Sp.md, 0),
      padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm),
      decoration: BoxDecoration(color: vk.warning.withOpacity(0.14), borderRadius: BorderRadius.circular(Rd.lg)),
      child: Row(children: [
        Ico(VI.pause_circle_outline_rounded, color: vk.warning, size: 18),
        const SizedBox(width: Sp.sm),
        Expanded(child: Text('متوقفة: $_why', style: context.tt.labelMedium)),
      ]),
    );
  }
}
