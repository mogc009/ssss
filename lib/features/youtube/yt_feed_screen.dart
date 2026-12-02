import '../../core/safety/adult_guard.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../browser/site_profiles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/settings/settings_provider.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../browser/browser_screen.dart';
import '../downloads/downloads_provider.dart';
import '../downloads/schedule_sheet.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import '../search/search_screen.dart';
import 'yt_api.dart';
import 'yt_channel_screen.dart';
import 'yt_channels_view.dart';
import 'yt_playlist_widgets.dart';
import 'yt_shorts_screen.dart';
import 'yt_watch_screen.dart';

/// The Discover tab: YouTube drawn by the app itself (no website, no YouTube header or tab bar),
/// with download / listen / later on every card. Signed-in people also get their own
/// recommendations, subscriptions and channels.
class YtFeedScreen extends ConsumerStatefulWidget {
  const YtFeedScreen({super.key});
  @override
  ConsumerState<YtFeedScreen> createState() => _YtFeedScreenState();
}

class _Tab {
  final String id, label;
  final String? query;
  const _Tab(this.id, this.label, [this.query]);
}

class _YtFeedScreenState extends ConsumerState<YtFeedScreen> {
  static const _topics = <_Tab>[
    _Tab('t_music', 'موسيقى', 'أغاني جديدة'),
    _Tab('t_match', 'مباريات', 'ملخص مباريات اليوم'),
    _Tab('t_quran', 'قرآن', 'تلاوات قرآن كريم'),
    _Tab('t_news', 'أخبار', 'أخبار اليوم'),
    _Tab('t_games', 'ألعاب', 'ألعاب جديدة'),
    _Tab('t_code', 'برمجة', 'دروس برمجة'),
  ];

  final _c = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String _tab = 'home';
  String? _query; // set while showing search results
  List<YtVideo> _videos = const [];
  List<YtChannel> _channels = const [];
  List<YtPlaylist> _playlists = const [];
  String? _next;
  bool _loading = true;
  bool _more = false;
  Object? _err;
  int _token = 0;
  List<String> _suggest = const [];
  Timer? _debounce;
  int _sugToken = 0;
  bool _signed = false;

  @override
  void initState() {
    super.initState();
    _signed = YtApi.signedIn.value;
    YtApi.signedIn.addListener(_onAccount);
    YtApi.init();
    _scroll.addListener(_onScroll);
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    searchRequest.addListener(_onSearchRequest);
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSearchRequest());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    YtApi.signedIn.removeListener(_onAccount);
    searchRequest.removeListener(_onSearchRequest);
    _scroll.dispose();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onAccount() {
    if (!mounted) return;
    _signed = YtApi.signedIn.value;
    if (!_signed && (_tab == 'subs' || _tab == 'channels')) _tab = 'home';
    _load();
  }

  void _onSearchRequest() {
    final q = searchRequest.value;
    if (q == null || !mounted) return;
    searchRequest.value = null;
    _go(q);
  }

  void _onScroll() {
    if (_next == null || _more || _loading) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _loadMore();
  }

  _Tab? get _topic => _topics.where((t) => t.id == _tab).firstOrNull;

  Future<YtPage> _fetch({String? continuation}) {
    final q = _query;
    if (q != null) return YtApi.fetch('search', query: q, continuation: continuation);
    if (_tab == 'subs') return YtApi.fetch('subs', continuation: continuation);
    if (_tab == 'channels') return YtApi.fetch('channels', continuation: continuation);
    final t = _topic;
    if (t != null) return YtApi.fetch('search', query: t.query, continuation: continuation);
    return YtApi.fetch('home', query: 'الأكثر مشاهدة', continuation: continuation);
  }

