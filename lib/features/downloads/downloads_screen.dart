import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../player/player_screen.dart';
import '../vault/vault_provider.dart';
import '../vault/vault_screen.dart';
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
    final all = ref.watch(downloadsProvider);
    final active = all.where((d) => d.status != DlStatus.done).toList();
    final finished = all.where((d) => d.status == DlStatus.done).toList();
    final list = _tab == 0 ? active : finished;

    return Column(children: [
      const PanelHeader(title: 'التحميلات'),
      VkTabs(
        labels: ['الجارية (${active.length})', 'المكتملة (${finished.length})'],
        index: _tab,
        onChanged: (i) => setState(() => _tab = i),
      ),
      Expanded(
        child: list.isEmpty
            ? EmptyState(
                icon: _tab == 0 ? Icons.downloading_rounded : Icons.folder_open_rounded,
                title: _tab == 0 ? 'مفيش تحميلات جارية' : 'مفيش ملفات مكتملة',
                subtitle: 'الصق رابط من الرئيسية أو ابحث عن أي فيديو.',
              )
            : ListView(
                padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.lg),
                children: [
                  VkGroup(children: [
                    for (final d in list) _tab == 0 ? _ActiveTile(item: d) : _DoneTile(item: d),
                  ]),
                ],
              ),
      ),
    ]);
  }
}

class _ActiveTile extends ConsumerWidget {
  final DownloadItem item;
  const _ActiveTile({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    String sub;
    Color subColor = vk.textSecondary;
    switch (item.status) {
      case DlStatus.queued:
        sub = 'في الانتظار · ${item.label}';
        break;
      case DlStatus.running:
        sub = '${item.label} · ${(item.progress * 100).toStringAsFixed(0)}%${item.eta > 0 ? ' · باقي ${item.eta}ث' : ''}';
        break;
      case DlStatus.paused:
        sub = 'متوقف مؤقتًا · ${(item.progress * 100).toStringAsFixed(0)}%';
        break;
      case DlStatus.error:
        sub = item.error ?? 'فشل التحميل';
        subColor = vk.danger;
        break;
      case DlStatus.done:
        sub = '';
        break;
    }
    final running = item.status == DlStatus.running || item.status == DlStatus.queued;

    return Padding(
      padding: const EdgeInsets.all(Sp.md),
      child: Column(children: [
        Row(children: [
          MediaThumb(url: item.thumbnail, width: 92, height: 52, audio: item.audio),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
              const SizedBox(height: 2),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: subColor)),
            ]),
          ),
          if (running)
            IconButton(icon: const Icon(Icons.pause_rounded), onPressed: () => n.pause(item.id))
          else
            IconButton(icon: Icon(Icons.play_arrow_rounded, color: vk.primary), onPressed: () => n.resume(item.id)),
          IconButton(icon: Icon(Icons.close_rounded, color: vk.textSecondary), onPressed: () => n.remove(item)),
        ]),
        if (item.status == DlStatus.running || item.status == DlStatus.paused) ...[
          const SizedBox(height: Sp.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: item.progress <= 0 ? null : item.progress,
              minHeight: 5,
              backgroundColor: vk.surfaceAlt,
              color: item.status == DlStatus.paused ? vk.textSecondary : vk.primary,
            ),
          ),
        ],
      ]),
    );
  }
}

class _DoneTile extends ConsumerWidget {
  final DownloadItem item;
  const _DoneTile({required this.item});

  Future<void> _toVault(BuildContext context, WidgetRef ref) async {
    final v = ref.read(vaultProvider);
    if (!v.hasPin) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أنشئ رقمًا سريًا للخزنة أولًا')));
      Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen()));
      return;
    }
    try {
      final path = await Engine.vaultAdd(item.path!, item.title);
      if (path == null) return;
      await ref.read(vaultProvider.notifier).add(
            VaultItem(id: item.id, title: item.title, path: path, audio: item.audio, thumbnail: item.thumbnail),
          );
      ref.read(downloadsProvider.notifier).forget(item.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم النقل إلى الخزنة')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final n = ref.read(downloadsProvider.notifier);
    return VkCell(
      leading: MediaThumb(url: item.thumbnail, width: 92, height: 52, audio: item.audio),
      title: item.title,
      subtitle: '${item.label} · تم التحميل',
      subtitleColor: vk.success,
      onTap: item.path == null
          ? null
          : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlayerScreen(title: item.title, source: item.path!, audio: item.audio, thumbnail: item.thumbnail),
                ),
              ),
      trailing: PopupMenuButton<String>(
        icon: Icon(Icons.more_vert_rounded, color: vk.textSecondary),
        onSelected: (a) {
          switch (a) {
            case 'external':
              n.openExternally(item);
              break;
            case 'vault':
              _toVault(context, ref);
              break;
            case 'remove':
              n.remove(item);
              break;
            case 'delete':
              n.remove(item, deleteFile: true);
              break;
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'external', child: Text('فتح في تطبيق آخر')),
          PopupMenuItem(value: 'vault', child: Text('نقل إلى الخزنة')),
          PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
          PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
        ],
      ),
    );
  }
}
