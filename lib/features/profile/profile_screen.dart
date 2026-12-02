import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/diagnostics/report_sheet.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/brand_mark.dart';
import '../../core/widgets/components.dart';
import '../browser/browser_screen.dart' show openInBrowser;
import '../browser/browser_ua.dart' show kGoogleAccountUrl;
import '../collections/collections_screen.dart';
import '../downloads/downloads_provider.dart';
import '../media_manager/media_manager_screen.dart';
import '../settings/settings_screen.dart';
import '../subscriptions/auto_download_screen.dart';
import '../vault/vault_screen.dart';
import '../whatsapp/status_screen.dart';
import '../youtube/yt_api.dart';
import '../update/update_service.dart';
import '../update/update_sheet.dart';
import '../youtube/yt_login_screen.dart';

/// Local profile: no account is required to download or play anything.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> with WidgetsBindingObserver {
  static const _native = MethodChannel('vidora/engine');
  int? _free, _total;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    YtApi.init();
    _loadStorage();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _loadStorage();
  }

  Future<void> _loadStorage() async {
    try {
      final m = await _native.invokeMapMethod<String, dynamic>('storage');
      if (!mounted || m == null) return;
      setState(() {
        _free = (m['free'] as num?)?.toInt();
        _total = (m['total'] as num?)?.toInt();
      });
    } catch (_) {}
  }

  void _push(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  static const _aboutParagraphs = <String>[
    'ibetoo اتصنع بهدف واحد: تحميل المحتوى اللي يفيدك ويسعدك بسهولة، من غير إعلانات تزعجك ولا حركات تضيّع وقتك.',
    'التطبيق مجاني لأي مستخدم، ومن غير حساب إجباري ولا اشتراكات. كل ملفاتك بتتخزن على جهازك أنت، وبتتحكم فيها بالكامل.',
    'اللي بتحمّله وبتشاركه مسؤوليتك أنت. احترم حقوق صنّاع المحتوى وشروط المواقع، وحمّل بس اللي مسموح لك بتحميله.',
    'أتبرّأ أمام الله من أي استخدام لهذا التطبيق في ما يغضبه سبحانه، من محتوى محرّم أو إيذاء لأي إنسان أو تعدٍّ على حق أحد. وأسأل الله أن يجعله سببًا في نشر الخير والعلم النافع.',
    'اللهم اجعل هذا العمل خالصًا لوجهك الكريم، وانفع به من استخدمه.',
  ];

  void _about() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.lg),
            Row(children: [
              const IbMark(size: 48, tile: true),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ibetoo', style: ctx.tt.titleLarge),
                  Text('حمّل بهدوء، من غير إعلانات', style: ctx.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.lg),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final t in _aboutParagraphs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Sp.md),
                    child: Text(t, style: ctx.tt.bodyMedium?.copyWith(height: 1.7)),
                  ),
              ]),
            ),
            const SizedBox(height: Sp.sm),
            VkButton(label: 'تمام', onPressed: () => Navigator.pop(ctx)),
          ]),
        );
      },
    );
  }

  void _text(String title, String body, {bool logo = false}) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.lg),
            if (logo) ...[Row(children: [const IbMark(size: 36, tile: true), const SizedBox(width: Sp.sm), Text(title, style: ctx.tt.titleMedium)])] else Text(title, style: ctx.tt.titleMedium),
            const SizedBox(height: Sp.sm),
            Text(body, style: ctx.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
          ]),
        );
      },
    );
  }

  Widget _stat(String value, String label, VIcon icon) {
    final vk = context.vk;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Sp.lg, horizontal: Sp.md),
        decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.5)),
        child: Column(children: [
          Ico(icon, color: vk.accent, size: 22),
          const SizedBox(height: Sp.sm),
          Text(value, style: context.tt.titleMedium),
          Text(label, style: context.tt.bodySmall),
        ]),
      ),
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

  Widget _updateBanner(UpdateInfo up) {
    final vk = context.vk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.md),
      child: Material(
        color: vk.primaryTint,
        borderRadius: BorderRadius.circular(Rd.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rd.xl),
          onTap: () => showUpdateSheet(context, up),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm + 2),
            child: Row(children: [
              Ico(VI.system_update_rounded, color: vk.accent, size: 22),
              const SizedBox(width: Sp.md),
              Expanded(child: Text('إصدار جديد ${up.tag} متاح', style: context.tt.labelLarge)),
              Text('تحديث', style: context.tt.labelLarge?.copyWith(color: vk.accent)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _youtubeAccount() {
    final vk = context.vk;
    return ValueListenableBuilder<bool>(
      valueListenable: YtApi.signedIn,
      builder: (context, signed, _) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                padding: const EdgeInsets.all(Sp.lg),
                decoration: BoxDecoration(color: signed ? vk.primaryTint : vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.5)),
                child: Row(children: [
                  _icon(signed ? VI.check_rounded : VI.person_rounded),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(signed ? 'حساب Google متصل' : 'سجّل الدخول بحساب Google', style: context.tt.titleSmall),
                      const SizedBox(height: 2),
                      Text(signed ? 'ترشيحاتك واشتراكاتك وقنواتك بتظهر في صفحة اكتشف.' : 'علشان تظهر ترشيحاتك واشتراكاتك في اكتشف. اختياري.', style: context.tt.bodySmall),
                    ]),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (signed) {
                        await YtApi.signOut();
                      } else {
                        await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const YtLoginScreen()));
                      }
                    },
                    child: Text(signed ? 'خروج' : 'دخول'),
                  ),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.sm, Sp.xs, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                    'المتصفح بيستخدم نفس جلسة Google: افتح أي موقع واضغط «تسجيل الدخول بجوجل» هتلاقي حسابك جاهز.',
                    style: context.tt.bodySmall?.copyWith(color: vk.textSecondary),
                  ),
                ),
                TextButton(onPressed: () => openInBrowser(kGoogleAccountUrl), child: const Text('افتح حسابي في المتصفح')),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _chev() => Ico(VI.chevron_left_rounded, color: context.vk.textTertiary, size: 18);

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = ref.watch(downloadsProvider);
    final done = all.where((d) => !d.isFile && d.status == DlStatus.done).toList();
    final audio = done.where((d) => d.audio).length;
    final active = all.where((d) => d.status == DlStatus.running || d.status == DlStatus.queued).length;
    final used = (_total != null && _free != null) ? _total! - _free! : null;
    final usedFrac = (used != null && _total! > 0) ? (used / _total!).clamp(0.0, 1.0).toDouble() : 0.0;

    return Column(children: [
      const PanelHeader(title: 'حسابي'),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
          ValueListenableBuilder<UpdateInfo?>(
            valueListenable: UpdateService.available,
            builder: (context, up, _) => up == null ? const SizedBox.shrink() : _updateBanner(up),
          ),
          _youtubeAccount(),
          const SizedBox(height: Sp.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
            child: Row(children: [
              _stat('${done.length}', 'ملف محمّل', VI.download_done_rounded),
              const SizedBox(width: Sp.sm),
              _stat('${done.length - audio}', 'فيديو', VI.movie_outlined),
              const SizedBox(width: Sp.sm),
              _stat('$audio', 'موسيقى', VI.music_note_rounded),
              const SizedBox(width: Sp.sm),
              _stat('$active', 'جارٍ', VI.downloading_rounded),
            ]),
          ),
          const SizedBox(height: Sp.lg),
          if (_total != null && _free != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              child: Container(
                padding: const EdgeInsets.all(Sp.lg),
                decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.5)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('مساحة التخزين', style: context.tt.titleSmall)),
                    Text('متاح ${fmtBytes(_free)}', style: context.tt.labelMedium?.copyWith(color: vk.success)),
                  ]),
                  const SizedBox(height: Sp.md),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: usedFrac,
                      minHeight: 8,
                      backgroundColor: vk.surfaceAlt,
                      color: usedFrac > 0.9 ? vk.danger : vk.primary,
                    ),
                  ),
                  const SizedBox(height: Sp.sm),
                  Text('مستخدم ${fmtBytes(used)} من ${fmtBytes(_total)}', style: context.tt.bodySmall),
                ]),
              ),
            ),
          const SizedBox(height: Sp.lg),
          VkGroup(children: [
            VkCell(leading: _icon(VI.smartphone_rounded), title: 'ملفات الجهاز', subtitle: 'كل الصوت والفيديو على موبايلك: تسمية وقص وضغط وتحويل', trailing: _chev(), onTap: () => _push(const MediaManagerScreen())),
            VkCell(leading: _icon(VI.settings_rounded), title: 'الإعدادات', subtitle: 'التحميل والتشغيل والمظهر والأمان', trailing: _chev(), onTap: () => _push(const SettingsHost())),
            VkCell(leading: _icon(VI.schedule_rounded), title: 'التحميل التلقائي', subtitle: 'قنوات وقوائم بتتحمّل جديدها لوحدها', trailing: _chev(), onTap: () => _push(const AutoDownloadScreen())),
            VkCell(leading: _icon(VI.video_library_rounded), title: 'مجموعاتي', trailing: _chev(), onTap: () => _push(const CollectionsScreen())),
            VkCell(leading: _icon(VI.chat_rounded), title: 'حالات واتساب', trailing: _chev(), onTap: () => _push(const StatusScreen())),
            VkCell(leading: _icon(VI.shield_outlined), title: 'الخزنة الخاصة', subtitle: 'ملفات محمية برقم سري', trailing: _chev(), onTap: () => _push(const VaultScreen())),
          ]),
          VkGroup(children: [
            VkCell(
              leading: _icon(VI.help_outline_rounded),
              title: 'المساعدة والدعم',
              trailing: _chev(),
              onTap: () => _text('المساعدة والدعم', 'لو موقع وقف يحمّل: الإعدادات ← تحديث المحرك. لو ظهر طلب تأكيد إنك مش روبوت: استورد cookies.txt من حسابك. لو الجودة اختفت: من التحميلات اضغط «اعرض الجودات الحالية».'),
            ),
            VkCell(
              leading: _icon(VI.bug_report_outlined),
              title: 'أرسل تفاصيل المشكلة',
              subtitle: 'تقرير بسيط من غير بيانات شخصية',
              trailing: _chev(),
              onTap: () => showReportSheet(context),
            ),
            VkCell(
              leading: _icon(VI.info_outline_rounded),
              title: 'عن التطبيق',
              trailing: _chev(),
              onTap: _about,
            ),
          ]),
        ]),
      ),
    ]);
  }
}

/// Settings opened from the profile as a normal pushed screen.
class SettingsHost extends StatelessWidget {
  const SettingsHost({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: SettingsScreen());
}
