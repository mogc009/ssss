import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../downloads/downloads_provider.dart';
import '../player/player_screen.dart';
import 'collections_provider.dart';

Future<String?> _askText(BuildContext context, String title, {String initial = '', String hint = '', bool ltr = false}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        textDirection: ltr ? TextDirection.ltr : null,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('تم')),
      ],
    ),
  );
}

/// Bottom sheet used everywhere (format sheet, downloads, search) to put a link in a collection.
Future<void> showAddToCollection(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String url,
  String? thumbnail,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final notifier = ref.read(collectionsProvider.notifier);
  await notifier.ready;
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Consumer(builder: (ctx, ref2, _) {
      final vk = ctx.vk;
      final list = ref2.watch(collectionsProvider);
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        padding: EdgeInsets.only(top: Sp.md, bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: Sp.md),
          Text('إضافة إلى مجموعة', style: ctx.tt.titleMedium),
          const SizedBox(height: Sp.sm),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final c in list)
                VkCell(
                  leading: Icon(Icons.folder_rounded, color: vk.primary),
                  title: c.name,
                  subtitle: '${c.items.length} عنصر',
                  onTap: () => Navigator.pop(ctx, c.id),
                ),
              VkCell(
                leading: Icon(Icons.create_new_folder_rounded, color: vk.primary),
                title: 'مجموعة جديدة',
                onTap: () async {
                  final name = await _askText(ctx, 'اسم المجموعة', hint: 'مثلًا: كورس الإنجليزي');
                  if (name == null || name.trim().isEmpty) return;
                  final id = notifier.create(name);
                  if (ctx.mounted) Navigator.pop(ctx, id);
                },
              ),
            ]),
          ),
        ]),
      );
    }),
  );
  if (picked == null) return;
  final added = notifier.addItem(picked, title: title, url: url, thumbnail: thumbnail);
  messenger.showSnackBar(SnackBar(content: Text(added ? 'تمت الإضافة للمجموعة' : 'العنصر موجود بالفعل في المجموعة')));
}

class CollectionsScreen extends ConsumerWidget {
  const CollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vk = context.vk;
    final list = ref.watch(collectionsProvider);
    final downloads = ref.watch(downloadsProvider);
    final notifier = ref.read(collectionsProvider.notifier);

    Future<void> create() async {
      final name = await _askText(context, 'مجموعة جديدة', hint: 'مثلًا: كورس الإنجليزي');
      if (name == null || name.trim().isEmpty) return;
      final id = notifier.create(name);
      if (context.mounted) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionDetailScreen(collectionId: id)));
      }
    }

    int offline(Collection c) {
      final done = downloads.where((d) => d.status == DlStatus.done && d.path != null).map((d) => d.url).toSet();
      return c.items.where((i) => done.contains(i.url)).length;
    }

    return Scaffold(
      body: Column(children: [
        PanelHeader(
          title: 'مجموعاتي',
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context)),
          trailing: IconButton(icon: Icon(Icons.add_rounded, color: vk.primary), onPressed: create),
        ),
        Expanded(
          child: list.isEmpty
              ? EmptyState(
                  icon: Icons.video_library_rounded,
                  title: 'مفيش مجموعات لسه',
                  subtitle: 'اعمل مجموعة زي «كورس الإنجليزي»، ضيف لها روابط من أي منصة، ورتّبها وكمّل من آخر دقيقة.',
                  action: VkButton(label: 'مجموعة جديدة', icon: Icons.add_rounded, expand: false, onPressed: create),
                )
              : ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
                  VkGroup(children: [
                    for (final c in list)
                      VkCell(
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                          child: Icon(Icons.folder_rounded, color: vk.primary),
                        ),
                        title: c.name,
                        titleLines: 1,
                        subtitle: '${c.items.length} عنصر · ${offline(c)} محمّل على الجهاز',
                        trailing: Icon(Icons.chevron_left_rounded, color: vk.textSecondary),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => CollectionDetailScreen(collectionId: c.id)),
                        ),
                      ),
                  ]),
                ]),
        ),
      ]),
    );
  }
}

