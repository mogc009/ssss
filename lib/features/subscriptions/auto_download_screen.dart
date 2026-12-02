import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/schedule_sheet.dart';
import 'auto_download.dart';

/// Lists the watched channels and playlists, with pause, wifi and remove controls.
class AutoDownloadScreen extends StatefulWidget {
  const AutoDownloadScreen({super.key});
  @override
  State<AutoDownloadScreen> createState() => _AutoDownloadScreenState();
}

class _AutoDownloadScreenState extends State<AutoDownloadScreen> {
  List<AutoSub>? _subs;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await AutoDownloads.list();
    if (mounted) setState(() => _subs = l);
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final n = await AutoDownloads.checkNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n == 0 ? 'مفيش جديد دلوقتي' : 'اتضاف $n للتحميلات')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر الفحص، جرّب بعد شوية')));
    }
    await _load();
    if (mounted) setState(() => _checking = false);
  }

  String _when(DateTime? t) => t == null ? 'لسه ما اتفحصتش' : 'آخر فحص ${fmtWhen(t)}';

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final subs = _subs;
    return Scaffold(
      backgroundColor: vk.bg,
      appBar: AppBar(
        toolbarHeight: 48,
        backgroundColor: vk.bg,
        elevation: 0,
        title: Text('التحميل التلقائي', style: context.tt.titleMedium?.copyWith(fontSize: 16)),
        actions: [
          if (_checking)
            const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
          else
            IconButton(tooltip: 'افحص دلوقتي', icon: Ico(VI.refresh_rounded, color: vk.accent), onPressed: (subs?.isEmpty ?? true) ? null : _check),
        ],
      ),
      body: subs == null
          ? const Center(child: CircularProgressIndicator())
          : subs.isEmpty
              ? const EmptyState(
                  icon: VI.schedule_rounded,
                  title: 'مفيش قنوات متابَعة',
                  subtitle: 'افتح قناة أو قائمة تشغيل واختار «تحميل تلقائي للجديد»، وأي فيديو جديد هيتحمّل لوحده.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(Sp.lg),
                  itemCount: subs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: Sp.sm),
                  itemBuilder: (_, i) => _tile(subs[i], vk),
                ),
    );
  }

  Widget _tile(AutoSub s, VkTokens vk) {
    return Container(
      padding: const EdgeInsets.all(Sp.md),
      decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (s.thumbnail.isNotEmpty) ...[
            ClipRRect(borderRadius: BorderRadius.circular(Rd.lg), child: MediaThumb(url: s.thumbnail, width: 64, height: 40)),
            const SizedBox(width: Sp.md),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.title.isEmpty ? s.url : s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
              Text('${s.label}${s.total > 0 ? ' · ${s.total} فيديو' : ''}', style: context.tt.bodySmall),
            ]),
          ),
          IconButton(
            tooltip: 'إيقاف المتابعة',
            icon: Ico(VI.close_rounded, color: vk.textSecondary, size: 20),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('إيقاف المتابعة؟'),
                  content: Text('هيتوقف التحميل التلقائي من «${s.title}». اللي اتحمّل قبل كده يفضل زي ما هو.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لأ')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إيقاف')),
                  ],
                ),
              );
              if (ok == true) {
                await AutoDownloads.remove(s.sid);
                _load();
              }
            },
          ),
        ]),
        const SizedBox(height: Sp.xs),
        Text(
          s.error.isNotEmpty ? 'تعذّر آخر فحص: ${s.error}' : '${_when(s.lastCheck)}${s.lastNew > 0 ? ' · نزّل ${s.lastNew} جديد' : ''}',
          style: context.tt.bodySmall?.copyWith(color: s.error.isNotEmpty ? vk.danger : vk.textSecondary),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('شغّال'),
          value: !s.paused,
          onChanged: (v) async {
            await AutoDownloads.pause(s.sid, !v);
            _load();
          },
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('واي فاي فقط'),
          value: s.wifiOnly,
          onChanged: (v) async {
            await AutoDownloads.wifiOnly(s.sid, v);
            _load();
          },
        ),
      ]),
    );
  }
}
