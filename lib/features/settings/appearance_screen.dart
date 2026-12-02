import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';

/// Palette cards + light/dark/auto control, as in the approved mockup.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    Widget option(String id, String title, String desc, List<Color> cols) {
      final sel = s.palette == id;
      return Pressable(
        onTap: () => n.setPalette(id),
        child: AnimatedContainer(
          duration: Mo.toggle,
          padding: const EdgeInsets.all(Sp.lg),
          decoration: BoxDecoration(
            color: sel ? vk.primaryTint : vk.surface,
            borderRadius: BorderRadius.circular(Rd.xl),
            border: Border.all(color: sel ? vk.primary : vk.separator, width: sel ? 1.5 : 1),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(desc, style: context.tt.bodySmall),
              ]),
            ),
            for (final c in cols)
              Container(
                width: 24,
                height: 24,
                margin: const EdgeInsetsDirectional.only(start: 4),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: vk.borderStrong, width: 0.8)),
              ),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('المظهر')),
      body: ListView(padding: const EdgeInsets.all(Sp.lg), children: [
        Text('ألوان التطبيق', style: context.tt.titleMedium),
        const SizedBox(height: Sp.md),
        option('purple', 'بنفسجي (الافتراضي)', 'ألوان الهوية الجديدة واللوجو بنفسجي', const [Color(0xFF5B4BFF), Color(0xFF0D0E13), Color(0xFFEDEBFF)]),
        const SizedBox(height: Sp.md),
        option('gold', 'ذهبي', 'الأصفر الذهبي على داكن أو فاتح', const [Color(0xFFFCD535), Color(0xFF181A20), Color(0xFFFAFAFA)]),
        const SizedBox(height: Sp.xl),
        Text('وضع الإضاءة', style: context.tt.titleMedium),
        const SizedBox(height: Sp.md),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('تلقائي')),
            ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
            ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
          ],
          selected: {s.themeMode},
          onSelectionChanged: (v) => n.setTheme(v.first),
        ),
      ]),
    );
  }
}
