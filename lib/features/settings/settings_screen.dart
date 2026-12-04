import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'engine_check_sheet.dart';
import '../../core/player/watch_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../browser/adblock/ad_block.dart';
import 'appearance_screen.dart';
import '../../core/widgets/components.dart';
import '../vault/vault_screen.dart';
import 'download_options.dart';
import '../update/update_service.dart';
import 'passwords_screen.dart';
import 'power_settings.dart';
import 'storage_screen.dart';
import '../security/security_settings.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> with WidgetsBindingObserver {
  bool _updating = false;
  String? _engineVersion;
  bool _testing = false;
  Map<String,int> _watch = {};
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
    _refreshEngine();
    AdBlock.init().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _setAdBlock(bool v) async {
    await AdBlock.setMaster(v);
    await ref.read(settingsProvider.notifier).setAdBlock(v);
    if (mounted) setState(() {});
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

  Widget _permission(String key, String title, String subtitle, VIcon icon) {
    final on = _perms[key] == true;
    return VkCell(
      leading: _icon(icon),
      title: title,
      subtitle: subtitle,
      trailing: on ? Ico(VI.check_circle_rounded, color: context.vk.success) : Text('تفعيل', style: context.tt.labelLarge?.copyWith(color: context.vk.accent)),
      onTap: () => _opt('openSettings', key),
    );
  }

  Future<void> _loadOpts() async {
    try {
      final r = await NativeOptions.load();
      final watch = await WatchPlayer.channel.invokeMapMethod<String,int>('preferences');
      if (mounted) _watch = watch ?? {};
      if (mounted) setState(() => _opts = r);
    } catch (_) {}
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _opt(String name, [Object? value]) async {
    try {
      await NativeOptions.set(name, value);
      if (name == 'clearCookies' || name == 'cookies') PlaybackLookup.clearCache();
      await _loadOpts();
    } catch (e) {
      _snack(rawError(e));
    }
  }

  Future<void> _refreshEngine() async {
    try {
      final engine = await Engine.engineStatus();
      if (mounted) setState(() => _engineVersion = engine['version'] as String?);
    } catch (_) {}
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final r = await Engine.updateEngine();
      _snack(friendlyUpdate(r));
      await _refreshEngine();
    } catch (e) {
      _snack(engineUpdateError(e));
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    await showEngineCheck(context);
    if (mounted) setState(() => _testing = false);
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
                trailing: current == e.key ? Ico(VI.check_rounded, color: vk.accent) : null,
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ]),
        );
      },
    );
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

  Widget _chev() => Ico(VI.chevron_left_rounded, color: context.vk.textSecondary, size: 18);
  Widget _spin() => const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));

  String _qLabel(String q) => _qualityLabels[q] ?? q;

  /// Explicit, never automatic: the browser keeps its sign-ins between launches until the person asks.
  Future<void> _clearBrowsingData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح بيانات التصفح؟'),
        content: const Text('هيتمسح الكاش وبيانات المواقع وتسجيل الدخول (الكوكيز) من المتصفح، فهتتسجل خروج من المواقع ومن Google هناك. كلمات المرور المحفوظة والإشارات مش هتتأثر.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await WebViewCookieManager().clearCookies();
      final c = WebViewController();
      await c.clearCache();
      await c.clearLocalStorage();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتمسحت بيانات التصفح ✅')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر المسح: ${rawError(e)}')));
    }
  }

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
        leading: Navigator.canPop(context) ? IconButton(icon: const Ico(VI.arrow_back_rounded), onPressed: () => Navigator.pop(context)) : null,
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
          VkGroup(header: 'جودة المشاهدة', children: [
            for (final network in ['wifi', 'mobile'])
              VkCell(leading: _icon(network == 'wifi' ? VI.wifi_rounded : VI.signal_cellular_alt_rounded),
                title: network == 'wifi' ? 'على الواي فاي' : 'على الباقة',
                subtitle: (_watch[network] ?? 0) == 0 ? 'تلقائي' : '${_watch[network]}p',
                trailing: _chev(), onTap: () async {
                  final choice = await _pick('جودة المشاهدة', {'0': 'تلقائي', for (final h in [144,240,360,480,720,1080,1440,2160]) '$h': '${h}p'}, '${_watch[network] ?? 0}');
                  if (choice == null) return;
                  final height = int.parse(choice);
                  await WatchPlayer.channel.invokeMethod<void>('save', {'network': network, 'height': height});
                  if (mounted) setState(() => _watch[network] = height);
                }),
            VkCell(
              leading: _icon(VI.data_saver_on_rounded),
              title: 'توفير الباقة في Shorts',
              subtitle: 'تجهيز صورة المقطع التالي على الباقة',
              trailing: Switch(value: s.shortsDataSaver, onChanged: n.setShortsDataSaver),
              onTap: () => n.setShortsDataSaver(!s.shortsDataSaver),
            ),
          ]),
          VkGroup(header: 'التحميل', children: [
            VkCell(
              leading: _icon(VI.high_quality_rounded),
              title: 'الجودة المفضلة',
              subtitle: _qLabel(s.quality),
              trailing: _chev(),
              onTap: () async {
                final r = await _pick('الجودة المفضلة', qualityMap, s.quality);
                if (r != null) n.setQuality(r);
              },
            ),
            VkCell(
              leading: _icon(VI.folder_rounded),
              title: 'مجلد التحميل',
              subtitle: tree == null ? 'الموسيقى والأفلام (على أندرويد 9 اختار مجلد)' : 'مجلد مخصص',
              trailing: tree == null ? _chev() : IconButton(icon: const Ico(VI.restore_rounded), tooltip: 'رجوع للافتراضي', onPressed: () => _opt('clearFolder')),
              onTap: () => _opt('folder'),
            ),
            VkCell(
              leading: _icon(VI.layers_rounded),
              title: 'عدد التحميلات المتزامنة',
              subtitle: 'لحد 8 مع بعض',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Ico(VI.remove_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent - 1)),
                Text('${s.maxConcurrent}', style: context.tt.titleSmall),
                IconButton(icon: const Ico(VI.add_circle_outline_rounded), onPressed: () => n.setMaxConcurrent(s.maxConcurrent + 1)),
              ]),
            ),
            VkCell(
              leading: _icon(VI.rocket_launch_rounded),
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
              leading: _icon(VI.autorenew_rounded),
              title: 'إعادة المحاولة تلقائيًا',
              subtitle: 'لو النت قطع يكمّل لوحده',
              trailing: Switch(value: _opts['autoRetry'] != false, onChanged: (v) => _opt('autoRetry', v)),
              onTap: () => _opt('autoRetry', _opts['autoRetry'] == false),
            ),
            VkCell(
              leading: _icon(VI.wifi_rounded),
              title: 'واي فاي فقط',
              subtitle: 'لا تحمّل ببيانات الموبايل',
              trailing: Switch(value: s.wifiOnly, onChanged: n.setWifiOnly),
              onTap: () => n.setWifiOnly(!s.wifiOnly),
            ),
            VkCell(
              leading: _icon(VI.battery_charging_full_rounded),
              title: 'السرعة والبطارية',
              subtitle: 'الشحن، توفير البطارية، ساعات الهدوء، جدول السرعة',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PowerSettingsScreen())),
            ),
            VkCell(
              leading: _icon(VI.speed_rounded),
              title: 'حد السرعة لكل تحميل',
              subtitle: rate == 0 ? 'بلا حد' : '$rate KB/s',
              trailing: _chev(),
              onTap: () async {
                final r = await _pick('حد السرعة', {for (final r in _rates) '$r': r == 0 ? 'بلا حد' : '$r KB/s'}, '$rate');
                if (r != null) _opt('rate', int.parse(r));
              },
            ),
            VkCell(
              leading: _icon(VI.subtitles_rounded),
              title: 'تضمين الترجمة',
              subtitle: 'العربية والإنجليزية لو متاحة',
              trailing: Switch(value: _opts['subs'] == true, onChanged: (v) => _opt('subs', v)),
              onTap: () => _opt('subs', _opts['subs'] != true),
            ),
          ]),
          VkGroup(header: 'المتصفح', children: [
            VkCell(
              leading: _icon(VI.shield_outlined),
              title: 'حظر الإعلانات والتتبع',
              subtitle: 'نوافذ منبثقة وإعادة توجيه وبانرات في مواقع الفيديو والتحميل',
              trailing: Switch(value: AdBlock.master, onChanged: _setAdBlock),
              onTap: () => _setAdBlock(!AdBlock.master),
            ),
          ]),
          VkGroup(header: 'التحميل السريع من المشاركة', children: [
            VkCell(
              leading: _icon(VI.bolt_rounded),
              title: 'ابدأ التحميل فور المشاركة',
              subtitle: 'شارك الرابط من أي تطبيق وهيبدأ بجودتك المحفوظة، مع زر «تغيير»',
              trailing: Switch(value: s.quickShare, onChanged: n.setQuickShare),
              onTap: () => n.setQuickShare(!s.quickShare),
            ),
            if (s.quickShare) ...[
              VkCell(
                leading: _icon(VI.wifi_rounded),
                title: 'على الواي فاي',
                subtitle: _qLabel(s.quickWifi),
                trailing: _chev(),
                onTap: () async {
                  final r = await _pick('الجودة على الواي فاي', qualityMap, s.quickWifi);
                  if (r != null) n.setQuickWifi(r);
                },
              ),
              VkCell(
                leading: _icon(VI.signal_cellular_alt_rounded),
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
              leading: _icon(VI.cookie_outlined),
              title: 'استيراد cookies.txt',
              subtitle: hasCookies ? 'ملف الجلسة موجود' : 'للمحتوى اللي حسابك يقدر يفتحه (صيغة Netscape)',
              trailing: hasCookies ? IconButton(icon: const Ico(VI.delete_outline_rounded), tooltip: 'حذف', onPressed: () => _opt('clearCookies')) : _chev(),
              onTap: () => _opt('cookies'),
            ),
            VkCell(
              leading: _icon(VI.lock_rounded),
              title: 'كلمات المرور المحفوظة',
              subtitle: 'حسابات المواقع اللي حفظتها من المتصفح',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PasswordsScreen())),
            ),
            VkCell(
              leading: _icon(VI.cleaning_services_rounded),
              title: 'مسح بيانات التصفح',
              subtitle: 'الكاش وتسجيل الدخول في المواقع (كوكيز)',
              trailing: _chev(),
              onTap: _clearBrowsingData,
            ),
          ]),
          VkGroup(header: 'الصلاحيات', children: [
            _permission('notifications', 'الإشعارات', 'متابعة التحميل والتحكم في التشغيل', VI.notifications_active_rounded),
            _permission('battery', 'العمل في الخلفية', 'استثني ibetoo من توفير البطارية عشان التحميل والصوت مايقفوش', VI.battery_charging_full_rounded),
            _permission('install', 'تثبيت التحديثات', 'مطلوبة لتحديث التطبيق من جواه', VI.install_mobile_rounded),
          ]),
          VkGroup(header: 'المساحة', children: [
            VkCell(
              leading: _icon(VI.cleaning_services_rounded),
              title: 'مساحة التطبيق وتنظيفها',
              subtitle: 'اعرف إيه اللي واخد مساحة واحذف المؤقت',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StorageScreen())),
            ),
          ]),
          const SecuritySettingsGroup(),
          const IntakeSettingsGroup(),
          VkGroup(header: 'الأمان', children: [
            VkCell(
              leading: _icon(VI.shield_outlined),
              title: 'الخزنة الخاصة',
              subtitle: 'ملفات محمية برقم سري',
              trailing: _chev(),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen())),
            ),
          ]),
          VkGroup(header: 'محرك التحميل', children: [
            VkCell(
              leading: _icon(VI.system_update_alt_rounded),
              title: 'تحديث المحرك',
              subtitle: _updating
                  ? 'بنجهّز ونختبر الإصدار قبل تفعيله…'
                  : (_engineVersion == null ? 'التحديث بيتجرب قبل تفعيله' : 'الإصدار الحالي: $_engineVersion'),
              trailing: _updating ? _spin() : null,
              onTap: _updating ? null : _update,
            ),
            VkCell(
              leading: _icon(VI.bug_report_outlined),
              title: 'فحص المحرك',
              subtitle: 'اختبار سريع يطمّنك إن كل حاجة شغالة',
              trailing: _testing ? _spin() : null,
              onTap: _testing ? null : _test,
            ),
          ]),
          VkGroup(header: 'المظهر', children: [
            VkCell(
              leading: _icon(VI.palette_rounded),
              title: 'المظهر والألوان',
              subtitle: s.palette == 'purple' ? 'بنفسجي' : 'ألوان ibetoo',
              trailing: const Ico(VI.chevron_left_rounded, size: 18),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AppearanceScreen())),
            ),
          ]),
          VkGroup(header: 'عن التطبيق', children: [
            ValueListenableBuilder<UpdateInfo?>(
              valueListenable: UpdateService.available,
              builder: (context, up, _) => VkCell(
                leading: _icon(VI.system_update_rounded),
                title: 'تحديث ibetoo',
                subtitle: up == null ? 'التحقق من أحدث إصدار' : 'إصدار جديد ${up.tag} جاهز للتنزيل',
                trailing: _appUpdating
                    ? _spin()
                    : (up == null
                        ? null
                        : Container(width: 10, height: 10, decoration: BoxDecoration(color: context.vk.primary, shape: BoxShape.circle))),
                onTap: _appUpdating ? null : _updateApp,
              ),
            ),
            VkCell(
              leading: _icon(VI.info_outline_rounded),
              title: 'ibetoo',
              subtitle: 'حمّل المحتوى المسموح لك بتحميله فقط. مسؤولية الالتزام بحقوق النشر وشروط المواقع على المستخدم.',
            ),
          ]),
        ]),
      ),
    ]);
  }
}
