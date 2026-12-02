import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/icon_sizes.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import '../subscriptions/auto_download.dart';
import '../subscriptions/auto_download_sheet.dart';
import 'yt_api.dart';
import 'yt_channel_api.dart';
import 'yt_channel_widgets.dart';
import 'yt_login_screen.dart';
import 'yt_playlist_widgets.dart';
import 'yt_shorts_screen.dart';
import 'yt_watch_screen.dart';

/// A channel laid out like YouTube's: banner, name and counts, subscribe, then the tabs
/// Home / Videos / Shorts / Playlists / About, each paged as you scroll.
class YtChannelScreen extends StatefulWidget {
  final YtChannel channel;
  const YtChannelScreen({super.key, required this.channel});
  @override
  State<YtChannelScreen> createState() => _YtChannelScreenState();
}

/// One paged list of a tab (videos / shorts / playlists).
class _TabData {
  final videos = <YtVideo>[];
  final playlists = <YtPlaylist>[];
  String? next;
  bool loading = false;
  bool loaded = false;
  Object? err;
  List<YtSortChip> chips = const [];
  int chip = 0;
  int token = 0; // bumps on reload so a stale answer is dropped
}

class _YtChannelScreenState extends State<YtChannelScreen> {
  final _scroll = ScrollController();
  late YtChannelInfo _info;
  Map _homeRaw = const {};
  List<YtSection> _sections = const [];
  bool _homeLoading = true;
  Object? _homeErr;
  bool _aboutLoading = false;
  bool _aboutLoaded = false;
  String _tab = 'home';
  bool _showTitle = false;
  bool _subBusy = false;
  bool _watched = false;
  final _data = {'videos': _TabData(), 'shorts': _TabData(), 'playlists': _TabData()};

  String get _id => widget.channel.id;
  String get _autoUrl => 'https://www.youtube.com/channel/$_id/videos';

  @override
  void initState() {
    super.initState();
    _info = YtChannelInfo(id: _id, title: widget.channel.title, avatar: widget.channel.thumbnail);
    _scroll.addListener(_onScroll);
    _loadHome();
    _loadWatched();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ loading

  Future<void> _loadHome() async {
    setState(() {
      _homeLoading = true;
      _homeErr = null;
    });
    try {
      final h = await YtChannelApi.home(_id);
      if (!mounted) return;
      _homeRaw = h.raw;
      _sections = h.sections;
      _info = h.info.title.isEmpty ? YtChannelInfo(id: _id, title: widget.channel.title, avatar: widget.channel.thumbnail, tabs: h.info.tabs) : h.info;
      // the page opened with a thumbnail only: keep what we had when the header has no picture
      if (_info.avatar.isEmpty && widget.channel.thumbnail.isNotEmpty) {
        _info = YtChannelInfo(
          id: _info.id,
          title: _info.title,
          handle: _info.handle,
          avatar: widget.channel.thumbnail,
          banner: _info.banner,
          subs: _info.subs,
          videoCount: _info.videoCount,
          description: _info.description,
          links: _info.links,
          subscribed: _info.subscribed,
          tabs: _info.tabs,
        );
      }
    } catch (e) {
      if (mounted) _homeErr = e;
    } finally {
      if (mounted) setState(() => _homeLoading = false);
    }
  }

  Future<void> _loadTab(String kind, {bool more = false}) async {
    final d = _data[kind];
    if (d == null || d.loading) return;
    if (more && (d.next == null || !d.loaded)) return;
    final token = ++d.token;
    setState(() {
      d.loading = true;
      d.err = null;
    });
    try {
      YtTabPage page;
      if (more) {
        page = await YtChannelApi.tab(_id, _info.paramsFor(kind), continuation: d.next);
      } else if (kind == 'videos') {
        final r = await YtChannelApi.videosFirst(_id, _info.paramsFor('videos'));
        page = r.$1;
        d.chips = r.$2;
        d.chip = 0;
      } else {
        page = await YtChannelApi.tab(_id, _info.paramsFor(kind));
      }
      if (!mounted || token != d.token) return;
      if (!more) {
        d.videos.clear();
        d.playlists.clear();
      }
      final seenV = {for (final v in d.videos) v.id};
      final seenP = {for (final l in d.playlists) l.id};
      d.videos.addAll(page.videos.where((v) => seenV.add(v.id)));
      d.playlists.addAll(page.playlists.where((l) => seenP.add(l.id)));
      d.next = page.next;
      d.loaded = true;
    } catch (e) {
      if (mounted && token == d.token) {
        d.err = e;
        if (more) d.next = null; // stop paging; pull to refresh retries
        d.loaded = true;
      }
    } finally {
      if (mounted && token == d.token) setState(() => d.loading = false);
    }
  }

  /// Re-sorts the Videos tab with one of YouTube's own sort chips.
  Future<void> _sortVideos(int i) async {
    final d = _data['videos']!;
    if (i == d.chip || i >= d.chips.length || d.loading) return;
    final token = ++d.token;
    setState(() {
      d.chip = i;
      d.loading = true;
      d.err = null;
      d.videos.clear();
      d.next = null;
    });
    try {
      final p = await YtChannelApi.tab(_id, '', continuation: d.chips[i].token);
      if (!mounted || token != d.token) return;
      d.videos.addAll(p.videos);
      d.next = p.next;
    } catch (e) {
      if (mounted && token == d.token) d.err = e;
    } finally {
      if (mounted && token == d.token) setState(() => d.loading = false);
    }
  }

  Future<void> _loadAbout() async {
    if (_aboutLoaded || _aboutLoading) return;
    setState(() => _aboutLoading = true);
    final r = await YtChannelApi.about(_info, _homeRaw);
    if (!mounted) return;
    setState(() {
      _info = r;
      _aboutLoaded = true;
      _aboutLoading = false;
    });
  }

  void _selectTab(String kind) {
    if (kind == _tab) return;
    setState(() => _tab = kind);
    if (_scroll.hasClients && _scroll.offset > 220) _scroll.jumpTo(220);
    final d = _data[kind];
    if (d != null && !d.loaded && !d.loading) _loadTab(kind);
    if (kind == 'about') _loadAbout();
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > 120;
    if (show != _showTitle) setState(() => _showTitle = show);
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
      final d = _data[_tab];
      if (d != null && !d.loading && d.next != null) _loadTab(_tab, more: true);
    }
  }

