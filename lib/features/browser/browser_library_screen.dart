import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'browser_store.dart';

/// The browser's bookmarks and history in one place: search, open, remove.
class BrowserLibraryScreen extends StatefulWidget {
  final BrowserStore store;
  final ValueChanged<String> onOpen;
  const BrowserLibraryScreen({super.key, required this.store, required this.onOpen});
  @override
  State<BrowserLibraryScreen> createState() => _BrowserLibraryScreenState();
}

/// Entries whose title or address contains [query] (case-insensitive); everything when the query is empty.
List<WebEntry> filterWebEntries(List<WebEntry> list, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return list;
  return list.where((e) => e.title.toLowerCase().contains(q) || e.url.toLowerCase().contains(q)).toList();
}

class _BrowserLibraryScreenState extends State<BrowserLibraryScreen> {
  int _tab = 0; // 0 bookmarks, 1 history
  String _query = '';

  BrowserStore get _s => widget.store;

  Future<void> _clearHistory() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح سجل التصفح؟'),
        content: const Text('هتتمسح كل الصفحات اللي زرتها. المحفوظات مش هتتأثر.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    await _s.clearHistory();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final list = filterWebEntries(_tab == 0 ? _s.bookmarks : _s.history, _query);
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        PanelHeader(
          title: 'الإشارات والسجل',
          leading: IconButton(icon: const Ico(VI.arrow_back_rounded, size: 20), onPressed: () => Navigator.pop(context)),
          trailing: _tab == 1 && _s.history.isNotEmpty ? IconButton(tooltip: 'مسح السجل', icon: const Ico(VI.delete_outline_rounded, size: 20), onPressed: _clearHistory) : null,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xs),
          child: Row(children: [
            for (final (i, label) in const ['الإشارات', 'السجل'].indexed) ...[
              if (i > 0) const SizedBox(width: Sp.sm),
              ChoiceChip(label: Text(label), selected: _tab == i, onSelected: (_) => setState(() => _tab = i)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.lg, Sp.xs),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'ابحث في ${_tab == 0 ? 'الإشارات' : 'السجل'}',
              prefixIcon: const Padding(padding: EdgeInsets.all(10), child: Ico(VI.search_rounded, size: 18)),
              prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 36),
              filled: true,
              fillColor: vk.surfaceAlt,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? EmptyState(
                  icon: _tab == 0 ? VI.bookmark_rounded : VI.history_rounded,
                  title: _query.isEmpty ? (_tab == 0 ? 'مفيش إشارات لسه' : 'السجل فاضي') : 'مفيش نتائج',
                  subtitle: _query.isEmpty && _tab == 0 ? 'اضغط النجمة في شريط العنوان لحفظ أي صفحة.' : 'جرّب كلمات تانية.',
                )
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final e = list[i];
                    return ListTile(
                      dense: true,
                      leading: Ico(_tab == 0 ? VI.bookmark_rounded : VI.history_rounded, color: vk.textSecondary, size: 20),
                      title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(e.url, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                      trailing: IconButton(
                        tooltip: 'حذف',
                        icon: Ico(VI.close_rounded, size: 18, color: vk.textSecondary),
                        onPressed: () async {
                          if (_tab == 0) {
                            await _s.removeBookmark(e.url);
                          } else {
                            await _s.removeHistory(e.url);
                          }
                          if (mounted) setState(() {});
                        },
                      ),
                      onTap: () => widget.onOpen(e.url),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