class CollectionDetailScreen extends ConsumerStatefulWidget {
  final String collectionId;
  const CollectionDetailScreen({super.key, required this.collectionId});
  @override
  ConsumerState<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends ConsumerState<CollectionDetailScreen> {
  bool _busy = false;

  Collection? _current() {
    for (final c in ref.read(collectionsProvider)) {
      if (c.id == widget.collectionId) return c;
    }
    return null;
  }

  DownloadItem? _fileFor(List<DownloadItem> downloads, CollectionItem it) {
    for (final d in downloads) {
      if (d.url == it.url && d.status == DlStatus.done && d.path != null) return d;
    }
    return null;
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _play(Collection c, CollectionItem it, DownloadItem file) async {
    final notifier = ref.read(collectionsProvider.notifier);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          title: it.title,
          source: file.path!,
          audio: file.audio,
          thumbnail: it.thumbnail,
          startAt: Duration(milliseconds: it.positionMs),
          onProgress: (pos, dur) => notifier.savePosition(c.id, it.id, pos, dur),
        ),
      ),
    );
  }

  Future<void> _downloadOne(CollectionItem it) async {
    final s = ref.read(settingsProvider);
    final id = await ref.read(downloadsProvider.notifier).enqueueOne(
          title: it.title,
          url: it.url,
          thumbnail: it.thumbnail,
          option: DownloadOption.forQuality(s.quality),
        );
    _snack(id == null ? 'التحميل موجود بالفعل في القائمة' : 'بدأ التحميل (${s.quality == 'audio' ? 'صوت' : s.quality})');
  }

  Future<void> _downloadMissing(Collection c) async {
    final downloads = ref.read(downloadsProvider);
    final s = ref.read(settingsProvider);
    final missing = c.items.where((i) => _fileFor(downloads, i) == null).toList();
    if (missing.isEmpty) {
      _snack('كل العناصر محمّلة بالفعل');
      return;
    }
    final n = await ref.read(downloadsProvider.notifier).enqueueMany(
          [for (final i in missing) SearchItem(i.title, i.url, i.thumbnail, null, null)],
          DownloadOption.forQuality(s.quality),
        );
    _snack(n == 0 ? 'التحميلات دي في القائمة بالفعل' : 'تمت إضافة $n عنصر للتحميل');
  }

  Future<void> _addLink() async {
    final text = await _askText(context, 'إضافة رابط', hint: 'الصق رابط فيديو أو أغنية', ltr: true);
    final url = text?.trim() ?? '';
    if (url.isEmpty) return;
    setState(() => _busy = true);
    try {
      String title = url;
      String? thumb;
      try {
        final info = await Engine.info(url);
        title = info.title;
        thumb = info.thumbnail;
      } catch (_) {}
      final added = ref.read(collectionsProvider.notifier).addItem(widget.collectionId, title: title, url: url, thumbnail: thumb);
      _snack(added ? 'تمت الإضافة' : 'الرابط موجود بالفعل');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPlaylist() async {
    final text = await _askText(context, 'استيراد قائمة تشغيل', hint: 'رابط قائمة التشغيل', ltr: true);
    final url = text?.trim() ?? '';
    if (url.isEmpty) return;
    setState(() => _busy = true);
    try {
      final pl = await Engine.playlist(url);
      final n = ref.read(collectionsProvider.notifier).addMany(widget.collectionId, [
        for (final e in pl.entries) (e.title, e.url, e.thumbnail),
      ]);
      _snack('تمت إضافة $n عنصر من «${pl.title}»');
    } catch (e) {
      _snack(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFromDownloads() async {
    final done = ref.read(downloadsProvider).where((d) => d.status == DlStatus.done).toList();
    if (done.isEmpty) {
      _snack('مفيش تحميلات مكتملة لسه');
      return;
    }
    final chosen = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('اختار من التحميلات'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              for (final d in done)
                CheckboxListTile(
                  value: chosen.contains(d.id),
                  title: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onChanged: (v) => setS(() {
                    if (v == true) {
                      chosen.add(d.id);
                    } else {
                      chosen.remove(d.id);
                    }
                  }),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final n = ref.read(collectionsProvider.notifier).addMany(widget.collectionId, [
      for (final d in done.where((d) => chosen.contains(d.id))) (d.title, d.url, d.thumbnail),
    ]);
    _snack(n == 0 ? 'العناصر دي موجودة بالفعل' : 'تمت إضافة $n عنصر');
  }

  void _addMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        Widget cell(IconData i, String t, VoidCallback f) => VkCell(
              leading: Icon(i, color: vk.primary),
              title: t,
              onTap: () {
                Navigator.pop(ctx);
                f();
              },
            );
        return Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
          padding: EdgeInsets.only(top: Sp.md, bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.md),
            cell(Icons.link_rounded, 'إضافة رابط', _addLink),
            cell(Icons.queue_music_rounded, 'استيراد قائمة تشغيل', _importPlaylist),
            cell(Icons.download_done_rounded, 'من التحميلات', _addFromDownloads),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = ref.watch(collectionsProvider);
    final downloads = ref.watch(downloadsProvider);
    Collection? c;
    for (final x in all) {
      if (x.id == widget.collectionId) c = x;
    }
    if (c == null) {
      return Scaffold(
        body: Column(children: [
          PanelHeader(title: 'مجموعة', leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context))),
          const Expanded(child: EmptyState(icon: Icons.folder_off_rounded, title: 'المجموعة اتحذفت', subtitle: '')),
        ]),
      );
    }
    final col = c;
    final notifier = ref.read(collectionsProvider.notifier);
    final last = col.lastItem;
    final lastFile = last == null ? null : _fileFor(downloads, last);

    return Scaffold(
      body: Column(children: [
        PanelHeader(
          title: col.name,
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context)),
          trailing: PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (a) async {
              if (a == 'rename') {
                final name = await _askText(context, 'اسم المجموعة', initial: col.name);
                if (name != null) notifier.rename(col.id, name);
              } else if (a == 'delete') {
                notifier.remove(col.id);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('تغيير الاسم')),
              PopupMenuItem(value: 'delete', child: Text('حذف المجموعة')),
            ],
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.md, 0),
          child: Row(children: [
            Expanded(child: VkButton(label: 'إضافة', icon: Icons.add_rounded, mode: VkButtonMode.secondary, onPressed: _addMenu)),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: VkButton(label: 'تحميل الناقص', icon: Icons.download_rounded, mode: VkButtonMode.secondary, onPressed: () => _downloadMissing(col)),
            ),
          ]),
        ),
        if (last != null && lastFile != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.md, 0),
            child: Material(
              color: vk.primary,
              borderRadius: BorderRadius.circular(Rd.xl),
              child: InkWell(
                borderRadius: BorderRadius.circular(Rd.xl),
                onTap: () => _play(col, last, lastFile),
                child: Padding(
                  padding: const EdgeInsets.all(Sp.md),
                  child: Row(children: [
                    const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 36),
                    const SizedBox(width: Sp.md),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('كمّل من آخر دقيقة', style: context.tt.labelLarge?.copyWith(color: Colors.white)),
                        Text(
                          last.positionMs > 0 ? '${last.title} · ${fmtDuration(last.positionMs ~/ 1000)}' : last.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.bodySmall?.copyWith(color: Colors.white70),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        Expanded(
          child: col.items.isEmpty
              ? const EmptyState(
                  icon: Icons.playlist_add_rounded,
                  title: 'المجموعة فاضية',
                  subtitle: 'اضغط «إضافة» وحط روابط أو قائمة تشغيل أو ملفات حمّلتها قبل كده.',
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl),
                  buildDefaultDragHandles: false,
                  itemCount: col.items.length,
                  onReorder: (a, b) => notifier.reorder(col.id, a, b),
                  itemBuilder: (context, i) {
                    final it = col.items[i];
                    final file = _fileFor(downloads, it);
                    return Material(
                      key: ValueKey(it.id),
                      color: vk.surface,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        InkWell(
                          onTap: () {
                            if (file != null) {
                              _play(col, it, file);
                            } else {
                              _downloadOne(it);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm),
                            child: Row(children: [
                              ReorderableDragStartListener(
                                index: i,
                                child: Padding(
                                  padding: const EdgeInsets.all(Sp.sm),
                                  child: Icon(Icons.drag_indicator_rounded, color: vk.textSecondary),
                                ),
                              ),
                              MediaThumb(url: it.thumbnail, width: 84, height: 48, audio: file?.audio ?? false),
                              const SizedBox(width: Sp.md),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${i + 1}. ${it.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                                  const SizedBox(height: 2),
                                  Text(
                                    file == null
                                        ? 'غير محمّل · اضغط للتحميل'
                                        : (it.positionMs > 0 ? 'محمّل · وقفت عند ${fmtDuration(it.positionMs ~/ 1000)}' : 'محمّل · جاهز للتشغيل'),
                                    style: context.tt.bodySmall?.copyWith(color: file == null ? vk.textSecondary : vk.success),
                                  ),
                                  if (file != null && it.watched > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: LinearProgressIndicator(value: it.watched, minHeight: 3, backgroundColor: vk.surfaceAlt, color: vk.primary),
                                      ),
                                    ),
                                ]),
                              ),
                              Icon(file == null ? Icons.download_rounded : Icons.play_arrow_rounded, color: vk.primary),
                              IconButton(
                                icon: Icon(Icons.close_rounded, color: vk.textSecondary, size: 20),
                                onPressed: () => notifier.removeItem(col.id, it.id),
                              ),
                            ]),
                          ),
                        ),
                        Divider(height: 0.5, thickness: 0.5, color: vk.separator),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
