import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import '../formats/format_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenDownloads;
  const HomeScreen({super.key, required this.onOpenDownloads});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  final _c = TextEditingController();
  String? _clip;

  static const _sites = ['YouTube', 'Facebook', 'Instagram', 'TikTok', 'X', 'SoundCloud', 'Vimeo', 'Dailymotion', 'Twitch', 'Reddit'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkClipboard();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    setState(() => _clip = (t != null && t.startsWith('http') && Uri.tryParse(t) != null) ? t : null);
  }

  void _analyze(String url) {
    final u = url.trim();
    if (u.isEmpty) return;
    FocusScope.of(context).unfocus();
    showFormatSheet(context, u);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final recent = ref.watch(downloadsProvider).where((d) => d.status == DlStatus.done).take(3).toList();

    return ListView(
      padding: const EdgeInsets.all(Sp.lg),
      children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [vk.primary, const Color(0xFF5AB0FF)], begin: Alignment.topRight, end: Alignment.bottomLeft),
              borderRadius: BorderRadius.circular(Rd.md),
            ),
            child: const Icon(Icons.download_rounded, color: Colors.white),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Vidora', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
              Text('حمّل أي فيديو أو صوت بضغطة', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
        ]),
        const SizedBox(height: Sp.xl),
        VkCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الصق الرابط', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: Sp.md),
            TextField(
              controller: _c,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: _analyze,
              decoration: InputDecoration(
                hintText: 'https://...',
                filled: true,
                fillColor: vk.surfaceAlt,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.md), borderSide: BorderSide.none),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded),
                  onPressed: () async {
                    final d = await Clipboard.getData(Clipboard.kTextPlain);
                    if (d?.text != null) _c.text = d!.text!.trim();
                  },
                ),
              ),
            ),
            const SizedBox(height: Sp.md),
            VkButton(label: 'تحليل الرابط', icon: Icons.search_rounded, onPressed: () => _analyze(_c.text)),
          ]),
        ),
        if (_clip != null) ...[
          const SizedBox(height: Sp.md),
          VkCard(
            color: vk.primaryTint,
            onTap: () => _analyze(_clip!),
            child: Row(children: [
              Icon(Icons.link_rounded, color: vk.primary),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('لقينا رابط في الحافظة', style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: vk.primary)),
                  Text(_clip!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                ]),
              ),
              Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: vk.primary),
            ]),
          ),
        ],
        const SectionTitle('مواقع مدعومة (وأكثر من ١٠٠٠ موقع)'),
        Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [for (final s in _sites) VkChip(label: s)]),
        SectionTitle('آخر التحميلات', trailing: TextButton(onPressed: widget.onOpenDownloads, child: const Text('عرض الكل'))),
        if (recent.isEmpty)
          VkCard(child: Text('لسه مفيش تحميلات. الصق رابط وابدأ!', style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)))
        else
          for (final d in recent)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.sm),
              child: VkCard(
                padding: const EdgeInsets.all(Sp.sm),
                onTap: () => ref.read(downloadsProvider.notifier).open(d),
                child: Row(children: [
                  MediaThumb(url: d.thumbnail, width: 84, height: 48),
                  const SizedBox(width: Sp.md),
                  Expanded(child: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                  Icon(d.audio ? Icons.music_note_rounded : Icons.play_circle_fill_rounded, color: vk.primary),
                ]),
              ),
            ),
      ],
    );
  }
}
