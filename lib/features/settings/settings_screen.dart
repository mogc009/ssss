import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'download_options.dart';
import '../vault/vault_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _updating = false;
  bool _testing = false;

  static const _qualityLabels = {
    'best': 'أعلى جودة متاحة',
    '1080': '1080p',
    '720': '720p',
    '480': '480p',
    '360': '360p',
    'audio': 'صوت MP3 فقط',
  };

  Future<void> _update() async {
    setState(() => _updating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await Engine.updateEngine();
      messenger.showSnackBar(SnackBar(content: Text('محرك التحميل: ${r ?? 'محدّث'}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('تعذر تحديث المحرك: ${rawError(e)}')));
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  /// Runs a real analysis on a public video and shows the full raw result/error.
  Future<void> _test() async {
    setState(() => _testing = true);
    String report;
    try {
      await Engine.init();
      final info = await Engine.info('https://www.youtube.com/watch?v=jNQXAC9IVRw');
      report = 'المحرك شغال ✅\nالعنوان: ${info.title}\nالجودات: ${info.options.map((o) => o.label).join(', ')}';
    } catch (e) {
      report = 'فشل الفحص ❌\n${friendlyError(e)}\n\n${rawError(e)}';
    }
    if (!mounted) return;
    setState(() => _testing = false);
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('فحص المحرك'),
        content: SingleChildScrollView(child: SelectableText(report, textDirection: TextDirection.rtl)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
      ),
    );
  }

  void _pickQuality() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md, top: Sp.md),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.md),
            for (final e in _qualityLabels.entries)
              VkCell(
                title: e.value,
                trailing: ref.read(settingsProvider).quality == e.key ? Icon(Icons.check_rounded, color: vk.primary) : null,
                onTap: () {
                  ref.read(settingsProvider.notifier).setQuality(e.key);
                  Navigator.pop(ctx);
                },
              ),
          ]),
        );
      },
    );
  }

  Widget _icon(IconData i) {
    final vk = context.vk;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.md)),
      child: Icon(i, color: vk.primary, size: 20),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    Widget themeCell(String label, ThemeMode m) => VkCell(
          title: label,
          trailing: s.themeMode == m ? Icon(Icons.check_rounded, color: vk.primary) : null,
          onTap: () => n.setTheme(m),
        );

    return Column(children: [
      const PanelHeader(title: 'الإعدادات'),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
          VkGroup(header: 'المظهر', children: [
            themeCell('تلقائي (حسب الجهاز)', ThemeMode.system),
            themeCell('فاتح', ThemeMode.light),
            themeCell('داكن', ThemeMode.dark),
          ]),
          VkGroup(header: 'التحميل', children: [
            VkCell(
              leading: _icon(Icons.high_quality_rounded),
              title: 'الجودة المفضلة',
              subtitle: _qualityLabels[s.quality],
              trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
              onTap: _pickQuality,
            ),
            VkCell(
              leading: _icon(Icons.layers_rounded),
              title: 'عدد التحميلات المتزامنة',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Icon(Icons.remove_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent - 1)),
                Text('${s.maxConcurrent}', style: context.tt.titleSmall),
                IconButton(icon: const Icon(Icons.add_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent + 1)),
              ]),
            ),
            VkCell(
              leading: _icon(Icons.wifi_rounded),
              title: 'واي فاي فقط',
              subtitle: 'لا تحمّل ببيانات الموبايل',
              trailing: Switch(value: s.wifiOnly, onChanged: n.setWifiOnly),
              onTap: () => n.setWifiOnly(!s.wifiOnly),
            ),
          ]),
          const DownloadOptions(),
          VkGroup(header: 'الأمان', children: [
            VkCell(
              leading: _icon(Icons.shield_outlined),
              title: 'الخزنة الخاصة',
              subtitle: 'ملفات محمية برقم سري',
              trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen())),
            ),
          ]),
          VkGroup(header: 'محرك التحميل', children: [
            VkCell(
              leading: _icon(Icons.system_update_alt_rounded),
              title: 'تحديث المحرك (yt-dlp)',
              subtitle: 'لو موقع وقف يحمّل، حدّث المحرك',
              trailing: _updating ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
              onTap: _updating ? null : _update,
            ),
            VkCell(
              leading: _icon(Icons.bug_report_outlined),
              title: 'فحص المحرك',
              subtitle: 'يختبر التحليل ويعرض سبب أي خطأ',
              trailing: _testing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
              onTap: _testing ? null : _test,
            ),
          ]),
          VkGroup(header: 'عن التطبيق', children: [
            VkCell(
              leading: _icon(Icons.info_outline_rounded),
              title: 'ibetoo',
              subtitle: 'حمّل المحتوى المسموح لك بتحميله فقط. مسؤولية الالتزام بحقوق النشر وشروط المواقع على المستخدم.',
            ),
          ]),
        ]),
      ),
    ]);
  }
}
