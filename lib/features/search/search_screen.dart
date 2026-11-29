import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _c = TextEditingController();
  String _src = 'ytsearch';
  bool _loading = false;
  bool _searched = false;
  String? _err;
  List<SearchItem> _items = const [];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final q = _c.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (q.startsWith('http')) {
      showFormatSheet(context, q);
      return;
    }
    setState(() {
      _loading = true;
      _err = null;
      _searched = true;
    });
    try {
      final r = await Engine.search('${_src}20:$q');
      if (!mounted) return;
      setState(() => _items = r);
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Column(children: [
      Container(
        color: vk.surface,
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
        child: Column(children: [
          TextField(
            controller: _c,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(
              hintText: 'ابحث عن فيديو أو أغنية أو الصق رابط',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: vk.surfaceAlt,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: Sp.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(spacing: Sp.sm, children: [
              VkChip(label: 'YouTube', icon: Icons.smart_display_rounded, selected: _src == 'ytsearch', onTap: () => setState(() => _src = 'ytsearch')),
              VkChip(label: 'SoundCloud', icon: Icons.graphic_eq_rounded, selected: _src == 'scsearch', onTap: () => setState(() => _src = 'scsearch')),
            ]),
          ),
        ]),
      ),
      Expanded(child: _body(vk)),
    ]);
  }

  Widget _body(VkTokens vk) {
    if (_loading) {
      return ListView.separated(
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: Sp.md),
        itemBuilder: (_, __) => const Row(children: [
          VkSkeleton(width: 120, height: 68, radius: Rd.md),
          SizedBox(width: Sp.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            VkSkeleton(height: 14),
            SizedBox(height: 8),
            VkSkeleton(width: 90, height: 12),
          ])),
        ]),
      );
    }
    if (_err != null) {
      return EmptyState(icon: Icons.wifi_off_rounded, title: 'تعذر البحث', subtitle: _err!.length > 160 ? _err!.substring(0, 160) : _err!);
    }
    if (!_searched) {
      return const EmptyState(icon: Icons.travel_explore_rounded, title: 'ابحث عن أي حاجة', subtitle: 'اكتب اسم الفيديو أو الأغنية، أو الصق رابط مباشر من أي موقع.');
    }
    if (_items.isEmpty) {
      return const EmptyState(icon: Icons.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    }
    return ListView.separated(
      padding: const EdgeInsets.all(Sp.lg),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const SizedBox(height: Sp.sm),
      itemBuilder: (context, i) {
        final it = _items[i];
        final dur = fmtDuration(it.duration);
        return VkCard(
          padding: const EdgeInsets.all(Sp.sm),
          onTap: () => showFormatSheet(context, it.url),
          child: Row(children: [
            MediaThumb(url: it.thumbnail, badge: dur.isEmpty ? null : dur),
            const SizedBox(width: Sp.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (it.uploader != null)
                  Text(it.uploader!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              ]),
            ),
            Icon(Icons.download_rounded, color: vk.primary),
          ]),
        );
      },
    );
  }
}
