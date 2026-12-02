import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// Sites the person said "never" for: no save prompt there.
class PasswordNever {
  PasswordNever._();
  static const _key = 'pw_never';
  static Set<String>? _cache;

  static Future<Set<String>> _load() async {
    final c = _cache;
    if (c != null) return c;
    final p = await SharedPreferences.getInstance();
    return _cache = (p.getStringList(_key) ?? const <String>[]).toSet();
  }

  static Future<bool> contains(String host) async => (await _load()).contains(host);

  static Future<void> add(String host) async {
    final s = await _load();
    s.add(host);
    (await SharedPreferences.getInstance()).setStringList(_key, s.toList());
  }

  static Future<void> remove(String host) async {
    final s = await _load();
    s.remove(host);
    (await SharedPreferences.getInstance()).setStringList(_key, s.toList());
  }
}

enum SaveChoice { save, later, never }

/// "حفظ كلمة السر لـ host؟" - a small sheet over the page.
Future<SaveChoice?> showSavePasswordSheet(BuildContext context, {required String host, required String user, required bool update}) {
  return showModalBottomSheet<SaveChoice>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final vk = ctx.vk;
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.md),
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Center(child: Ico(VI.lock_rounded, size: 20, color: vk.accent)),
              ),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(update ? 'تحديث كلمة السر؟' : 'حفظ كلمة السر؟', style: ctx.tt.titleMedium),
                  Text(user.isEmpty ? host : '$user · $host',
                      maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: ctx.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.xs),
            Text('بتتخزن على جهازك بس، ومحدش غيرك يشوفها.', style: ctx.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            const SizedBox(height: Sp.md),
            Row(children: [
              Expanded(child: VkButton(label: 'مش دلوقتي', mode: VkButtonMode.secondary, height: 44, onPressed: () => Navigator.pop(ctx, SaveChoice.later))),
              const SizedBox(width: Sp.sm),
              Expanded(child: VkButton(label: update ? 'تحديث' : 'حفظ', icon: VI.check_rounded, height: 44, onPressed: () => Navigator.pop(ctx, SaveChoice.save))),
            ]),
            Center(
              child: TextButton(onPressed: () => Navigator.pop(ctx, SaveChoice.never), child: const Text('مش أبداً لهذا الموقع')),
            ),
          ]),
        ),
      );
    },
  );
}

/// A saved login the person can choose to fill.
class LoginChoice {
  final String user, pass;
  const LoginChoice(this.user, this.pass);
}

/// The chip above the keyboard: "تعبئة: user". Tapping it fills; the x hides it.
class FillChip extends StatelessWidget {
  final List<LoginChoice> logins;
  final void Function(LoginChoice) onFill;
  final VoidCallback onClose;
  const FillChip({super.key, required this.logins, required this.onFill, required this.onClose});

  Future<void> _tap(BuildContext context) async {
    if (logins.length == 1) {
      onFill(logins.first);
      return;
    }
    final picked = await showModalBottomSheet<LoginChoice>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(color: ctx.vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: Sp.md),
            Text('اختار الحساب', style: ctx.tt.titleMedium),
            const SizedBox(height: Sp.xs),
            for (final l in logins)
              ListTile(
                leading: Ico(VI.person_rounded, color: ctx.vk.accent),
                title: Text(l.user.isEmpty ? '(بدون اسم)' : l.user, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                onTap: () => Navigator.pop(ctx, l),
              ),
            const SizedBox(height: Sp.sm),
          ]),
        ),
      ),
    );
    if (picked != null) onFill(picked);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final first = logins.first;
    final label = logins.length > 1 ? 'تعبئة (${logins.length} حسابات)' : 'تعبئة: ${first.user.isEmpty ? 'كلمة السر المحفوظة' : first.user}';
    return Material(
      color: vk.surfaceElevated,
      elevation: 3,
      borderRadius: BorderRadius.circular(Rd.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rd.pill),
        onTap: () => _tap(context),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(Sp.md, 6, 4, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Ico(VI.lock_rounded, size: 15, color: vk.accent),
            const SizedBox(width: Sp.sm),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: context.tt.labelLarge)),
            const SizedBox(width: Sp.xs),
            InkResponse(
              onTap: onClose,
              radius: 16,
              child: Padding(padding: const EdgeInsets.all(6), child: Ico(VI.close_rounded, size: 14, color: vk.textSecondary)),
            ),
          ]),
        ),
      ),
    );
  }
}
