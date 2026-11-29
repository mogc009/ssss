import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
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
  Object? _err;
  List<SearchItem> _items = const [];

  static const _suggestions = ['أغاني حديثة', 'قرآن كريم', 'مباريات اليوم', 'مسلسلات رمضان', 'دروس برمجة', 'كوميديا'];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go([String? preset]) async {
    if (preset != null) _c.text = preset;
    final q = _c.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    final link=extractMediaLink(q);
    if (link!=null) {
      showFormatSheet(context, link);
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
      setState(() => _err = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Column(children: [
      const PanelHeader(title: 'بحث'),
      Container(
        color: vk.surface,
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
        child: Column(children: [
          TextField(
            controller: _c,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            style: context.tt.bodyLarge,
            decoration: InputDecoration(
              hintText: 'ابحث عن فيديو أو أغنية، أو الصق رابط',
              hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textSecondary),
              prefixIcon: Icon(Icons.search_rounded, color: vk.textSecondary),
              filled: true,
              fillColor: vk.surfaceAlt,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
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
          VkSkeleton(width: 120, height: 68, radius: Rd.lg),
          SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              VkSkeleton(height: 14),
              SizedBox(height: 8),
              VkSkeleton(width: 90, height: 12),
            ]),
          ),
        ]),
      );
    }
    if (_err != null) {
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: friendlyError(_err!),
        subtitle: rawError(_err!).length > 220 ? rawError(_err!).substring(0, 220) : rawError(_err!),
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _go()),
      );
    }
    if (!_searched) {
      return ListView(padding: const EdgeInsets.only(top: Sp.lg), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Text('اقتراحات', style: context.tt.titleMedium),
        ),
        const SizedBox(height: Sp.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (final s in _suggestions) VkChip(label: s, icon: Icons.trending_up_rounded, onTap: () => _go(s)),
          ]),
        ),
      ]);
    }
    if (_items.isEmpty) {
      return const EmptyState(icon: Icons.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    }
    return ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.lg), children: [
      VkGroup(children: [
        for (final it in _items)
          VkCell(
            leading: MediaThumb(url: it.thumbnail, badge: fmtDuration(it.duration).isEmpty ? null : fmtDuration(it.duration)),
            title: it.title,
            subtitle: it.uploader,
            onTap: () => showFormatSheet(context, it.url),
            trailing: Icon(Icons.download_rounded, color: vk.primary),
          ),
      ]),
    ]);
  }
}
