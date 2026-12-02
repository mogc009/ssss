import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/intake/clipboard_offer.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'app_lock.dart';
import 'pin_sheet.dart';

Widget _badge(BuildContext context, VIcon icon) {
  final vk = context.vk;
  return Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: vk.accent.withOpacity(0.10), borderRadius: BorderRadius.circular(Rd.lg)),
    child: Ico(icon, color: vk.accent, size: 22),
  );
}

Widget _chev(BuildContext context) => Ico(VI.chevron_left_rounded, color: context.vk.textSecondary, size: 18);

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Settings: app lock (PIN / fingerprint), lock delay and "hide from screenshots".
class SecuritySettingsGroup extends StatefulWidget {
  const SecuritySettingsGroup({super.key});
  @override
  State<SecuritySettingsGroup> createState() => _SecuritySettingsGroupState();
}

class _SecuritySettingsGroupState extends State<SecuritySettingsGroup> {
  final _lock = AppLock.instance;
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    _lock.biometricAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  Future<void> _enable() async {
    final first = await showPinEntry(context, title: 'اختار رقم سري', subtitle: 'من 4 لـ 6 أرقام. هيتطلب كل ما تفتح التطبيق.');
    if (first == null || !mounted) return;
    final again = await showPinEntry(
      context,
      title: 'أكّد الرقم السري',
      subtitle: 'اكتبه تاني للتأكيد',
      minLen: first.length,
      maxLen: first.length,
      autoSubmit: true,
      validate: (p) async => p == first ? null : 'الرقمين مش متطابقين',
    );
    if (again == null || !mounted) return;
    await _lock.setPin(first, useBiometric: _bioAvailable);
    if (mounted) _say(context, 'اتفعّل قفل التطبيق');
  }

  /// Asks for the current PIN. Returns true when it was right.
  Future<bool> _askCurrent(String title) async {
    final pin = await showPinEntry(
      context,
      title: title,
      minLen: _lock.pinLength,
      maxLen: _lock.pinLength,
      autoSubmit: true,
      validate: _lock.check,
    );
    return pin != null;
  }

  Future<void> _disable() async {
    if (!await _askCurrent('اكتب الرقم السري الحالي')) return;
    await _lock.disable();
    if (mounted) _say(context, 'اتقفل قفل التطبيق');
  }

  Future<void> _change() async {
    if (!await _askCurrent('اكتب الرقم السري الحالي') || !mounted) return;
    final first = await showPinEntry(context, title: 'الرقم السري الجديد', subtitle: 'من 4 لـ 6 أرقام');
    if (first == null || !mounted) return;
    final again = await showPinEntry(
      context,
      title: 'أكّد الرقم الجديد',
      minLen: first.length,
      maxLen: first.length,
      autoSubmit: true,
      validate: (p) async => p == first ? null : 'الرقمين مش متطابقين',
    );
    if (again == null || !mounted) return;
    await _lock.setPin(first);
    if (mounted) _say(context, 'اتغيّر الرقم السري');
  }

  Future<void> _pickTimeout() async {
    final vk = context.vk;
    final r = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.lg),
          Text('اقفل التطبيق', style: ctx.tt.titleMedium),
          const SizedBox(height: Sp.sm),
          for (final e in AppLock.timeouts.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.value),
              trailing: _lock.timeoutSec == e.key ? Ico(VI.check_rounded, color: vk.accent, size: 20) : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ]),
      ),
    );
    if (r != null) await _lock.setTimeout(r);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _lock,
      builder: (context, _) {
        final on = _lock.enabled;
        return VkGroup(header: 'الأمان والخصوصية', children: [
          VkCell(
            leading: _badge(context, VI.lock_rounded),
            title: 'قفل التطبيق',
            subtitle: on ? (_lock.biometric ? 'شغّال · رقم سري وبصمة' : 'شغّال · رقم سري') : 'اطلب رقم سري أو بصمة قبل فتح التطبيق',
            trailing: Switch(value: on, onChanged: (v) => v ? _enable() : _disable()),
            onTap: () => on ? _disable() : _enable(),
          ),
          if (on && _bioAvailable)
            VkCell(
              leading: _badge(context, VI.fingerprint),
              title: 'فتح بالبصمة',
              subtitle: 'تقدر دايمًا تستخدم الرقم السري',
              trailing: Switch(value: _lock.biometric, onChanged: _lock.setBiometric),
              onTap: () => _lock.setBiometric(!_lock.biometric),
            ),
          if (on)
            VkCell(
              leading: _badge(context, VI.schedule_rounded),
              title: 'يتقفل',
              subtitle: AppLock.timeouts[_lock.timeoutSec] ?? 'بعد ${_lock.timeoutSec} ثانية',
              trailing: _chev(context),
              onTap: _pickTimeout,
            ),
          if (on)
            VkCell(
              leading: _badge(context, VI.edit_rounded),
              title: 'تغيير الرقم السري',
              trailing: _chev(context),
              onTap: _change,
            ),
          VkCell(
            leading: _badge(context, VI.shield_outlined),
            title: 'منع لقطات الشاشة',
            subtitle: 'يخفي التطبيق من لقطات الشاشة ومن شاشة التطبيقات الأخيرة',
            trailing: Switch(value: _lock.secureScreen, onChanged: _lock.setSecureScreen),
            onTap: () => _lock.setSecureScreen(!_lock.secureScreen),
          ),
        ]);
      },
    );
  }
}

/// Settings: the clipboard suggestion.
class IntakeSettingsGroup extends StatelessWidget {
  const IntakeSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final offer = ClipboardOffer.instance;
    return ListenableBuilder(
      listenable: offer,
      builder: (context, _) => VkGroup(header: 'الحافظة', children: [
        VkCell(
          leading: _badge(context, VI.content_paste_rounded),
          title: 'اقتراح تحميل الرابط المنسوخ',
          subtitle: 'لما ترجع للتطبيق وفي الحافظة رابط فيديو، يظهر شريط صغير بزر «تحميل»',
          trailing: Switch(value: offer.enabled, onChanged: offer.setEnabled),
          onTap: () => offer.setEnabled(!offer.enabled),
        ),
      ]),
    );
  }
}