  // ------------------------------------------------------------------ actions

  Future<void> _loadWatched() async {
    final w = await AutoDownloads.isWatched(_autoUrl);
    if (mounted) setState(() => _watched = w);
  }

  Future<void> _toggleAuto() async {
    if (_watched) {
      final subs = await AutoDownloads.list();
      for (final s in subs.where((s) => s.url == _autoUrl)) {
        await AutoDownloads.remove(s.sid);
      }
      if (mounted) {
        setState(() => _watched = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتوقف التحميل التلقائي لهذه القناة')));
      }
      return;
    }
    final ok = await showAutoDownloadSheet(context, url: _autoUrl, title: _info.title);
    if (ok && mounted) setState(() => _watched = true);
  }

  Future<void> _toggleSubscribe() async {
    if (_subBusy) return;
    if (!YtApi.signedIn.value) {
      await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const YtLoginScreen()));
      if (!mounted || !YtApi.signedIn.value) return;
      _loadHome();
      return;
    }
    final want = !_info.subscribed;
    setState(() {
      _subBusy = true;
      _info = _info.copyWith(subscribed: want);
    });
    final ok = await YtChannelApi.setSubscribed(_id, want);
    if (!mounted) return;
    setState(() {
      _subBusy = false;
      if (!ok) _info = _info.copyWith(subscribed: !want);
    });
    if (!ok) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر تنفيذ الاشتراك، حاول تاني')));
  }

  void _watch(YtVideo v) {
    if (v.isShort) {
      _openShorts(v);
      return;
    }
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtWatchScreen(video: v)));
  }

  void _openShorts(YtVideo v) {
    final pool = <YtVideo>[
      ..._data['shorts']!.videos,
      for (final s in _sections) ...s.videos.where((x) => x.isShort),
    ];
    final seen = <String>{};
    final list = [for (final x in pool) if (seen.add(x.id)) x];
    if (!list.any((x) => x.id == v.id)) list.insert(0, v);
    final start = list.indexWhere((x) => x.id == v.id);
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtShortsScreen(initial: list, start: start < 0 ? 0 : start, topic: _info.title)));
  }

  void _showAbout() {
    _loadAbout();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.vk.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        minChildSize: 0.4,
        builder: (ctx, sc) => _AboutSheet(controller: sc, state: this),
      ),
    );
  }

  // ------------------------------------------------------------------ UI

  List<(String, String)> get _tabList {
    final listed = {for (final t in _info.tabs) t.kind};
    bool has(String k) => _info.tabs.isEmpty || listed.contains(k);
    return [
      ('home', 'الرئيسية'),
      if (has('videos')) ('videos', 'الفيديوهات'),
      if (has('shorts')) ('shorts', 'Shorts'),
      if (has('playlists')) ('playlists', 'قوائم التشغيل'),
      ('about', 'حول'),
    ];
  }

  Future<void> _refresh() async {
    for (final d in _data.values) {
      d.loaded = false;
      d.next = null;
    }
    _aboutLoaded = false;
    await _loadHome();
    if (_data[_tab] != null) await _loadTab(_tab);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Scaffold(
      backgroundColor: vk.bg,
      body: RefreshIndicator(
        onRefresh: _refresh,
        edgeOffset: 80,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _appBar(vk),
            SliverToBoxAdapter(child: _headerBlock(vk)),
            SliverPersistentHeader(
              pinned: true,
              delegate: YtTabsDelegate(tabs: _tabList, selected: _tab, onSelect: _selectTab),
            ),
            ..._content(vk),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ),
      ),
    );
  }

  Widget _appBar(VkTokens vk) {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 112,
      backgroundColor: vk.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 48,
      automaticallyImplyLeading: false,
      leadingWidth: 54,
      leading: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12, top: 9, bottom: 9),
        child: GestureDetector(
          onTap: () => Navigator.maybePop(context),
          child: Container(
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.38), shape: BoxShape.circle),
            child: const Ico(VI.arrow_back_rounded, size: 15, color: Colors.white),
          ),
        ),
      ),
      title: AnimatedOpacity(
        opacity: _showTitle ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        child: Text(_info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
      ),
      actions: [
        IconButton(
          tooltip: _watched ? 'التحميل التلقائي شغّال' : 'تحميل تلقائي لجديد القناة',
          icon: Ico(_watched ? VI.check_circle_outline_rounded : VI.schedule_rounded, color: _showTitle ? vk.accent : Colors.white, size: IconSz.secondary),
          onPressed: _toggleAuto,
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        background: _info.banner.isEmpty
            ? Container(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [vk.primary, vk.primary.withValues(alpha: 0.45)])))
            : Image.network(_info.banner, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: vk.surfaceAlt)),
      ),
    );
  }

  Widget _headerBlock(VkTokens vk) {
    final subLine = [if (_info.handle.isNotEmpty) _info.handle, if (_info.subs.isNotEmpty) _info.subs, if (_info.videoCount.isNotEmpty) _info.videoCount].join(' · ');
    final desc = _info.description.trim();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: vk.primary.withValues(alpha: 0.6), width: 2)),
            child: YtAvatar(_info.avatar, radius: 30),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (subLine.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(subLine, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        if (desc.isNotEmpty)
          GestureDetector(
            onTap: _showAbout,
            child: RichText(
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              text: TextSpan(style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.5), children: [
                TextSpan(text: desc.replaceAll('\n', ' ')),
                TextSpan(text: '  المزيد', style: TextStyle(color: vk.accent, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: _toggleSubscribe,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _info.subscribed ? vk.surfaceAlt : vk.text, borderRadius: BorderRadius.circular(19)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_info.subscribed) ...[Ico(VI.check_rounded, size: 15, color: vk.text), const SizedBox(width: 6)],
                  Text(_info.subscribed ? 'تم الاشتراك' : 'اشتراك',
                      style: context.tt.labelLarge?.copyWith(color: _info.subscribed ? vk.text : vk.bg, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: Sp.sm),
          GestureDetector(
            onTap: _showAbout,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: vk.surfaceAlt, shape: BoxShape.circle),
              child: Ico(VI.info_outline_rounded, size: 17, color: vk.text),
            ),
          ),
        ]),
        const SizedBox(height: 10),
      ]),
    );
  }

  List<Widget> _content(VkTokens vk) {
    switch (_tab) {
      case 'videos':
        return _videosTab(vk);
      case 'shorts':
        return _shortsTab(vk);
      case 'playlists':
        return _playlistsTab(vk);
      case 'about':
        return [
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.all(Sp.lg), child: YtChannelAbout(info: _info, loading: _aboutLoading)),
          ),
        ];
      default:
        return _homeTab(vk);
    }
  }

  Widget _loader() => const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Sp.xl), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))));

  Widget _error(Object e, VoidCallback retry, String what) => SliverToBoxAdapter(
        child: SizedBox(
          height: 320,
          child: EmptyState(
            icon: VI.wifi_off_rounded,
            title: friendlyError(e),
            subtitle: 'مقدرناش نحمّل $what.',
            action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: retry),
          ),
        ),
      );

  Widget _empty(VIcon icon, String title, String sub) => SliverToBoxAdapter(child: SizedBox(height: 320, child: EmptyState(icon: icon, title: title, subtitle: sub)));

  // ---- home

  List<Widget> _homeTab(VkTokens vk) {
    if (_homeLoading && _sections.isEmpty) {
      return [
        SliverList.separated(
          itemCount: 5,
          separatorBuilder: (_, __) => const SizedBox(height: Sp.xs),
          itemBuilder: (_, __) => const Padding(padding: EdgeInsets.symmetric(horizontal: Sp.lg), child: YtCompactSkeleton()),
        ),
      ];
    }
    if (_homeErr != null && _sections.isEmpty) return [_error(_homeErr!, _loadHome, 'القناة')];
    if (_sections.isEmpty) {
      return [_empty(VI.search_off_rounded, 'مفيش محتوى', 'القناة دي مفيهاش محتوى في الرئيسية.')];
    }
    return [
      SliverList.builder(
        itemCount: _sections.length,
        itemBuilder: (context, i) => _section(vk, _sections[i]),
      ),
    ];
  }

  Widget _section(VkTokens vk, YtSection s) {
    final onlyLists = s.videos.isEmpty && s.playlists.isNotEmpty;
    final target = onlyLists ? 'playlists' : (s.isShorts ? 'shorts' : 'videos');
    final canJump = _tabList.any((t) => t.$1 == target);
    final title = s.title.isNotEmpty ? s.title : (onlyLists ? 'قوائم التشغيل' : (s.isShorts ? 'Shorts' : 'الفيديوهات'));
    return Padding(
      padding: const EdgeInsets.only(top: Sp.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: Row(children: [
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
            if (canJump)
              GestureDetector(
                onTap: () => _selectTab(target),
                child: Text('عرض الكل ‹', style: context.tt.labelMedium?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
        const SizedBox(height: Sp.sm),
        SizedBox(
          height: s.isShorts ? 250 : (onlyLists ? 150 : 170),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
            itemCount: s.videos.length + s.playlists.length,
            separatorBuilder: (_, __) => const SizedBox(width: Sp.sm),
            itemBuilder: (context, i) {
              if (i < s.videos.length) {
                final v = s.videos[i];
                if (v.isShort) return YtShortCard(video: v, width: 118, onTap: () => _openShorts(v));
                return YtHCard(video: v, onTap: () => _watch(v), onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()));
              }
              final l = s.playlists[i - s.videos.length];
              return YtPlaylistCard(playlist: l, onTap: () => openPlaylist(context, l));
            },
          ),
        ),
      ]),
    );
  }

  // ---- videos

  List<Widget> _videosTab(VkTokens vk) {
    final d = _data['videos']!;
    if (!d.loaded && !d.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tab == 'videos') _loadTab('videos');
      });
    }
    return [
      if (d.chips.length > 1)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 7),
              children: [
                for (var i = 0; i < d.chips.length; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: Sp.sm),
                    child: GestureDetector(
                      onTap: () => _sortVideos(i),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(color: d.chip == i ? vk.text : vk.surfaceAlt, borderRadius: BorderRadius.circular(16)),
                        child: Text(d.chips[i].title, style: context.tt.labelMedium?.copyWith(color: d.chip == i ? vk.bg : vk.text, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      if (d.loading && d.videos.isEmpty)
        SliverList.separated(
          itemCount: 6,
          separatorBuilder: (_, __) => const SizedBox(height: Sp.xs),
          itemBuilder: (_, __) => const Padding(padding: EdgeInsets.symmetric(horizontal: Sp.lg), child: YtCompactSkeleton()),
        )
      else if (d.err != null && d.videos.isEmpty)
        _error(d.err!, () => _loadTab('videos'), 'فيديوهات القناة')
      else if (d.videos.isEmpty && d.loaded)
        _empty(VI.search_off_rounded, 'مفيش فيديوهات', 'القناة دي مفيهاش فيديوهات منشورة.')
      else
        SliverList.builder(
          itemCount: d.videos.length,
          itemBuilder: (context, i) {
            final v = d.videos[i];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              child: YtCompactRow(
                video: v,
                onTap: () => _watch(v),
                onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()),
                onListen: () => showListenSheet(context, v.url, title: v.title),
              ),
            );
          },
        ),
      if (d.loading && d.videos.isNotEmpty) _loader(),
    ];
  }

  // ---- shorts

  List<Widget> _shortsTab(VkTokens vk) {
    final d = _data['shorts']!;
    if (!d.loaded && !d.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tab == 'shorts') _loadTab('shorts');
      });
    }
    if (d.loading && d.videos.isEmpty) return [_loader()];
    if (d.err != null && d.videos.isEmpty) return [_error(d.err!, () => _loadTab('shorts'), 'الـ Shorts')];
    if (d.videos.isEmpty && d.loaded) return [_empty(VI.smart_display_rounded, 'مفيش Shorts', 'القناة دي مفيهاش Shorts.')];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, 0),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: Sp.sm, mainAxisSpacing: Sp.md, childAspectRatio: 0.5),
          itemCount: d.videos.length,
          itemBuilder: (context, i) => YtShortCard(video: d.videos[i], onTap: () => _openShorts(d.videos[i])),
        ),
      ),
      if (d.loading) _loader(),
    ];
  }

  // ---- playlists

  List<Widget> _playlistsTab(VkTokens vk) {
    final d = _data['playlists']!;
    if (!d.loaded && !d.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tab == 'playlists') _loadTab('playlists');
      });
    }
    if (d.loading && d.playlists.isEmpty) return [_loader()];
    if (d.err != null && d.playlists.isEmpty) return [_error(d.err!, () => _loadTab('playlists'), 'قوائم التشغيل')];
    if (d.playlists.isEmpty && d.loaded) return [_empty(VI.playlist_play_rounded, 'مفيش قوائم تشغيل', 'القناة دي ماعملتش قوائم تشغيل.')];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, 0),
        sliver: SliverToBoxAdapter(
          child: Wrap(spacing: Sp.md, runSpacing: Sp.lg, children: [
            for (final l in d.playlists) YtPlaylistCard(playlist: l, onTap: () => openPlaylist(context, l)),
          ]),
        ),
      ),
      if (d.loading) _loader(),
    ];
  }
}

/// The "المزيد" bottom sheet: loads the extra About details the first time it opens.
class _AboutSheet extends StatefulWidget {
  final ScrollController controller;
  final _YtChannelScreenState state;
  const _AboutSheet({required this.controller, required this.state});
  @override
  State<_AboutSheet> createState() => _AboutSheetState();
}

class _AboutSheetState extends State<_AboutSheet> {
  @override
  void initState() {
    super.initState();
    // the screen updates its info after loading; poll its state through a short ticker
    _tick();
  }

  Future<void> _tick() async {
    for (var i = 0; i < 40 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      setState(() {});
      if (widget.state._aboutLoaded) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final vk = context.vk;
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.xl),
      children: [
        Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: Sp.md),
        Row(children: [
          YtAvatar(s._info.avatar, radius: 20),
          const SizedBox(width: Sp.md),
          Expanded(child: Text(s._info.title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: Sp.lg),
        YtChannelAbout(info: s._info, loading: s._aboutLoading),
      ],
    );
  }
}
