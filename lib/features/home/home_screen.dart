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
    final recent = ref.watch(downloadsProvider).where((d) => d.status == DlStatus.done).take(4).toList();

    return ListView(padding: EdgeInsets.zero, children: [
      // ---- Hero ----
      Container(
        padding: EdgeInsets.fromLTRB(Sp.lg, top + Sp.lg, Sp.lg, Sp.xl),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0057D9), Color(0xFF0077FF), Color(0xFF4DA3FF)],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(Rd.lg)),
              child: const Icon(Icons.download_rounded, color: Colors.white),
            ),
            const SizedBox(width: Sp.md),
            Text('ibetoo', style: context.tt.titleLarge?.copyWith(color: Colors.white)),
          ]),
          const SizedBox(height: Sp.xl),
          Text('حمّل أي فيديو أو أغنية', style: context.tt.headlineSmall?.copyWith(color: Colors.white)),
          const SizedBox(height: 4),
          Text('الصق الرابط وهنجهزلك كل الجودات', style: context.tt.bodyMedium?.copyWith(color: Colors.white.withAlpha(210))),
          const SizedBox(height: Sp.lg),
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Rd.xl)),
            child: TextField(
              controller: _c,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: _analyze,
              style: TextStyle(fontFamily: 'Roboto', fontSize: 15, color: VkTokens.light.text),
              decoration: InputDecoration(
                hintText: 'الصق الرابط هنا',
                hintStyle: TextStyle(fontFamily: 'Roboto', fontSize: 15, color: VkTokens.light.textSecondary),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 14),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded, color: Color(0xFF0077FF)),
                  onPressed: () async {
                    final d = await Clipboard.getData(Clipboard.kTextPlain);
                    if (d?.text != null) _c.text = d!.text!.trim();
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: Sp.md),
          VkButton(label: 'تحليل الرابط', icon: Icons.search_rounded, mode: VkButtonMode.onBrand, onPressed: () => _analyze(_c.text)),
        ]),
      ),

      // ---- Clipboard banner ----
      if (_clip != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.md, Sp.lg, Sp.md, 0),
          child: Material(
            color: vk.primaryTint,
            borderRadius: BorderRadius.circular(Rd.xl),
            child: InkWell(
              borderRadius: BorderRadius.circular(Rd.xl),
              onTap: () => _analyze(_clip!),
              child: Padding(
                padding: const EdgeInsets.all(Sp.md),
                child: Row(children: [
                  Icon(Icons.link_rounded, color: vk.primary),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('لقينا رابط في الحافظة', style: context.tt.labelLarge?.copyWith(color: vk.primary)),
                      Text(_clip!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                    ]),
                  ),
                  IconButton(tooltip: 'إغلاق', icon: const Icon(Icons.close), onPressed: () => setState(() { _dismissed=_clip; _clip=null; })),
                ]),
              ),
            ),
          ),
        ),

      // ---- Sites (stories-like) ----
      Padding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xl, Sp.lg, Sp.sm),
        child: Text('المواقع المدعومة', style: context.tt.titleMedium),
      ),
      SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          itemCount: kSites.length,
          separatorBuilder: (_, __) => const SizedBox(width: Sp.md),
          itemBuilder: (context, i) {
            final s = kSites[i];
            return InkWell(
              borderRadius: BorderRadius.circular(Rd.xl),
              onTap: () => openInBrowser(s.url),
              child: SizedBox(
                width: 64,
                child: Column(children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: s.color.withAlpha(34), shape: BoxShape.circle),
                    child: Icon(s.icon, color: s.color, size: 28),
                  ),
                  const SizedBox(height: 6),
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall),
                ]),
              ),
            );
          },
        ),
      ),

      // ---- Shortcuts ----
      const SizedBox(height: Sp.sm),
      VkGroup(header: 'اختصارات', children: [
        VkCell(
          leading: _icon(context, Icons.search_rounded),
          title: 'بحث عن فيديو أو أغنية',
          trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
          onTap: () => widget.onGoTab(1),
        ),
        VkCell(
          leading: _icon(context, Icons.downloading_rounded),
          title: 'التحميلات',
          trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
          onTap: () => widget.onGoTab(3),
        ),
        VkCell(
          leading: _icon(context, Icons.video_library_rounded),
          title: 'مجموعاتي',
          subtitle: 'كورسات وقوائم أوفلاين ومتابعة من آخر دقيقة',
          trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectionsScreen())),
        ),
        VkCell(
          leading: _icon(context, Icons.chat_rounded),
          title: 'حالات واتساب',
          subtitle: 'واتساب وواتساب Business',
          trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatusScreen())),
        ),
        VkCell(
          leading: _icon(context, Icons.shield_outlined),
          title: 'الخزنة الخاصة',
          subtitle: 'احمِ ملفاتك برقم سري',
          trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen())),
        ),
      ]),

      // ---- Recent ----
      if (recent.isNotEmpty)
        VkGroup(header: 'آخر التحميلات', children: [
          for (final d in recent)
            VkCell(
              leading: MediaThumb(url: d.thumbnail, width: 72, height: 48, audio: d.audio),
              title: d.title,
              subtitle: d.label,
              titleLines: 1,
              onTap: d.path == null
                  ? null
                  : () => DownloadsNotifier.channel.invokeMethod('play',{'uri':d.path,'audio':d.audio}),
              trailing: Icon(d.audio ? Icons.music_note_rounded : Icons.play_circle_fill_rounded, color: vk.primary),
            ),
        ]),
      const SizedBox(height: Sp.lg),
    ]);
  }

  Widget _icon(BuildContext context, IconData i) {
    final vk = context.vk;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Icon(i, color: vk.primary, size: 22),
    );
  }
}
