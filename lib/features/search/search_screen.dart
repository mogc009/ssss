import '../../core/engine/media_search_request.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/ui_kit.dart';
import '../browser/browser_screen.dart';
import '../browser/site_profiles.dart';
import '../formats/format_sheet.dart';
import '../youtube/yt_api.dart';
import '../youtube/yt_shorts_screen.dart';
import 'result_tile.dart';
import 'search_cache.dart';
import 'yt_search_results.dart';

/// Another tab can ask the search page to look something up.
final ValueNotifier<String?> searchRequest = ValueNotifier<String?>(null);
void openSearch(String query) => searchRequest.value = query;

/// One box for everything: type words to search, paste a media link to download it,
/// or type a site address to open it in the in-app browser.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  bool _loading = false;
  bool _searched = false;
  Object? _err;
  List<SearchItem> _items = const [];
  // YouTube-style results (chips + sections); null -> the plain list below (other engines / fallback)
  YtPage? _yt;
  String _ytQuery = '';
  List<String> _suggest = const [];
  List<String> _recent = const [];
  Timer? _debounce;
  static const _recentKey = 'recent_searches';
  late final Future<SharedPreferences> _preferences;
  SearchCache? _cache;
  MediaSearchRequest? _request;
  HttpClient? _suggestionsHttp;
  String _activeQuery = '';
  int _suggestToken = 0;

  static const _defaults = ['أغاني حديثة', 'قرآن كريم', 'مباريات اليوم', 'مسلسلات رمضان', 'دروس برمجة', 'كوميديا'];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    _preferences = SharedPreferences.getInstance();
    unawaited(_loadRecent());
    searchRequest.addListener(_onSearchRequest);
    YtApi.signedIn.addListener(_onSessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSearchRequest());
  }

  void _onSearchRequest() {
    final q = searchRequest.value;
    if (q == null || !mounted) return;
    searchRequest.value = null;
    _go(q);
  }

  void _onSessionChanged() {
    setState(() {
      _cancelSearch();
      _searched = false;
      _activeQuery = '';
      _setResults(CachedSearchPage());
      _err = null;
    });
  }

  @override
  void dispose() {
    _cancelSuggestions();
    _request?.cancel();
    searchRequest.removeListener(_onSearchRequest);
    YtApi.signedIn.removeListener(_onSessionChanged);
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final prefs = await _preferences;
      if (!mounted) return;
      setState(() {
        _recent = prefs.getStringList(_recentKey) ?? const [];
        _cache = SearchCache(prefs);
        final cached = _loading && !YtApi.signedIn.value ? _cache!.lookup(_activeQuery) : null;
        if (cached != null) _setResults(cached);
      });
    } catch (_) {
      // Search still works when device storage is unavailable.
    }
  }

  Future<void> _remember(String q) async {
    try {
      final prefs = await _preferences;
      if (!mounted) return;
      final key = SearchCache.key(q);
      final list = [q, ..._recent.where((e) => SearchCache.key(e) != key)].take(10).toList();
      setState(() => _recent = list);
      await prefs.setStringList(_recentKey, list);
    } catch (_) {}
  }

  Future<void> _clearRecent() async {
    setState(() => _recent = const []);
    await _cache?.clear();
    await (await _preferences).remove(_recentKey);
  }

  void _cancelSuggestions() {
    _suggestToken++;
    _debounce?.cancel();
    _suggestionsHttp?.close(force: true);
    _suggestionsHttp = null;
  }

  void _cancelSearch() {
    _request?.cancel();
    _request = null;
    _loading = false;
  }

  bool _looksLikeSite(String q) => !q.contains(' ') && RegExp(r'^[\w-]+(\.[\w-]+)+(/.*)?$').hasMatch(q);

  void _onChanged(String value) {
    _cancelSuggestions();
    final q = value.trim();
    final key = SearchCache.key(q);
    final canSuggest = q.isNotEmpty && extractMediaLink(q) == null && !_looksLikeSite(q) && !AdultGuard.isAdultQuery(q);
    setState(() {
      if (key != SearchCache.key(_activeQuery)) {
        _cancelSearch();
        _activeQuery = '';
        _searched = false;
        _setResults(CachedSearchPage());
        _err = null;
      }
      _suggest = canSuggest ? _recent.where((r) => SearchCache.key(r).startsWith(key)).take(6).toList() : const [];
    });
    if (!canSuggest) return;
    final token = _suggestToken;
    _debounce = Timer(const Duration(milliseconds: 180), () async {
      final http = _suggestionsHttp = HttpClient();
      final suggestions = await Engine.suggest(q, client: http);
      if (!mounted || token != _suggestToken) return;
      _suggestionsHttp = null;
      setState(() => _suggest = {..._suggest, ...suggestions}.take(8).toList());
    });
  }

  void _setResults(CachedSearchPage page) {
    _yt = page.youtube;
    _ytQuery = _activeQuery;
    _items = page.items;
  }

  Future<void> _go([String? preset]) async {
    if (preset != null) {
      _c.text = preset;
      _c.selection = TextSelection.collapsed(offset: preset.length);
    }
    final q = _c.text.trim();
    _cancelSuggestions();
    setState(() {
      _cancelSearch();
      _suggest = const [];
    });
    if (q.isEmpty) return;
    if (AdultGuard.isAdultQuery(q) || (_looksLikeSite(q) && AdultGuard.isAdultUrl(q))) {
      FocusScope.of(context).unfocus();
      AdultGuard.warn();
      return;
    }
    FocusScope.of(context).unfocus();
    final link = extractMediaLink(q);
    if (link != null) {
      if (looksLikeMedia(link)) {
        showFormatSheet(context, link);
      } else {
        openInBrowser(link);
      }
      return;
    }
    if (_looksLikeSite(q)) {
      openInBrowser('https://$q');
      return;
    }
    final request = _request = MediaSearchRequest();
    bool isCurrent() => mounted && identical(request, _request);
    setState(() {
      final cached = YtApi.signedIn.value ? null : _cache?.lookup(q);
      if (cached != null || SearchCache.key(q) != SearchCache.key(_activeQuery)) {
        _activeQuery = q;
        _setResults(cached ?? CachedSearchPage());
      }
      _loading = true;
      _err = null;
      _searched = true;
    });
    unawaited(_remember(q));
    try {
      YtPage? youtube;
      try {
        youtube = await YtApi.search(q, request: request, refresh: true);
      } on AdultBlockedException {
        rethrow;
      } catch (_) {
        // The extractor provides a fallback when the mixed search isn't available.
      }
      if (!isCurrent()) return;
      final hasYouTubeResults = youtube != null &&
          (youtube.videos.isNotEmpty || youtube.playlists.isNotEmpty || youtube.channels.isNotEmpty);
      final page = hasYouTubeResults
          ? CachedSearchPage(youtube: youtube)
          : CachedSearchPage(items: await Engine.searchWeb(q, request: request, refresh: true));
      if (!isCurrent()) return;
      setState(() => _setResults(page));
      final cache = _cache;
      if (cache != null && !YtApi.signedIn.value) cache.store(q, page).ignore();
    } catch (e) {
      if (isCurrent()) setState(() => _err = e);
    } finally {
      if (isCurrent()) setState(() {
        _request = null;
        _loading = false;
      });
    }
  }

  /// Opens the Shorts viewer on [it], with every short of the current results.
  void _openShorts(SearchItem it) {
    final shorts = [for (final e in _items) if (e.isShort) YtVideo.fromSearch(e)];
    final start = shorts.indexWhere((v) => v.id == YtVideo.idOf(it.url));
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => YtShortsScreen(initial: shorts, start: start < 0 ? 0 : start, topic: _c.text.trim().isEmpty ? 'شورتس' : _c.text.trim())),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    return Column(children: [
      Container(
        color: vk.surface,
        padding: EdgeInsets.fromLTRB(Sp.lg, top + Sp.md, Sp.lg, Sp.md),
        child: Row(children: [
          Expanded(
            child: VkSearchField(
              controller: _c,
              focusNode: _focus,
              hint: 'ابحث، الصق رابط، أو اكتب اسم موقع',
              onSubmitted: (_) => _go(),
              onChanged: _onChanged,
              trailing: _c.text.isEmpty
                  ? null
                  : InkResponse(
                      radius: 20,
                      onTap: () {
                        _c.clear();
                        _onChanged('');
                        setState(() {
                          _searched = false;
                          _items = const [];
                          _yt = null;
                        });
                        _focus.requestFocus();
                      },
                      child: Ico(VI.close_rounded, size: 18, color: vk.textSecondary),
                    ),
            ),
          ),
          const SizedBox(width: Sp.sm),
          // the search BUTTON (instead of the old search/browse tabs)
          SizedBox(
            width: 48,
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.xl))),
              onPressed: _go,
              child: const Ico(VI.arrow_forward_rounded),
            ),
          ),
        ]),
      ),
      Expanded(child: _body(vk)),
    ]);
  }

  bool get _hasResults => _yt != null || _items.isNotEmpty;

  bool get _showSuggestions => _focus.hasFocus && _c.text.trim().isNotEmpty && _suggest.isNotEmpty;

  Widget _body(VkTokens vk) {
    if (_showSuggestions) {
      return ListView(padding: const EdgeInsets.only(top: Sp.sm), children: [
        for (final s in _suggest)
          ListTile(
            dense: true,
            leading: Ico(VI.search_rounded, color: vk.textSecondary),
            title: Text(s),
            trailing: IconButton(
              icon: Ico(VI.north_west_rounded, size: 18, color: vk.textSecondary),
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
    if (_loading && !_hasResults) {
      return ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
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
    if (_err != null && !_hasResults) {
      final raw = rawError(_err!);
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(_err!),
        subtitle: raw.length > 220 ? raw.substring(0, 220) : raw,
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _go()),
      );
    }
    if (!_searched) {
      // Suggestions: recent searches, ideas, and ALL supported sites (YouTube, SoundCloud, TikTok ...)
      return ListView(padding: const EdgeInsets.only(top: Sp.lg, bottom: Sp.xl), children: [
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
              leading: Ico(VI.history_rounded, color: vk.textSecondary),
              title: Text(r),
              onTap: () => _go(r),
            ),
          const SizedBox(height: Sp.lg),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Text('اقتراحات', style: context.tt.titleMedium),
        ),
        const SizedBox(height: Sp.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            for (final s in _defaults) VkChip(label: s, icon: VI.trending_up_rounded, onTap: () => _go(s)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xl, Sp.lg, Sp.md),
          child: Text('افتح موقع', style: context.tt.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.md),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: kSites.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, mainAxisSpacing: Sp.lg, crossAxisSpacing: Sp.xs, mainAxisExtent: 86),
            itemBuilder: (_, i) {
              final s = kSites[i];
              return SiteTile(id: s.id, name: s.name, index: i, onTap: () => openSite(s));
            },
          ),
        ),
      ]);
    }
    if (_yt != null) {
      return _withRefreshStatus(
        YtSearchResults(key: ValueKey(_ytQuery), query: _ytQuery, initial: _yt!, refreshing: _loading),
      );
    }
    if (_items.isEmpty) {
      return const EmptyState(icon: VI.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    }
    return _withRefreshStatus(ListView.builder(
      padding: const EdgeInsets.only(top: Sp.xs, bottom: Sp.xl),
      itemCount: _items.length,
      cacheExtent: 600,
      itemBuilder: (context, i) {
        final it = _items[i];
        return SearchResultTile(item: it, onOpenShort: it.isShort ? () => _openShorts(it) : null);
      },
    ));
  }
  Widget _withRefreshStatus(Widget results) {
    return Column(children: [
      SizedBox(height: 2, child: _loading ? const LinearProgressIndicator() : null),
      if (_err != null)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: Sp.lg, end: Sp.sm),
          child: Row(children: [
            const Expanded(child: Text('النتائج المحفوظة · تعذّر التحديث')),
            TextButton(onPressed: () => _go(), child: const Text('إعادة المحاولة')),
          ]),
        ),
      Expanded(child: results),
    ]);
  }

}
