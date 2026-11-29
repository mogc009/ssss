import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.system) {
    _load();
  }
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getString('theme_mode');
    state = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode m) async {
    state = m;
    final p = await SharedPreferences.getInstance();
    await p.setString('theme_mode', m.name);
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) => ThemeModeNotifier());

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _updating = false;

  Future<void> _update() async {
    setState(() => _updating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await Engine.updateEngine();
      messenger.showSnackBar(SnackBar(content: Text('محرك التحميل: ${r ?? 'محدّث'}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('فشل التحديث: $e')));
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final mode = ref.watch(themeModeProvider);
    return ListView(padding: const EdgeInsets.all(Sp.lg), children: [
      Text('الإعدادات', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
      const SectionTitle('المظهر'),
      VkCard(
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('تلقائي')),
              ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
              ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
            ],
            selected: {mode},
            onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
          ),
        ),
      ),
      const SectionTitle('محرك التحميل'),
      VkCard(
        onTap: _updating ? null : _update,
        child: Row(children: [
          Icon(Icons.system_update_alt_rounded, color: vk.primary),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('تحديث محرك yt-dlp', style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text('لو موقع وقف يحمّل، حدّث المحرك', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
          if (_updating) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
      ),
      const SectionTitle('عن التطبيق'),
      VkCard(
        child: Text(
          'Vidora 0.1.0\nحمّل المحتوى المسموح لك بتحميله فقط. مسؤولية الالتزام بحقوق النشر وشروط المواقع على المستخدم.',
          style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6),
        ),
      ),
    ]);
  }
}
