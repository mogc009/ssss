import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/settings/settings_provider.dart';
import '../browser/browser_screen.dart';
import '../collections/collections_screen.dart';
import '../whatsapp/status_screen.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/brand_icons.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import '../formats/format_sheet.dart';
import '../vault/vault_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onGoTab;
  const HomeScreen({super.key, required this.onGoTab});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  final _c = TextEditingController();
  String? _clip, _dismissed;
  static const share = MethodChannel('ibetoo/share');
  String? extract(String? text) => extractMediaLink(text);
  Future<void> _consumeShare() async {
    final url = extract(await share.invokeMethod<String>('take'));
    if (!mounted || url == null) return;
    final s = ref.read(settingsProvider);
    if (s.quickShare) {
      await _quickDownload(url);
    } else {
      _analyze(url);
    }
  }

  /// Quick download from share: uses the saved quality for the current network, starts at once,
  /// and offers a "change" action that reopens the full sheet for this link.
  Future<void> _quickDownload(String url) async {
    final s = ref.read(settingsProvider);
    final n = ref.read(downloadsProvider.notifier);
    var wifi = true;
    try {
      wifi = await Engine.isWifi();
    } catch (_) {}
    if (!wifi && s.wifiOnly) {
      if (mounted) _analyze(url);
      return;
    }
    final q = wifi ? s.quickWifi : s.quickMobile;
    final option = DownloadOption.forQuality(q);
    final host = Uri.tryParse(url)?.host.replaceFirst(RegExp(r'^(www|m)\.'), '') ?? url;
    final id = await n.enqueueOne(title: host, url: url, option: option);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (id == null) {
      messenger.showSnackBar(const SnackBar(content: Text('الرابط ده في قائمة التحميل بالفعل')));
      return;
    }
    Engine.info(url).then((i) => n.retitle(id, i.title, i.thumbnail), onError: (Object _) {});
    messenger.showSnackBar(SnackBar(
      content: Text('بدأ التحميل · ${q == 'audio' ? 'صوت MP3' : (q == 'best' ? 'أعلى جودة' : '${q}p')}${wifi ? ' (واي فاي)' : ' (بيانات)'}'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'تغيير', onPressed: () => showFormatSheet(context, url, replaceId: id)),
    ));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    share.setMethodCallHandler((_) => _consumeShare());
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeShare());
    _checkClipboard();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    share.setMethodCallHandler(null);
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClipboard();
  }

  Future<void> _checkClipboard() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text?.trim();
    if (!mounted) return;
    final link = extract(t);
    setState(() => _clip = link == _dismissed ? null : link);
  }

  void _analyze(String url) {
    final u = extract(url);
    if (u == null) return;
    FocusScope.of(context).unfocus();
    showFormatSheet(context, u);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    final recent = ref.watch(downloadsProvider.select((l) => l.where((d) => d.status == DlStatus.done).take(4).toList()));

    return ListView(padding: EdgeInsets.zero, children: [
      // ---- Hero header: brand, tagline and the link box ----
      Container(
        padding: EdgeInsets.fromLTRB(Sp.lg, top + Sp.lg, Sp.lg, Sp.xl),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [vk.primary.withAlpha(36), vk.bg]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const BrandMark(size: 38),
            const SizedBox(width: Sp.md),
            Text('ibetoo', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: Sp.xl),
          Text('حمّل أي فيديو أو أغنية', style: context.tt.headlineMedium),
          const SizedBox(height: Sp.xs),
          Text('الصق الرابط وهنجهزلك كل الجودات', style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
          const SizedBox(height: Sp.lg),
          Container(
            padding: const EdgeInsets.all(Sp.sm),
            decoration: BoxDecoration(
              color: vk.surface,
              borderRadius: BorderRadius.circular(Rd.xl + 4),
              border: Border.all(color: vk.separator, width: 0.8),
            ),
            child: Column(children: [
              TextField(
                controller: _c,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: _analyze,
                style: context.tt.bodyLarge,
                decoration: InputDecoration(
                  hintText: 'الصق الرابط هنا',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  prefixIcon: Icon(Icons.link_rounded, color: vk.textTertiary),
                  suffixIcon: IconButton(
                    tooltip: 'لصق',
                    icon: Icon(Icons.content_paste_rounded, color: vk.accent),
                    onPressed: () async {
                      final d = await Clipboard.getData(Clipboard.kTextPlain);
                      if (d?.text != null) _c.text = d!.text!.trim();
                    },
                  ),
                ),
              ),
              VkButton(label: 'تحليل الرابط', icon: Icons.bolt_rounded, onPressed: () => _analyze(_c.text)),
            ]),
          ),
        ]),
      ),

      // ---- Clipboard banner ----
      AnimatedSize(
        duration: Mo.tab,
        curve: Curves.easeOut,
        child: _clip == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.lg),
                child: Material(
                  color: vk.primaryTint,
                  borderRadius: BorderRadius.circular(Rd.xl),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Rd.xl),
                    onTap: () => _analyze(_clip!),
                    child: Padding(
                      padding: const EdgeInsets.all(Sp.md),
                      child: Row(children: [
                        Icon(Icons.content_paste_go_rounded, color: vk.accent),
                        const SizedBox(width: Sp.md),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('لقينا رابط في الحافظة', style: context.tt.labelLarge?.copyWith(color: vk.accent)),
                            Text(_clip!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'إغلاق',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() {
                            _dismissed = _clip;
                            _clip = null;
                          }),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
      ),

      // ---- Quick actions (2 x 2) ----
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
        child: Column(children: [
          Row(children: [
            Expanded(child: _action(context, Icons.search_rounded, 'بحث وتصفّح', 'ابحث أو افتح أي موقع', () => widget.onGoTab(1))),
            const SizedBox(width: Sp.md),
            Expanded(child: _action(context, Icons.downloading_rounded, 'التحميلات', 'تابع الطابور والملفات', () => widget.onGoTab(2))),
          ]),
          const SizedBox(height: Sp.md),
          Row(children: [
            Expanded(child: _action(context, Icons.chat_rounded, 'حالات واتساب', 'صور وفيديوهات الحالة', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatusScreen())))),
            const SizedBox(width: Sp.md),
            Expanded(child: _action(context, Icons.shield_outlined, 'الخزنة الخاصة', 'محمية برقم سري', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen())))),
          ]),
        ]),
      ),

      // ---- Supported sites: real logos, 5 per row ----
      Padding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xl, Sp.lg, Sp.md),
        child: Row(children: [
          Expanded(child: Text('المواقع المدعومة', style: context.tt.titleMedium)),
          Text('${kSites.length} موقع', style: context.tt.bodySmall),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.md),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: kSites.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, mainAxisSpacing: Sp.lg, crossAxisSpacing: Sp.xs, mainAxisExtent: 86),
          itemBuilder: (_, i) {
            final s = kSites[i];
            return SiteTile(id: s.id, name: s.name, index: i, onTap: () => openInBrowser(s.url));
          },
        ),
      ),

      // ---- Recent ----
      if (recent.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xl, Sp.lg, Sp.sm),
          child: Text('آخر التحميلات', style: context.tt.titleMedium),
        ),
        VkGroup(children: [
          for (final d in recent)
            VkCell(
              leading: MediaThumb(url: d.thumbnail, width: 72, height: 48, audio: d.audio),
              title: d.title,
              subtitle: d.label,
              titleLines: 1,
              onTap: d.path == null ? null : () => DownloadsNotifier.channel.invokeMethod('play', {'uri': d.path, 'audio': d.audio}),
              trailing: Icon(d.audio ? Icons.music_note_rounded : Icons.play_circle_fill_rounded, color: vk.accent),
            ),
        ]),
      ],
      const SizedBox(height: Sp.xl),
    ]);
  }

  Widget _action(BuildContext context, IconData icon, String title, String sub, VoidCallback onTap) {
    final vk = context.vk;
    return Material(
      color: vk.surface,
      borderRadius: BorderRadius.circular(Rd.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rd.xl),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(Sp.md),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.8)),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Icon(icon, color: vk.accent, size: 22),
            ),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelLarge),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(fontSize: 11)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
