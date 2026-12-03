import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/player/play.dart';
import '../../core/player/listen_history.dart';
import '../../core/player/watch_history.dart';
import '../player/listen.dart';
import '../youtube/yt_api.dart';
import '../youtube/yt_watch_screen.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../collections/collections_screen.dart';
import '../downloads/downloads_provider.dart';
import '../media_manager/media_manager_screen.dart';
import '../media_tools/rename_dialog.dart';
import '../media_tools/ringtone_sheet.dart';
import '../media_tools/share_sheet.dart';
import '../media_tools/trim_sheet.dart';
import '../media_tools/convert_sheet.dart';
import '../player/listen_history_view.dart';
import '../vault/vault_screen.dart';
import '../whatsapp/status_screen.dart';
import 'library_thumbnail.dart';

/// Library of everything downloaded: search, sort, list/grid, multi-select, delete, info, open elsewhere.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _tab = 0; // 0 all, 1 video, 2 music, 3 listening history
  int _sort = 0; // 0 newest, 1 oldest, 2 name
  bool _grid = false;
  bool _searching = false;
  String _query = '';
  final _sel = <String>{};
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<DownloadItem>? _lastSource;
  List<DownloadItem> _visible = const [];
  (int, int, String)? _lastFilter;

  List<DownloadItem> _files(List<DownloadItem> all) {
    final filter = (_tab, _sort, _query);
    if (identical(_lastSource, all) && _lastFilter == filter) return _visible;
    _lastSource = all;
    _lastFilter = filter;
    var l = all.where((d) => !d.isFile && d.status == DlStatus.done && d.path != null).toList();
    if (_tab == 1) l = l.where((d) => !d.audio).toList();
    if (_tab == 2) l = l.where((d) => d.audio).toList();
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) l = l.where((d) => d.title.toLowerCase().contains(q)).toList();
    switch (_sort) {
      case 1:
        l.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 2:
        l.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      default:
        l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return _visible = l;
  }

  Future<void> _play(DownloadItem d, List<DownloadItem> shown) {
    final queue = <Map<String, String>>[
      for (final x in shown)
        if (x.audio == d.audio) {'uri': x.path!, 'title': x.title},
    ];
    return playMedia(uri: d.path!, audio: d.audio, queue: queue);
  }

  Future<void> _continue(List<DownloadItem> files) async {
    final w = await WatchHistory.read();
    await ListenHistory.init();
    if (!mounted) return;
    final listens = ListenHistory.items.value;
    final conversions = files.where((d) => d.status == DlStatus.done && d.path != null &&
        (d.label == 'تحويل' || d.label == 'ضغط')).toList()..sort((a,b) => b.createdAt.compareTo(a.createdAt));
    await showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (sheet) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('كمّل من مكانك')),
        if (w != null && w['id'] is String) ListTile(leading: const Icon(Icons.ondemand_video),
          title: Text(w['title']?.toString() ?? ''), subtitle: const Text('آخر فيديو'),
          onTap: () {
            Navigator.pop(sheet);
            final video = YtVideo(w['id'] as String, w['title']?.toString() ?? '', '', '', '', '', 0, '');
            Navigator.push(context, MaterialPageRoute(builder: (_) => YtWatchScreen(video: video, start: Duration(milliseconds: w['ms'] as int? ?? 0))));
          }),
        if (listens.isNotEmpty) ListTile(leading: const Icon(Icons.headphones), title: Text(listens.first.title),
          subtitle: const Text('آخر استماع'), onTap: () async {
            Navigator.pop(sheet);
            try {
              final entry = listens.first;
              final info = await startListening(entry.url, startMs: entry.positionMs);
              if (info != null) await showMusicPlayerWhenReady(entry.url);
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر استكمال الصوت')));
            }
          }),
        for (final d in conversions.take(5)) ListTile(leading: Icon(d.audio ? Icons.audiotrack : Icons.movie),
          title: Text(d.title), subtitle: const Text('ملف محوّل'), onTap: () { Navigator.pop(sheet); _play(d, [d]); }),
        if (w == null && listens.isEmpty && conversions.isEmpty) const ListTile(subtitle: Text('الفيديوهات والصوت والتحويلات الأخيرة هتظهر هنا')),
      ]),
    ));
  }

  void _toggle(String id) => setState(() => _sel.contains(id) ? _sel.remove(id) : _sel.add(id));

  Future<void> _delete(List<DownloadItem> items) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(items.length == 1 ? 'حذف الملف؟' : 'حذف ${items.length} ملف؟'),
        content: const Text('هيتحذف الملف من الجهاز نهائيًا.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.vk.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = ref.read(downloadsProvider.notifier);
    for (final d in items) {
      await n.remove(d, deleteFile: true);
    }
    if (mounted) setState(_sel.clear);
  }

  void _info(DownloadItem d) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('معلومات الملف'),
        content: SingleChildScrollView(
          child: SelectableText(
            'العنوان: ${d.title}\nالنوع: ${d.audio ? 'صوت' : 'فيديو'}\nالجودة: ${d.label}\nالمصدر: ${d.url}\nالمسار: ${d.path}',
            style: ctx.tt.bodyMedium,
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
      ),
    );
  }

  void _share(List<DownloadItem> items) {
    final paths = [for (final d in items) if (d.path != null) d.path!];
    if (paths.isEmpty) return;
    final one = items.length == 1 ? items.first : null;
    showShareSheet(
      context,
      paths: paths,
      title: one?.title ?? '${paths.length} ملف',
      audio: items.every((d) => d.audio),
      thumbnail: one?.thumbnail,
      bytes: items.fold<int>(0, (a, d) => a + d.bytes),
    );
  }

  Widget _menu(DownloadItem d, {Color? color}) {
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      icon: Ico(VI.more_vert_rounded, size: 20, color: color ?? context.vk.textTertiary),
      onSelected: (a) {
        switch (a) {
          case 'share':
            _share([d]);
            break;
          case 'queue':
            enqueueAudio([{'uri': d.path!, 'title': d.title}]);
            break;
          case 'next':
            playNext([{'uri': d.path!, 'title': d.title}]);
            break;
          case 'rename':
            renameDownload(context, ref, d);
            break;
          case 'trim':
            showTrimSheet(context, path: d.path!, isVideo: !d.audio, title: d.title);
            break;
          case 'ringtone':
            showRingtoneSheet(context, path: d.path!, title: d.title);
            break;
          case 'convert':
            showConvertSheet(context, path: d.path!, isVideo: !d.audio, title: d.title);
            break;
          case 'open':
            ref.read(downloadsProvider.notifier).openExternally(d);
            break;
          case 'collection':
            showAddToCollection(context, ref, title: d.title, url: d.url, thumbnail: d.thumbnail);
            break;
          case 'info':
            _info(d);
            break;
          case 'delete':
            _delete([d]);
            break;
        }
      },
      itemBuilder: (_) => [
        if (d.audio) const PopupMenuItem(value: 'next', child: Text('تشغيل التالي')),
        if (d.audio) const PopupMenuItem(value: 'queue', child: Text('إضافة لقائمة التشغيل')),
        const PopupMenuItem(value: 'share', child: Text('مشاركة')),
        const PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
        const PopupMenuItem(value: 'trim', child: Text('قص')),
        const PopupMenuItem(value: 'convert', child: Text('تحويل / ضغط')),
        const PopupMenuItem(value: 'ringtone', child: Text('تعيين كنغمة رنين')),
        const PopupMenuItem(value: 'open', child: Text('فتح بتطبيق آخر')),
        const PopupMenuItem(value: 'collection', child: Text('إضافة إلى مجموعة')),
        const PopupMenuItem(value: 'info', child: Text('معلومات الملف')),
        const PopupMenuItem(value: 'delete', child: Text('حذف')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = ref.watch(downloadsProvider);
    final files = _files(all);
    final selecting = _sel.isNotEmpty;

    return Column(children: [
      selecting
          ? Container(
              padding: EdgeInsets.fromLTRB(Sp.xs, MediaQuery.of(context).padding.top, Sp.xs, 0),
              height: 56 + MediaQuery.of(context).padding.top,
              color: vk.surface,
              child: Row(children: [
                IconButton(icon: const Ico(VI.close_rounded), onPressed: () => setState(_sel.clear)),
                Expanded(child: Text('${_sel.length} محدد', style: context.tt.titleMedium)),
                IconButton(
                  tooltip: 'تحديد الكل',
                  icon: const Ico(VI.select_all_rounded),
                  onPressed: () => setState(() => _sel.addAll(files.map((e) => e.id))),
                ),
                IconButton(
                  tooltip: 'مشاركة',
                  icon: const Ico(VI.share_rounded),
                  onPressed: () => _share(files.where((f) => _sel.contains(f.id)).toList()),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: Ico(VI.delete_outline_rounded, color: vk.danger),
                  onPressed: () => _delete(files.where((f) => _sel.contains(f.id)).toList()),
                ),
              ]),
            )
          : PanelHeader(
              title: 'المكتبة',
              leading: IconButton(
                icon: Ico(_searching ? VI.close_rounded : VI.search_rounded),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) {
                    _query = '';
                    _search.clear();
                  }
                }),
              ),
              trailing: IconButton(
                tooltip: _grid ? 'عرض قائمة' : 'عرض شبكة',
                icon: Ico(_grid ? VI.view_list_rounded : VI.grid_view_rounded),
                onPressed: () => setState(() => _grid = !_grid),
              ),
            ),
      AnimatedSize(
        duration: Mo.tab,
        child: _searching
            ? Padding(
                padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, 0),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(hintText: 'ابحث في المكتبة', prefixIcon: Ico(VI.search_rounded, color: vk.textTertiary)),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      VkTabs(labels: const ['الكل', 'فيديو', 'موسيقى', 'الاستماع'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm), children: [
          VkChip(label: 'كمّل من مكانك', icon: VI.play_circle_fill_rounded, onTap: () => _continue(all)),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'ملفات الجهاز', icon: VI.smartphone_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MediaManagerScreen()))),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'مجموعاتي', icon: VI.video_library_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectionsScreen()))),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'حالات واتساب', icon: VI.chat_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatusScreen()))),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'الخزنة', icon: VI.lock_outline_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen()))),
          const SizedBox(width: Sp.sm),
          PopupMenuButton<int>(
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('الأحدث أولًا')),
              PopupMenuItem(value: 1, child: Text('الأقدم أولًا')),
              PopupMenuItem(value: 2, child: Text('الاسم')),
            ],
            child: IgnorePointer(child: VkChip(label: const ['الأحدث', 'الأقدم', 'الاسم'][_sort], icon: VI.sort_rounded, selected: true, onTap: () {})),
          ),
        ]),
      ),
      Expanded(
        child: _tab == 3
            ? ListenHistoryList(query: _query)
            : files.isEmpty
            ? EmptyState(
                icon: VI.folder_open_rounded,
                title: _query.isNotEmpty ? 'مفيش نتائج' : 'المكتبة فاضية',
                subtitle: _query.isNotEmpty ? 'جرب كلمات تانية.' : 'الفيديوهات والأغاني اللي تحمّلها هتظهر هنا.',
              )
            : _grid
                ? GridView.builder(
                    padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.xl),
                    itemCount: files.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: Sp.md, crossAxisSpacing: Sp.md, childAspectRatio: 1.1),
                    itemBuilder: (_, i) {
                      final d = files[i];
                      final on = _sel.contains(d.id);
                      return GestureDetector(
                        key: ValueKey(d.id),
                        onTap: () => selecting ? _toggle(d.id) : _play(d, files),
                        onLongPress: () => _toggle(d.id),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(Rd.md),
                              child: Stack(fit: StackFit.expand, children: [
                                LibraryThumbnail(file: d, width: double.infinity, height: double.infinity),
                                if (on) Container(color: vk.primary.withAlpha(110)),
                                if (on) Center(child: Ico(VI.check_circle_rounded, color: vk.onPrimary, size: 22)),
                                if (!selecting)
                                  PositionedDirectional(
                                    top: 4,
                                    end: 4,
                                    child: Container(
                                      width: 32,
                                      height: 32,
                                      decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                      child: _menu(d, color: Colors.white),
                                    ),
                                  ),
                              ]),
                            ),
                          ),
                          const SizedBox(height: Sp.xs),
                          Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium),
                        ]),
                      );
                    },
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: Sp.xl),
                    itemCount: files.length,
                    itemBuilder: (_, i) {
                      final d = files[i];
                      final on = _sel.contains(d.id);
                      return InkWell(
                        key: ValueKey(d.id),
                        onTap: () => selecting ? _toggle(d.id) : _play(d, files),
                        onLongPress: () => _toggle(d.id),
                        child: AnimatedContainer(
                          duration: Mo.toggle,
                          color: on ? vk.primaryTint : Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
                          child: Row(children: [
                            LibraryThumbnail(file: d, width: 96, height: 54),
                            const SizedBox(width: Sp.md),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                                const SizedBox(height: 2),
                                Text('${d.audio ? 'صوت' : 'فيديو'} · ${d.label}', style: context.tt.bodySmall),
                              ]),
                            ),
                            if (selecting)
                              Ico(on ? VI.check_circle_rounded : VI.radio_button_unchecked_rounded, color: on ? vk.accent : vk.textTertiary)
                            else
                              _menu(d),
                          ]),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }
}
