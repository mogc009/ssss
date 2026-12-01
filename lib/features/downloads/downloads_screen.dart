import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../collections/collections_screen.dart';
import '../formats/format_sheet.dart';
import '../vault/vault_provider.dart';
import '../vault/vault_screen.dart';
import 'downloads_provider.dart';

class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});
  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> with WidgetsBindingObserver {
  final selected=<String>{};
  int bytes=0;
  @override void initState(){super.initState(); WidgetsBinding.instance.addObserver(this);}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this); super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed) inspect();}
  Future<void> inspect() async {
    final n=ref.read(downloadsProvider.notifier);
    await n.ready;
    final sizes=await n.inspect();
    if(mounted) setState(()=>bytes=sizes.values.where((size)=>size>0).fold<int>(0,(a,b)=>a+b));
  }
  Future<void> deleteSelected(List<DownloadItem> items) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('حذف ${selected.length} ملف من الجهاز؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حذف'))]));
    if(yes!=true || !mounted) return;
    final n=ref.read(downloadsProvider.notifier);
    try {for(final d in items.where((x)=>selected.contains(x.id)).toList()) {await n.remove(d,deleteFile:true); selected.remove(d.id);}}
    catch(e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    if(mounted) await inspect();
  }
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(downloadsProvider);
    final active = all.where((d) => d.status != DlStatus.done).toList();
    final finished = all.where((d) => d.status == DlStatus.done).toList();
    final list = _tab == 0 ? active : finished;
    final vk = context.vk;

    return Column(children: [
      // no title header: the tabs sit directly under the status bar
      Container(
        color: vk.surface,
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + Sp.xs),
        child: VkTabs(
          labels: ['الجارية (${active.length})', 'المكتملة (${finished.length})'],
          index: _tab,
          onChanged: (i) {setState(() => _tab = i); if(i==1) inspect();},
        ),
      ),
      if(_tab==1 && (finished.isNotEmpty || selected.isNotEmpty))
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.sm, 0),
          child: Row(children:[
            Icon(Icons.sd_storage_outlined, size: 16, color: vk.textTertiary),
            const SizedBox(width: Sp.xs),
            Text(bytes==0?'0 B':fmtBytes(bytes), style: context.tt.bodySmall),
            const Spacer(),
            if(selected.isNotEmpty) TextButton.icon(
              onPressed:()=>deleteSelected(finished),
              icon: Icon(Icons.delete_outline_rounded, size: 18, color: vk.danger),
              label: Text('حذف (${selected.length})', style: TextStyle(color: vk.danger)),
            ),
          ]),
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
                    for (final d in list) _tab == 0 ? _ActiveTile(item: d) : Row(children:[Checkbox(value:selected.contains(d.id),onChanged:(v)=>setState((){if(v==true){selected.add(d.id);}else{selected.remove(d.id);}})),Expanded(child:_DoneTile(item:d))]),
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
        sub = item.error == null ? 'فشل التحميل' : friendlyError(item.error!);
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
            IconButton(icon: Icon(Icons.play_arrow_rounded, color: vk.accent), onPressed: () => n.resume(item.id)),
          IconButton(icon: Icon(Icons.close_rounded, color: vk.textSecondary), onPressed: () => n.remove(item)),
        ]),
        if (item.status == DlStatus.error) _FixActions(item: item),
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

/// Contextual repair actions for a failed download, shown in place instead of a generic message.
class _FixActions extends ConsumerWidget {
  final DownloadItem item;
  const _FixActions({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(downloadsProvider.notifier);
    final kind = failKind(item.error);
    final actions = <Widget>[];
    Widget btn(String label, IconData icon, VoidCallback f) => Padding(
          padding: const EdgeInsetsDirectional.only(end: Sp.sm, top: Sp.sm),
          child: VkButton(label: label, icon: icon, mode: VkButtonMode.secondary, expand: false, onPressed: f),
        );
    switch (kind) {
      case FailKind.space:
        actions.add(btn('اختار مجلد تاني', Icons.folder_open_rounded, () async {
          final ok = await Engine.pickFolder();
          if (ok) await n.resume(item.id);
        }));
        break;
      case FailKind.format:
        actions.add(btn('اعرض الجودات الحالية', Icons.high_quality_rounded, () => showFormatSheet(context, item.url, replaceId: item.id)));
        break;
      case FailKind.network:
        actions.add(btn('كمّل من الجزء المحفوظ', Icons.play_arrow_rounded, () => n.resume(item.id)));
        break;
      case FailKind.login:
        actions.add(btn('استيراد cookies.txt', Icons.cookie_outlined, () async {
          final ok = await Engine.pickCookies();
          if (ok) await n.resume(item.id);
        }));
        break;
      case FailKind.other:
        actions.add(btn('إعادة المحاولة', Icons.refresh_rounded, () => n.resume(item.id)));
        actions.add(btn('اعرض الجودات', Icons.high_quality_rounded, () => showFormatSheet(context, item.url, replaceId: item.id)));
        break;
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(children: [
        ...actions,
        if (kind == FailKind.space)
          Padding(
            padding: const EdgeInsets.only(top: Sp.sm),
            child: Text('فضّي مساحة أو اختار مجلد على كارت الذاكرة', style: context.tt.bodySmall),
          ),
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
          : () => DownloadsNotifier.channel.invokeMethod('play',{'uri':item.path,'audio':item.audio}),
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
            case 'collection':
              showAddToCollection(context, ref, title: item.title, url: item.url, thumbnail: item.thumbnail);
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
          PopupMenuItem(value: 'collection', child: Text('إضافة إلى مجموعة')),
          PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
          PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
        ],
      ),
    );
  }
}
