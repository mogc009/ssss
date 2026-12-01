import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../collections/collections_screen.dart';
import '../downloads/downloads_provider.dart';
import '../vault/vault_screen.dart';
import '../whatsapp/status_screen.dart';

/// Library of everything downloaded: search, sort, list/grid, multi-select, delete, info, open elsewhere.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  static const _native = MethodChannel('vidora/engine');
  int _tab = 0; // 0 all, 1 video, 2 music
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

  List<DownloadItem> _files(List<DownloadItem> all) {
    var l = all.where((d) => d.status == DlStatus.done && d.path != null).toList();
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
    return l;
  }

  Future<void> _play(DownloadItem d, List<DownloadItem> shown) {
    final queue = [
      for (final x in shown)
        if (x.audio == d.audio) {'uri': x.path!, 'title': x.title},
    ];
    return _native.invokeMethod('play', {'uri': d.path, 'audio': d.audio, 'queue': queue});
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

  Widget _menu(DownloadItem d) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert_rounded, color: context.vk.textTertiary),
      onSelected: (a) {
        switch (a) {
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
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'open', child: Text('فتح بتطبيق آخر')),
        PopupMenuItem(value: 'collection', child: Text('إضافة إلى مجموعة')),
        PopupMenuItem(value: 'info', child: Text('معلومات الملف')),
        PopupMenuItem(value: 'delete', child: Text('حذف')),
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
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_sel.clear)),
                Expanded(child: Text('${_sel.length} محدد', style: context.tt.titleMedium)),
                IconButton(
                  tooltip: 'تحديد الكل',
                  icon: const Icon(Icons.select_all_rounded),
                  onPressed: () => setState(() => _sel.addAll(files.map((e) => e.id))),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: Icon(Icons.delete_outline_rounded, color: vk.danger),
                  onPressed: () => _delete(files.where((f) => _sel.contains(f.id)).toList()),
                ),
              ]),
            )
          : PanelHeader(
              title: 'المكتبة',
              leading: IconButton(
                icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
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
                icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded),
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
                  decoration: InputDecoration(hintText: 'ابحث في المكتبة', prefixIcon: Icon(Icons.search_rounded, color: vk.textTertiary)),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      VkTabs(labels: const ['الكل', 'فيديو', 'موسيقى'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm), children: [
          VkChip(label: 'مجموعاتي', icon: Icons.video_library_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectionsScreen()))),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'حالات واتساب', icon: Icons.chat_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatusScreen()))),
          const SizedBox(width: Sp.sm),
          VkChip(label: 'الخزنة', icon: Icons.lock_outline_rounded, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen()))),
          const SizedBox(width: Sp.sm),
          PopupMenuButton<int>(
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('الأحدث أولًا')),
              PopupMenuItem(value: 1, child: Text('الأقدم أولًا')),
              PopupMenuItem(value: 2, child: Text('الاسم')),
            ],
            child: IgnorePointer(child: VkChip(label: const ['الأحدث', 'الأقدم', 'الاسم'][_sort], icon: Icons.sort_rounded, selected: true, onTap: () {})),
          ),
        ]),
      ),
      Expanded(
        child: files.isEmpty
            ? EmptyState(
                icon: Icons.folder_open_rounded,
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
                                MediaThumb(url: d.thumbnail, width: double.infinity, height: double.infinity, audio: d.audio),
                                if (on) Container(color: vk.primary.withAlpha(110)),
                                if (on) Center(child: Icon(Icons.check_circle_rounded, color: vk.onPrimary, size: 36)),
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
                            MediaThumb(url: d.thumbnail, width: 96, height: 54, audio: d.audio),
                            const SizedBox(width: Sp.md),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                                const SizedBox(height: 2),
                                Text('${d.audio ? 'صوت' : 'فيديو'} · ${d.label}', style: context.tt.bodySmall),
                              ]),
                            ),
                            if (selecting)
                              Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: on ? vk.accent : vk.textTertiary)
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