  Future<void> _load() async {
    // the channels tab loads and caches its own data (see yt_channels_view.dart)
    if (_tab == 'channels' && _query == null) {
      ++_token;
      setState(() {
        _loading = false;
        _err = null;
        _next = null;
      });
      return;
    }
    final token = ++_token;
    setState(() {
      _loading = true;
      _err = null;
      _next = null;
    });
    try {
      var p = await _fetch();
      // signed-in feeds can fail when the session expired: fall back to the generic feed
      if (!mounted || token != _token) return;
      setState(() {
        _videos = p.videos;
        _channels = p.channels;
        _playlists = p.playlists;
        _next = p.next;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      // last resort: the older search path keeps the page useful
      try {
        final q = _query ?? _topic?.query ?? 'الأكثر مشاهدة';
        final items = await Engine.searchWeb(q);
        if (!mounted || token != _token) return;
        setState(() {
          _videos = [for (final i in items) if (!i.isPlaylist) _fromSearch(i)];
          _channels = const [];
          _playlists = [
            for (final i in items)
              if (i.isPlaylist) YtPlaylist(Uri.tryParse(i.url)?.queryParameters['list'] ?? '', i.title, i.uploader ?? '', i.count ?? '', i.thumbnail ?? ''),
          ];
          _next = null;
        });
      } catch (_) {
        if (mounted && token == _token) setState(() => _err = e);
      }
    } finally {
      if (mounted && token == _token) setState(() => _loading = false);
    }
  }

  YtVideo _fromSearch(SearchItem i) => YtVideo.fromSearch(i);

  Future<void> _loadMore() async {
    final token = _token;
    setState(() => _more = true);
    try {
      final p = await _fetch(continuation: _next);
      if (!mounted || token != _token) return;
      final seen = {for (final v in _videos) v.id};
      setState(() {
        _videos = [..._videos, ...p.videos.where((v) => !seen.contains(v.id))];
        _channels = [..._channels, ...p.channels];
        final seenLists = {for (final l in _playlists) l.id};
        _playlists = [..._playlists, ...p.playlists.where((l) => !seenLists.contains(l.id))];
        _next = p.next;
      });
    } catch (_) {
      if (mounted) setState(() => _next = null);
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  void _select(String id) {
    if (id == _tab && _query == null) return;
    _c.clear();
    setState(() {
      _tab = id;
      _query = null;
      _suggest = const [];
      _videos = const [];
      _channels = const [];
      _playlists = const [];
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  bool _looksLikeSite(String q) => !q.contains(' ') && RegExp(r'^[\w-]+(\.[\w-]+)+(/.*)?$').hasMatch(q);

  void _onChanged(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty || extractMediaLink(q) != null || _looksLikeSite(q)) {
      setState(() => _suggest = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 180), () async {
      final t = ++_sugToken;
      final r = await Engine.suggest(q);
      if (mounted && t == _sugToken) setState(() => _suggest = r);
    });
  }

  void _go([String? preset]) {
    if (preset != null) {
      _c.text = preset;
      _c.selection = TextSelection.collapsed(offset: preset.length);
    }
    final q = _c.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    _debounce?.cancel();
    if (AdultGuard.isAdultQuery(q) || (_looksLikeSite(q) && AdultGuard.isAdultUrl(q))) {
      _c.clear();
      AdultGuard.warn();
      return;
    }
    final link = extractMediaLink(q);
    if (link != null) {
      if (looksLikeMedia(link)) {
        openMediaLink(context, link);
      } else {
        openInBrowser(link);
      }
      return;
    }
    if (_looksLikeSite(q)) {
      openInBrowser('https://$q');
      return;
    }
    setState(() {
      _query = q;
      _suggest = const [];
      _videos = const [];
      _channels = const [];
      _playlists = const [];
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  void _clearSearch() {
    _c.clear();
    setState(() {
      _query = null;
      _suggest = const [];
    });
    _load();
  }

  void _sites() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.md, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.lg),
            Padding(padding: const EdgeInsets.symmetric(horizontal: Sp.sm), child: Text('افتح موقع', style: ctx.tt.titleMedium)),
            const SizedBox(height: Sp.md),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: kSites.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, mainAxisSpacing: Sp.lg, crossAxisSpacing: Sp.xs, mainAxisExtent: 86),
                itemBuilder: (_, i) {
                  final s = kSites[i];
                  return SiteTile(
                    id: s.id,
                    name: s.name,
                    index: i,
                    onTap: () {
                      Navigator.pop(ctx);
                      openSite(s);
                    },
                  );
                },
              ),
            ),
          ]),
        );
      },
    );
  }

  Future<void> _later(YtVideo v) async {
    final n = ref.read(downloadsProvider.notifier);
    final id = await n.enqueueOne(
      title: v.title,
      url: v.url,
      thumbnail: v.thumbnail,
      option: DownloadOption.forQuality(ref.read(settingsProvider).quality),
    );
    if (!mounted) return;
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الفيديو ده موجود بالفعل في التحميلات')));
      return;
    }
    // if the time sheet is dismissed the download simply starts now
    await scheduleDownloads(context, [id]);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    return Column(children: [
      Container(
        color: vk.bg,
        padding: EdgeInsets.fromLTRB(Sp.lg, top + Sp.md, Sp.lg, Sp.sm),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: TextField(
                  controller: _c,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _go(),
                  onChanged: _onChanged,
                  style: context.tt.bodyMedium,
                  decoration: InputDecoration(
                    hintText: 'ابحث في يوتيوب أو الصق رابط',
                    hintStyle: context.tt.bodySmall?.copyWith(color: vk.textSecondary),
                    // 20dp icon centred in a 44dp slot, aligned with the placeholder (RTL: sits at the start)
                    prefixIcon: Center(widthFactor: 1, child: Ico(VI.search_rounded, size: 20, color: vk.textSecondary)),
                    prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    suffixIcon: _c.text.isEmpty
                        ? null
                        : IconButton(icon: Ico(VI.close_rounded, size: 18, color: vk.textSecondary), onPressed: _clearSearch),
                    suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    isDense: true,
                    filled: true,
                    fillColor: vk.surfaceAlt,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ),
            const SizedBox(width: Sp.sm),
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton.filledTonal(
                tooltip: 'مواقع',
                style: IconButton.styleFrom(backgroundColor: vk.surfaceAlt),
                icon: Ico(VI.explore_rounded, size: 20, color: vk.text),
                onPressed: _sites,
              ),
            ),
          ]),
          const SizedBox(height: Sp.sm),
          SizedBox(
            height: 36,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              _chip('home', _signed ? 'لك' : 'الرئيسية'),
              if (_signed) _chip('subs', 'اشتراكاتي'),
              if (_signed) _chip('channels', 'قنواتي'),
              _shortsChip(),
              for (final t in _topics) _chip(t.id, t.label),
            ]),
          ),
        ]),
      ),
      Expanded(child: _body(vk)),
    ]);
  }

  /// Opens the Shorts viewer (about the open search / topic when there is one).
  void _openShorts([YtVideo? from]) {
    final shorts = [for (final v in _videos) if (v.isShort) v];
    final start = from == null ? 0 : shorts.indexWhere((v) => v.id == from.id);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => YtShortsScreen(initial: shorts, start: start < 0 ? 0 : start, topic: _query ?? _topic?.query ?? 'شورتس'),
      ),
    );
  }

  Widget _shortsChip() {
    final vk = context.vk;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: Sp.sm),
      child: GestureDetector(
        onTap: () => _openShorts(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(18), border: Border.all(color: vk.accent.withValues(alpha: 0.5), width: 1)),
          child: Row(children: [
            Ico(VI.smart_display_rounded, size: 16, color: vk.accent),
            const SizedBox(width: 6),
            Text('Shorts', style: context.tt.labelMedium?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }

  Widget _chip(String id, String label) {
    final vk = context.vk;
    final sel = _query == null && _tab == id;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: Sp.sm),
      child: GestureDetector(
        onTap: () => _select(id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: sel ? vk.primary : vk.surfaceAlt, borderRadius: BorderRadius.circular(18)),
          child: Text(label, style: context.tt.labelMedium?.copyWith(color: sel ? vk.onPrimary : vk.text, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }

  Widget _body(VkTokens vk) {
    if (_tab == 'channels' && _query == null && !(_focus.hasFocus && _c.text.trim().isNotEmpty && _suggest.isNotEmpty)) {
      return const YtChannelsView();
    }
    if (_focus.hasFocus && _c.text.trim().isNotEmpty && _suggest.isNotEmpty) {
      return ListView(padding: const EdgeInsets.only(top: Sp.xs), children: [
        for (final s in _suggest)
          ListTile(
            dense: true,
            leading: Ico(VI.search_rounded, size: 20, color: vk.textSecondary),
            title: Text(s),
            onTap: () => _go(s),
          ),
      ]);
    }
    if (_loading && _videos.isEmpty && _channels.isEmpty && _playlists.isEmpty) {
      return ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(height: Sp.md),
        itemBuilder: (_, __) => const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          VkSkeleton(height: 190, radius: 16),
          SizedBox(height: 10),
          VkSkeleton(height: 14),
          SizedBox(height: 8),
          VkSkeleton(width: 120, height: 12),
        ]),
      );
    }
    if (_err != null && _videos.isEmpty && _channels.isEmpty && _playlists.isEmpty) {
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(_err!),
        subtitle: 'تأكد من الاتصال وحاول تاني.',
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _load),
      );
    }
    if (_videos.isEmpty && _channels.isEmpty && _playlists.isEmpty) {
      return const EmptyState(icon: VI.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    }
    final head = <Widget>[];
    if (_query != null) {
      head.add(Padding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.lg, Sp.sm),
        child: Row(children: [
          Expanded(child: Text('نتائج: $_query', style: context.tt.titleSmall)),
          TextButton(onPressed: _clearSearch, child: const Text('رجوع')),
        ]),
      ));
    }
    final total = head.length + (_channels.isEmpty ? 0 : 1) + (_playlists.isEmpty ? 0 : 1) + _videos.length + 1;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: Sp.xl),
        cacheExtent: 800,
        itemCount: total,
        itemBuilder: (context, i) {
          if (i < head.length) return head[i];
          var k = i - head.length;
          if (_channels.isNotEmpty) {
            if (k == 0) return _channelsRow(vk);
            k--;
          }
          if (_playlists.isNotEmpty) {
            if (k == 0) return _playlistsRow(vk);
            k--;
          }
          if (k >= _videos.length) {
            return _more
                ? const Padding(padding: EdgeInsets.all(Sp.lg), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))))
                : const SizedBox(height: Sp.md);
          }
          final v = _videos[k];
          return Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.md),
            child: YtVideoCard(
              video: v,
              onOpen: () => v.isShort ? _openShorts(v) : Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtWatchScreen(video: v))),
              onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()),
              onListen: () => showListenSheet(context, v.url, title: v.title),
              onLater: () => _later(v),
              onChannel: v.channelId.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtChannelScreen(channel: YtChannel(v.channelId, v.channel, v.avatar)))),
            ),
          );
        },
      ),
    );
  }

  /// Playlists found by the search: tap = full list (contents + download all) or one video.
  Widget _playlistsRow(VkTokens vk) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.sm),
          child: Text('قوائم تشغيل', style: context.tt.titleSmall),
        ),
        SizedBox(
          height: 150,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg), children: [
            for (final l in _playlists)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: Sp.md),
                child: YtPlaylistCard(playlist: l, onTap: () => openPlaylist(context, l)),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _channelsRow(VkTokens vk) {
    return SizedBox(
      height: 96,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg), children: [
        for (final c in _channels)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: Sp.md),
            child: GestureDetector(
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtChannelScreen(channel: c))),
              child: SizedBox(
                width: 72,
                child: Column(children: [
                  CircleAvatar(radius: 28, backgroundColor: vk.surfaceAlt, backgroundImage: c.thumbnail.isEmpty ? null : NetworkImage(c.thumbnail.startsWith('//') ? 'https:${c.thumbnail}' : c.thumbnail)),
                  const SizedBox(height: 6),
                  Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A feed card: thumbnail + title/channel/meta + download, listen and later buttons.
class YtVideoCard extends StatelessWidget {
  final YtVideo video;
  final VoidCallback onOpen, onDownload, onListen, onLater;

  /// Tapping the channel name opens the channel page (null: plain text).
  final VoidCallback? onChannel;
  const YtVideoCard({super.key, required this.video, required this.onOpen, required this.onDownload, required this.onListen, required this.onLater, this.onChannel});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final d = fmtDuration(video.duration > 0 ? video.duration : null);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: vk.separator, width: 0.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: onOpen,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                Image.network(video.thumbnail, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
                if (video.isShort)
                  PositionedDirectional(
                    top: 8,
                    start: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: vk.primary, borderRadius: BorderRadius.circular(6)),
                      child: Text('Short', style: TextStyle(color: vk.onPrimary, fontSize: 10.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                if (d.isNotEmpty)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(6)),
                      child: Text(d, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.4)),
              const SizedBox(height: 3),
              Row(children: [
                if (video.channel.isNotEmpty)
                  Flexible(
                    child: GestureDetector(
                      onTap: onChannel,
                      child: Text(video.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: onChannel == null ? vk.textSecondary : vk.accent, fontWeight: onChannel == null ? null : FontWeight.w600)),
                    ),
                  ),
                if (video.meta.isNotEmpty) Text('${video.channel.isEmpty ? '' : ' · '}${video.meta}', maxLines: 1, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: SizedBox(
              height: 40,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: vk.primary,
                  foregroundColor: vk.onPrimary,
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: onDownload,
                icon: Ico(VI.download_rounded, size: 17, color: vk.onPrimary),
                label: const Text('تحميل', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _small(context, VI.headphones_rounded, 'استماع', onListen),
          const SizedBox(width: 8),
          _small(context, VI.schedule_rounded, 'لاحقًا', onLater),
        ]),
      ]),
    );
  }

  Widget _small(BuildContext context, VIcon icon, String tip, VoidCallback onTap) {
    final vk = context.vk;
    return Material(
      color: vk.surfaceAlt,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Tooltip(message: tip, child: SizedBox(width: 40, height: 40, child: Center(child: Ico(icon, size: 18, color: vk.text)))),
      ),
    );
  }
}
