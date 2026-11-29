import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'downloads_provider.dart';

class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});
  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = ref.watch(downloadsProvider);
    final active = all.where((d) => d.status == DlStatus.running).toList();
    final finished = all.where((d) => d.status != DlStatus.running).toList();
    final list = _tab == 0 ? active : finished;

    return Column(children: [
      Container(
        color: vk.surface,
        padding: const EdgeInsets.all(Sp.lg),
        child: Row(children: [
          VkChip(label: 'جارٍ التحميل (${active.length})', selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'المكتملة (${finished.length})', selected: _tab == 1, onTap: () => setState(() => _tab = 1)),
        ]),
      ),
      Expanded(
        child: list.isEmpty
            ? EmptyState(
                icon: _tab == 0 ? Icons.downloading_rounded : Icons.folder_open_rounded,
                title: _tab == 0 ? 'مفيش تحميلات شغالة' : 'مفيش ملفات لسه',
                subtitle: 'ابدأ من الرئيسية أو البحث.')
            : ListView.separated(
                padding: const EdgeInsets.all(Sp.lg),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: Sp.sm),
                itemBuilder: (_, i) => _Tile(item: list[i]),
              ),
      ),
    ]);
  }
}

class _Tile extends ConsumerWidget {
  final DownloadItem item;
  const _Tile({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    final running = item.status == DlStatus.running;
    final done = item.status == DlStatus.done;

    String sub;
    Color subColor = vk.textSecondary;
    switch (item.status) {
      case DlStatus.running:
        sub = '${item.label} · ${(item.progress * 100).toStringAsFixed(0)}%${item.eta > 0 ? ' · باقي ${item.eta}ث' : ''}';
        break;
      case DlStatus.done:
        sub = '${item.label} · تم التحميل';
        subColor = vk.success;
        break;
      case DlStatus.cancelled:
        sub = 'تم الإلغاء';
        break;
      case DlStatus.error:
        sub = item.error ?? 'فشل التحميل';
        subColor = vk.danger;
        break;
    }

    return VkCard(
      padding: const EdgeInsets.all(Sp.sm),
      onTap: done ? () => n.open(item) : null,
      child: Column(children: [
        Row(children: [
          MediaThumb(url: item.thumbnail, width: 96, height: 54),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: subColor)),
            ]),
          ),
          if (running)
            IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => n.cancel(item.id))
          else if (done)
            PopupMenuButton<String>(
              onSelected: (v) => v == 'open' ? n.open(item) : n.remove(item, deleteFile: v == 'delete'),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'open', child: Text('فتح')),
                PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
                PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
              ],
            )
          else
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => n.retry(item)),
              IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => n.remove(item)),
            ]),
        ]),
        if (running) ...[
          const SizedBox(height: Sp.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: item.progress <= 0 ? null : item.progress,
              minHeight: 5,
              backgroundColor: vk.surfaceAlt,
              color: vk.primary,
            ),
          ),
        ],
      ]),
    );
  }
}
