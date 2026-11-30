import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  final _focus = FocusNode();
  bool _soundcloud = false;
  bool _loading = false;
  bool _searched = false;
  Object? _err;
  List<SearchItem> _items = const [];
  List<String> _suggest = const [];
  List<String> _recent = const [];
  Timer? _debounce;
  int _token = 0;
  int _suggestToken = 0;

  static const _defaults = ['أغاني حديثة', 'قرآن كريم', 'مباريات اليوم', 'مسلسلات رمضان', 'دروس برمجة', 'كوميديا'];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    _loadRecent();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => _recent = p.getStringList('recent_searches') ?? const []);
  }

  Future<void> _remember(String q) async {
    final list = [q, ..._recent.where((e) => e != q)].take(10).toList();
    setState(() => _recent = list);
    (await SharedPreferences.getInstance()).setStringList('recent_searches', list);
  }

  Future<void> _clearRecent() async {
    setState(() => _recent = const []);
    (await SharedPreferences.getInstance()).remove('recent_searches');
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty || extractMediaLink(q) != null) {
      setState(() => _suggest = const []);
      return;
    }
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final t = ++_suggestToken;
      final r = await Engine.suggest(q);
      if (mounted && t == _suggestToken) setState(() => _suggest = r);
    });
  }

  Future<void> _go([String? preset]) async {
    if (preset != null) {
      _c.text = preset;
      _c.selection = TextSelection.collapsed(offset: preset.length);
    }
    final q = _c.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    _debounce?.cancel();
    setState(() => _suggest = const []);
    final link = extractMediaLink(q);
    if (link != null) {
      showFormatSheet(context, link);
      return;
    }
    final token = ++_token;
    setState(() {
      _loading = true;
      _err = null;
      _searched = true;
    });
    _remember(q);
    try {
      final r = await Engine.searchWeb(q, soundcloud: _soundcloud);
      if (!mounted || token != _token) return;
      setState(() => _items = r);
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() => _err = e);
    } finally {
      if (mounted && token == _token) setState(() => _loading = false);
    }
  }

  void _setSource(bool sc) {
    if (_soundcloud == sc) return;
    setState(() => _soundcloud = sc);
    if (_searched && _c.text.trim().isNotEmpty) _go();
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
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            onChanged: _onChanged,
            style: context.tt.bodyLarge,
            decoration: InputDecoration(
              hintText: 'ابحث عن فيديو أو أغنية، أو الصق رابط',
              hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textSecondary),
              prefixIcon: Icon(Icons.search_rounded, color: vk.textSecondary),
              suffixIcon: _c.text.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.close_rounded, color: vk.textSecondary),
                      onPressed: () {
                        _c.clear();
                        _onChanged('');
                        setState(() {
                          _searched = false;
                          _items = const [];
                        });
                        _focus.requestFocus();
                      },
                    ),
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
              VkChip(label: 'YouTube', icon: Icons.smart_display_rounded, selected: !_soundcloud, onTap: () => _setSource(false)),
              VkChip(label: 'SoundCloud', icon: Icons.graphic_eq_rounded, selected: _soundcloud, onTap: () => _setSource(true)),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: KeyedSubtree(key: ValueKey(_stateKey()), child: _body(vk)),
        ),
      ),
    ]);
  }

  String _stateKey() {
    if (_showSuggestions) return 'sug';
    if (_loading) return 'load';
    if (_err != null) return 'err';
    if (!_searched) return 'home';
    return 'res${_items.length}';
  }

  bool get _showSuggestions => _focus.hasFocus && _c.text.trim().isNotEmpty && _suggest.isNotEmpty;

  Widget _body(VkTokens vk) {
    if (_showSuggestions) {
      return ListView(padding: const EdgeInsets.only(top: Sp.sm), children: [
        for (final s in _suggest)
          ListTile(
            dense: true,
            leading: Icon(Icons.search_rounded, color: vk.textSecondary),
            title: Text(s),
            trailing: IconButton(
              icon: Icon(Icons.north_west_rounded, size: 18, color: vk.textSecondary),
              onPressed: () {
                _c.text = s;
                _c.selection = TextSelection.collapsed(offset: s.length);
                _onChanged(s);
              },
            ),
            onTap: () => _go(s),
          ),
      ]);
    }
    if (_loading) {
      return ListView.separated(
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 7,
        separatorBuilder: (_, __) => const SizedBox(height: Sp.md),
        itemBuilder: (_, __) => const Row(children: [
          VkSkeleton(width: 128, height: 72, radius: Rd.lg),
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
      final raw = rawError(_err!);
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: friendlyError(_err!),
        subtitle: raw.length > 220 ? raw.substring(0, 220) : raw,
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _go()),
      );
    }
    if (!_searched) {
      return ListView(padding: const EdgeInsets.only(top: Sp.lg), children: [
        if (_recent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
            child: Row(children: [
              Expanded(child: Text('عمليات البحث الأخيرة', style: context.tt.titleMedium)),
              TextButton(onPressed: _clearRecent, child: const Text('مسح')),
            ]),
          ),
          for (final r in _recent.take(5))
            ListTile(
              dense: true,
              leading: Icon(Icons.history_rounded, color: vk.textSecondary),
              title: Text(r),
              onTap: () => _go(r),
            ),
          const SizedBox(height: Sp.lg),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Text('اقتراحات', style: context.tt.titleMedium),
        ),
        const SizedBox(height: Sp.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (final s in _defaults) VkChip(label: s, icon: Icons.trending_up_rounded, onTap: () => _go(s)),
          ]),
        ),
      ]);
    }
    if (_items.isEmpty) {
      return const EmptyState(icon: Icons.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: Sp.xs, bottom: Sp.xl),
      itemCount: _items.length,
      itemBuilder: (context, i) {
        final it = _items[i];
        final d = fmtDuration(it.duration);
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 200 + (i < 8 ? i : 8) * 35),
          curve: Curves.easeOutCubic,
          builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child)),
          child: InkWell(
            onTap: () => showFormatSheet(context, it.url, seed: it),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.sm),
              child: Row(children: [
                MediaThumb(url: it.thumbnail, width: 128, height: 72, badge: d.isEmpty ? null : d),
                const SizedBox(width: Sp.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
                    if (it.uploader != null) ...[
                      const SizedBox(height: 4),
                      Text(it.uploader!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                    ],
                  ]),
                ),
                IconButton(
                  icon: Icon(Icons.download_rounded, color: vk.primary),
                  onPressed: () => showFormatSheet(context, it.url, seed: it),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
