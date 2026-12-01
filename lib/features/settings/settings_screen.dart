import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../vault/vault_screen.dart';
import 'download_options.dart';
import 'storage_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> with WidgetsBindingObserver {
  bool _updating = false;
  bool _testing = false;
  bool _appUpdating = false;
  Map<dynamic, dynamic> _opts = {};
  Map<String, bool> _perms = {};

  static const _qualityLabels = {
    'best': 'أعلى جودة متاحة',
    '1080': '1080p',
    '720': '720p',
    '480': '480p',
    '360': '360p',
    'audio': 'صوت MP3 فقط',
  };
  static const _rates = [0, 128, 512, 1024, 4096];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadOpts();
    _loadPerms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from a system settings page: show the new state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadPerms();
  }

  Future<void> _loadPerms() async {
    try {
      final m = await NativeOptions.channel.invokeMapMethod<String, bool>('permissions');
      if (mounted && m != null) setState(() => _perms = m);
    } catch (_) {}
  }

  Widget _permission(String key, String title, String subtitle, IconData icon) {
    final on = _perms[key] == true;
    return VkCell(
      leading: _icon(icon),
      title: title,
      subtitle: subtitle,
      trailing: on ? Icon(Icons.check_circle_rounded, color: context.vk.success) : Text('تفعيل', style: context.tt.labelLarge?.copyWith(color: context.vk.accent)),
      onTap: () => _opt('openSettings', key),
    );
  }

  Future<void> _loadOpts() async {
    try {
      final r = await NativeOptions.load();
      if (mounted) setState(() => _opts = r);
    } catch (_) {}
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _opt(String name, [Object? value]) async {
    try {
      await NativeOptions.set(name, value);
      await _loadOpts();
    } catch (e) {
      _snack(rawError(e));
    }
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final r = await Engine.updateEngine();
      _snack(friendlyUpdate(r));
    } catch (e) {
      _snack('تعذر تحديث المحرك: ${friendlyError(e)}');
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
      final info = await Engine.info('https://www.youtube.com/watch?v=jNQXAC9IVRw', refresh: true);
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

  Future<void> _updateApp() async {
    setState(() => _appUpdating = true);
    final msg = await NativeOptions.updateApp(context);
    if (mounted) setState(() => _appUpdating = false);
    if (msg != null) _snack(msg);
  }

  Future<String?> _pick(String title, Map<String, String> items, String current) {
    return showModalBottomSheet<String>(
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
            for (final e in items.entries)
              VkCell(
                title: e.value,
                trailing: current == e.key ? Icon(Icons.check_rounded, color: vk.accent) : null,
                onTap: () => Navigator.pop(ctx, e.key),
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
      child: Icon(i, color: vk.accent, size: 20),
    );
  }

  Widget _chev() => Icon(Icons.chevron_left_rounded, color: context.vk.textSecondary);
  Widget _spin() => const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));

  String _qLabel(String q) => _qualityLabels[q] ?? q;

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final rate = (_opts['rate'] as int?) ?? 0;
    final tree = _opts['tree']?.toString();
    final hasCookies = _opts['cookies'] == true;
    final connections = (_opts['connections'] as int?) ?? 8;
    final qualityMap = Map<String, String>.from(_qualityLabels);

    return Column(children: [
      PanelHeader(
        title: 'الإعدادات',
        leading: Navigator.canPop(context) ? IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context)) : null,
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
          VkGroup(header: 'التحميل', children: [
            VkCell(
              leading: _icon(Icons.high_quality_rounded),
              title: 'الجودة المفضلة',
              subtitle: _qLabel(s.quality),
              trailing: _chev(),
              onTap: () async {
                final r = await _pick('الجودة المفضلة', qualityMap, s.quality);
                if (r != null) n.setQuality(r);
              },
            ),
            VkCell(
              leading: _icon(Icons.folder_rounded),
              title: 'مجلد التحميل',
              subtitle: tree == null ? 'الموسيقى والأفلام (على أندرويد 9 اختار مجلد)' : 'مجلد مخصص',
              trailing: tree == null ? _chev() : IconButton(icon: const Icon(Icons.restore_rounded), tooltip: 'رجوع للافتراضي', onPressed: () => _opt('clearFolder')),
              onTap: () => _opt('folder'),
            ),
            VkCell(
              leading: _icon(Icons.layers_rounded),
              title: 'عدد التحميلات المتزامنة',
              subtitle: 'لحد 8 مع بعض',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Icon(Icons.remove_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent - 1)),
                Text('${s.maxConcurrent}', style: context.tt.titleSmall),
                IconButton(icon: const Icon(Icons.add_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent + 1)),
              ]),
            ),
            VkCell(
              leading: _icon(Icons.rocket_launch_rounded),
              title: 'تسريع التحميل',
              subtitle: '$connections اتصالات لكل ملف',
              trailing: _chev(),
              onTap: () async {
                final r = await _pick('اتصالات لكل ملف',
                    const {'1': '1 · نت ضعيف', '4': '4 · متوازن', '8': '8 · سريع', '16': '16 · أقصى سرعة'}, '$connections');
                if (r != null) _opt('connections', int.parse(r));
              },
            ),
            VkCell(
              leading: _icon(Icons.autorenew_rounded),
              title: 'إعادة المحاولة تلقائيًا',
              subtitle: 'لو النت قطع يكمّل لوحده',
              trailing: Switch(value: _opts['autoRetry'] != false, onChanged: (v) => _opt('autoRetry', v)),
              onTap: () => _opt('autoRetry', _opts['autoRetry'] == false),
            ),
            VkCell(
              leading: _icon(Icons.wifi_rounded),
              title: 'واي فاي فقط',
              subtitle: 'لا تحمّل ببيانات الموبايل',
              trailing: Switch(value: s.wifiOnly, onChanged: n.setWifiOnly),
              onTap: () => n.setWifiOnly(!s.wifiOnly),
            ),
            VkCell(
              leading: _icon(Icons.speed_rounded),
              title: 'حد السرعة لكل تحميل',
              subtitle: rate == 0 ? 'بلا حد' : '$rate KB/s',
              trailing: _chev(),
              onTap: () async {
                final r = await _pick('حد السرعة', {for (final r in _rates) '$r': r == 0 ? 'بلا حد' : '$r KB/s'}, '$rate');
                if (r != null) _opt('rate', int.parse(r));
              },
            ),
            VkCell(
              leading: _icon(Icons.subtitles_rounded),
              title: 'تضمين الترجمة',
              subtitle: 'العربية والإنجليزية لو متاحة',
              trailing: Switch(value: _opts['subs'] == true, onChanged: (v) => _opt('subs', v)),
              onTap: () => _opt('subs', _opts['subs'] != true),
            ),
          ]),
          VkGroup(header: 'التحميل السريع من المشاركة', children: [
            VkCell(
              leading: _icon(Icons.bolt_rounded),
              title: 'ابدأ التحميل فور المشاركة',
              subtitle: 'شارك الرابط من أي تطبيق وهيبدأ بجودتك المحفوظة، مع زر «تغيير»',
              trailing: Switch(value: s.quickShare, onChanged: n.setQuickShare),
              onTap: () => n.setQuickShare(!s.quickShare),
            ),
            if (s.quickShare) ...[
              VkCell(
                leading: _icon(Icons.wifi_rounded),
                title: 'على الواي فاي',
                subtitle: _qLabel(s.quickWifi),
                trailing: _chev(),
                onTap: () async {
                  final r = await _pick('الجودة على الواي فاي', qualityMap, s.quickWifi);
                  if (r != null) n.setQuickWifi(r);
                },
              ),
              VkCell(
                leading: _icon(Icons.signal_cellular_alt_rounded),
                title: 'على باقة الموبايل',
                subtitle: _qLabel(s.quickMobile),
                trailing: _chev(),
                onTap: () async {
                  final r = await _pick('الجودة على باقة الموبايل', qualityMap, s.quickMobile);
                  if (r != null) n.setQuickMobile(r);
                },
              ),
            ],
          ]),
          VkGroup(header: 'الحساب والجلسة', children: [
            VkCell(
              leading: _icon(Icons.cookie_outlined),
              title: 'استيراد cookies.txt',
              subtitle: hasCookies ? 'ملف الجلسة موجود' : 'للمحتوى اللي حسابك يقدر يفتحه (صيغة Netscape)',
              trailing: hasCookies ? IconButton(icon: const Icon(Icons.delete_outline_rounded), tooltip: 'حذف', onPressed: () => _opt('clearCookies')) : _chev(),
              onTap: () => _opt('cookies'),
            ),
          ]),
          VkGroup(header: 'الصلاحيات', children: [
            _permission('notifications', 'الإشعارات', 'متابعة التحميل والتحكم في التشغيل', Icons.notifications_active_rounded),
            _permission('battery', 'العمل في الخلفية', 'استثني ibetoo من توفير البطارية عشان التحميل والصوت مايقفوش', Icons.battery_charging_full_rounded),
            _permission('install', 'تثبيت التحديثات', 'مطلوبة لتحديث التطبيق من جواه', Icons.install_mobile_rounded),
          ]),
          VkGroup(header: 'المساحة', children: [
            VkCell(
              leading: _icon(Icons.cleaning_services_rounded),
              title: 'مساحة التطبيق وتنظيفها',
              subtitle: 'اعرف إيه اللي واخد مساحة واحذف المؤقت',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StorageScreen())),
            ),
          ]),
          VkGroup(header: 'الأمان', children: [
            VkCell(
              leading: _icon(Icons.shield_outlined),
              title: 'الخزنة الخاصة',
              subtitle: 'ملفات محمية برقم سري',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen())),
            ),
          ]),
          VkGroup(header: 'محرك التحميل', children: [
            VkCell(
              leading: _icon(Icons.system_update_alt_rounded),
              title: 'تحديث المحرك (yt-dlp)',
              subtitle: 'لو موقع وقف يحمّل، حدّث المحرك',
              trailing: _updating ? _spin() : null,
              onTap: _updating ? null : _update,
            ),
            VkCell(
              leading: _icon(Icons.bug_report_outlined),
              title: 'فحص المحرك',
              subtitle: 'يختبر التحليل ويعرض سبب أي خطأ',
              trailing: _testing ? _spin() : null,
              onTap: _testing ? null : _test,
            ),
          ]),
          VkGroup(header: 'المظهر', children: [
            Padding(
              padding: const EdgeInsets.all(Sp.md),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('تلقائي')),
                    ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) => n.setTheme(v.first),
                ),
              ),
            ),
          ]),
          VkGroup(header: 'عن التطبيق', children: [
            VkCell(
              leading: _icon(Icons.system_update_rounded),
              title: 'تحديث ibetoo',
              subtitle: 'من GitHub Releases',
              trailing: _appUpdating ? _spin() : null,
              onTap: _appUpdating ? null : _updateApp,
            ),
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
