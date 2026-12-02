import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import '../youtube/yt_api.dart';
import '../youtube/yt_playlist_widgets.dart';
import '../youtube/yt_result_widgets.dart';
import '../youtube/yt_shorts_screen.dart';
import 'result_tile.dart';

/// What one result tab holds (videos, playlists, shorts or channels) and how far it has been read.
class _Tab<T> {
  final List<T> items = [];
  String? next;
  bool loading = false;
  bool loaded = false;
  Object? error;
}

/// Search results laid out like YouTube: chips (all / videos / playlists / shorts / channels).
/// "All" reads like the site: videos first, then a row of playlists, a row of shorts and a row of
/// channels, then more videos as you scroll. Each other chip is its own list with endless paging.
class YtSearchResults extends StatefulWidget {
  final String query;

  /// The first page of the "all" search (already fetched by the search screen).
  final YtPage initial;
  const YtSearchResults({super.key, required this.query, required this.initial});

  @override
  State<YtSearchResults> createState() => _YtSearchResultsState();
}

class _YtSearchResultsState extends State<YtSearchResults> {
  static const _labels = {
    YtSearchType.all: 'الكل',
    YtSearchType.videos: 'فيديوهات',
    YtSearchType.playlists: 'قوائم تشغيل',
    YtSearchType.shorts: 'Shorts',
    YtSearchType.channels: 'قنوات',
  };

  // one controller per tab: the fading-out tab and the fading-in one are alive together for a moment
  final Map<YtSearchType, ScrollController> _ctl = {for (final t in YtSearchType.values) t: ScrollController()};
  ScrollController get _scroll => _ctl[_type]!;
  YtSearchType _type = YtSearchType.all;

  // "all" tab (the mixed first page + its own paging)
  final _all = _Tab<YtVideo>();
  // typed tabs
  final _videos = _Tab<YtVideo>();
  final _lists = _Tab<YtPlaylist>();
  final _shorts = _Tab<YtVideo>();
  final _channels = _Tab<YtChannel>();
  // rows of the "all" tab: first the ones found in the mixed page, then filled by the typed searches
  final _rowLists = <YtPlaylist>[];
  final _rowShorts = <YtVideo>[];
  final _rowChannels = <YtChannel>[];
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    for (final e in _ctl.entries) {
      e.value.addListener(() => _onScroll(e.key));
    }
    _absorb(widget.initial);
    _all.loaded = true;
    // the rows are filled in the background, in parallel, so they appear without waiting for each other
    unawaited(_prefetch(YtSearchType.playlists));
    unawaited(_prefetch(YtSearchType.channels));
    unawaited(_prefetch(YtSearchType.shorts));
  }

  @override
  void dispose() {
    _gen++;
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _absorb(YtPage p) {
    for (final v in p.videos) {
      if (v.isShort) {
        if (!_rowShorts.any((e) => e.id == v.id)) _rowShorts.add(v);
      } else if (!_all.items.any((e) => e.id == v.id)) {
        _all.items.add(v);
      }
    }
    for (final l in p.playlists) {
      if (!_rowLists.any((e) => e.id == l.id)) _rowLists.add(l);
    }
    for (final c in p.channels) {
      if (!_rowChannels.any((e) => e.id == c.id)) _rowChannels.add(c);
    }
    _all.next = p.next;
  }

  /// Reads the first page of a typed tab; the "all" rows take what it found.
  Future<void> _prefetch(YtSearchType t) async {
    final gen = _gen;
    try {
      final p = await YtApi.search(widget.query, type: t);
      if (!mounted || gen != _gen) return;
      setState(() {
        switch (t) {
          case YtSearchType.playlists:
            _fill(_lists, p.playlists, p.next);
            for (final l in p.playlists) {
              if (!_rowLists.any((e) => e.id == l.id)) _rowLists.add(l);
            }
          case YtSearchType.channels:
            _fill(_channels, p.channels, p.next);
            for (final c in p.channels) {
              if (!_rowChannels.any((e) => e.id == c.id)) _rowChannels.add(c);
            }
          case YtSearchType.shorts:
            _fill(_shorts, p.shorts, p.next);
            for (final v in p.shorts) {
              if (!_rowShorts.any((e) => e.id == v.id)) _rowShorts.add(v);
            }
          case YtSearchType.videos:
            _fill(_videos, p.longVideos, p.next);
          case YtSearchType.all:
            break;
        }
      });
    } catch (_) {
      // a failed prefetch only leaves its row out; the tab itself offers a retry when opened
    }
  }

  void _fill<T>(_Tab<T> tab, List<T> items, String? next) {
    tab.items
      ..clear()
      ..addAll(items);
    tab.next = next;
    tab.loaded = true;
    tab.error = null;
  }

  _Tab<Object?> _tabOf(YtSearchType t) {
    switch (t) {
      case YtSearchType.all:
        return _all;
      case YtSearchType.videos:
        return _videos;
      case YtSearchType.playlists:
        return _lists;
      case YtSearchType.shorts:
        return _shorts;
      case YtSearchType.channels:
        return _channels;
    }
  }

  static int _cap(int n, int max) => n > max ? max : n;

  void _select(YtSearchType t) {
    if (t == _type) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
      return;
    }
    setState(() => _type = t);
    final c = _ctl[t]!;
    if (c.hasClients) c.jumpTo(0);
    final tab = _tabOf(t);
    if (!tab.loaded && !tab.loading && t != YtSearchType.all) _loadMore(t);
  }

  void _onScroll(YtSearchType t) {
    final c = _ctl[t]!;
    if (t != _type || !c.hasClients || c.positions.length != 1) return;
    if (c.position.pixels > c.position.maxScrollExtent - 900) _loadMore(t);
  }

  /// Reads the next page of [t] (the first page when the tab was never opened).
  Future<void> _loadMore(YtSearchType t) async {
    final gen = _gen;
    final first = !_tabOf(t).loaded;
    switch (t) {
      case YtSearchType.all:
        return _page(_all, gen, t, _absorb, first: false);
      case YtSearchType.videos:
        return _page(_videos, gen, t, (p) => _append(_videos, p.longVideos, p.next), first: first);
      case YtSearchType.playlists:
        return _page(_lists, gen, t, (p) => _append(_lists, p.playlists, p.next), first: first);
      case YtSearchType.shorts:
        return _page(_shorts, gen, t, (p) => _append(_shorts, p.shorts, p.next), first: first);
      case YtSearchType.channels:
        return _page(_channels, gen, t, (p) => _append(_channels, p.channels, p.next), first: first);
    }
  }

  Future<void> _page(_Tab<Object?> tab, int gen, YtSearchType t, void Function(YtPage) apply, {required bool first}) async {
    if (tab.loading) return;
    if (!first && tab.next == null) return;
    setState(() {
      tab.loading = true;
      tab.error = null;
    });
    try {
      final p = await YtApi.search(widget.query, type: t, continuation: first ? null : tab.next);
      if (!mounted || gen != _gen) return;
      setState(() {
        apply(p);
        tab.loaded = true;
        tab.loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        tab.loading = false;
        tab.loaded = true;
        tab.error = e;
      });
    }
  }

  void _append<T>(_Tab<T> tab, List<T> items, String? next) {
    final known = <Object>{for (final e in tab.items) _key(e)};
    tab.items.addAll([for (final e in items) if (known.add(_key(e))) e]);
    tab.next = next;
  }

  Object _key(Object? e) => switch (e) {
        YtVideo v => v.id,
        YtPlaylist l => l.id,
        YtChannel c => c.id,
        _ => e ?? '',
      };

  // ------------------------------------------------------------------ actions
  void _openShort(YtVideo v, List<YtVideo> from) {
    final start = from.indexWhere((e) => e.id == v.id);
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => YtShortsScreen(initial: List.of(from), start: start < 0 ? 0 : start, topic: widget.query)),
    );
  }

  void _openVideo(YtVideo v) {
    if (v.isShort) {
      _openShort(v, _rowShorts.any((e) => e.id == v.id) ? _rowShorts : [v]);
    } else {
      openYtVideo(context, v);
    }
  }

  void _openChannel(YtChannel c) => openYtChannel(context, c);

  void _openPlaylist(YtPlaylist l) => showPlaylistChoice(context, l.toSearchItem());

  Widget _video(YtVideo v) => YtResultCard(
        video: v,
        onOpen: () => _openVideo(v),
        onChannel: v.channelId.isEmpty ? null : () => _openChannel(YtChannel(v.channelId, v.channel, v.avatar)),
        onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()),
        onListen: () => showListenSheet(context, v.url, title: v.title),
      );

  // ------------------------------------------------------------------ layout
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _chips(context),
      Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 120), child: KeyedSubtree(key: ValueKey(_type), child: _body(context)))),
    ]);
  }

  Widget _chips(BuildContext context) {
    final vk = context.vk;
    return Container(
      height: 50,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: vk.separator, width: 0.5))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 8),
        children: [
          for (final t in YtSearchType.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: Sp.sm),
              child: VkChip(label: _labels[t]!, selected: t == _type, onTap: () => _select(t)),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) => switch (_type) {
        YtSearchType.all => _allBody(context),
        YtSearchType.videos => _listBody<YtVideo>(context, _videos, YtSearchType.videos, (v) => _video(v), emptyText: 'مفيش فيديوهات'),
        YtSearchType.playlists => _listBody<YtPlaylist>(context, _lists, YtSearchType.playlists, (l) => _playlistRow(context, l), emptyText: 'مفيش قوائم تشغيل'),
        YtSearchType.shorts => _shortsBody(context),
        YtSearchType.channels => _listBody<YtChannel>(context, _channels, YtSearchType.channels, (c) => YtChannelRowTile(channel: c, onTap: () => _openChannel(c)), emptyText: 'مفيش قنوات'),
      };

  Widget _sectionHeader(BuildContext context, String title, YtSearchType more) {
    final vk = context.vk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.sm),
      child: Row(children: [
        Expanded(child: Text(title, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
        GestureDetector(
          onTap: () => _select(more),
          child: Row(children: [
            Text('عرض الكل', style: context.tt.labelMedium?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
            Ico(VI.chevron_left_rounded, size: 16, color: vk.accent),
          ]),
        ),
      ]),
    );
  }

  Widget _playlistsRow(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Sp.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionHeader(context, 'قوائم تشغيل', YtSearchType.playlists),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              itemCount: _cap(_rowLists.length, 12),
              separatorBuilder: (_, __) => const SizedBox(width: Sp.md),
              itemBuilder: (_, i) => YtPlaylistCard(playlist: _rowLists[i], onTap: () => _openPlaylist(_rowLists[i])),
            ),
          ),
        ]),
      );

  Widget _shortsRow(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Sp.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionHeader(context, 'Shorts', YtSearchType.shorts),
          SizedBox(
            height: 230,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              itemCount: _cap(_rowShorts.length, 14),
              separatorBuilder: (_, __) => const SizedBox(width: Sp.sm),
              itemBuilder: (_, i) => YtShortTile(video: _rowShorts[i], onTap: () => _openShort(_rowShorts[i], _rowShorts)),
            ),
          ),
        ]),
      );

  Widget _channelsRow(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Sp.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionHeader(context, 'قنوات', YtSearchType.channels),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              itemCount: _cap(_rowChannels.length, 12),
              separatorBuilder: (_, __) => const SizedBox(width: Sp.md),
              itemBuilder: (_, i) => YtChannelChip(channel: _rowChannels[i], onTap: () => _openChannel(_rowChannels[i])),
            ),
          ),
        ]),
      );

  /// The "All" tab: 4 videos, playlists row, shorts row, channels row, then the remaining videos with paging.
  Widget _allBody(BuildContext context) {
    final vs = _all.items;
    final head = _cap(vs.length, 4);
    final entries = <Widget Function()>[
      for (var i = 0; i < head; i++) () => _video(vs[i]),
      if (_rowLists.isNotEmpty) () => _playlistsRow(context),
      if (_rowShorts.isNotEmpty) () => _shortsRow(context),
      if (_rowChannels.isNotEmpty) () => _channelsRow(context),
      for (var i = head; i < vs.length; i++) () => _video(vs[i]),
    ];
    if (entries.isEmpty && _all.next == null) return const EmptyState(icon: VI.search_off_rounded, title: 'مفيش نتائج', subtitle: 'جرب كلمات تانية.');
    return ListView.builder(
      controller: _ctl[YtSearchType.all],
      padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl),
      cacheExtent: 900,
      itemCount: entries.length + 1,
      itemBuilder: (_, i) => i < entries.length ? entries[i]() : _footer(context, _all, YtSearchType.all),
    );
  }

  Widget _footer(BuildContext context, _Tab<Object?> tab, YtSearchType t) {
    if (tab.error != null) {
      return Padding(
        padding: const EdgeInsets.all(Sp.lg),
        child: Center(child: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _loadMore(t))),
      );
    }
    if (tab.loading || tab.next != null) {
      return const Padding(padding: EdgeInsets.all(Sp.lg), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))));
    }
    return const SizedBox(height: Sp.lg);
  }

  Widget _skeleton() => ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 3,
        itemBuilder: (_, __) => const Padding(
          padding: EdgeInsets.only(bottom: Sp.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AspectRatio(aspectRatio: 16 / 9, child: VkSkeleton(height: double.infinity, radius: Rd.xl)),
            SizedBox(height: 10),
            VkSkeleton(height: 14),
            SizedBox(height: 6),
            VkSkeleton(width: 140, height: 12),
          ]),
        ),
      );

  Widget _listBody<T>(BuildContext context, _Tab<T> tab, YtSearchType t, Widget Function(T) row, {required String emptyText}) {
    if (!tab.loaded || (tab.loading && tab.items.isEmpty)) return _skeleton();
    if (tab.error != null && tab.items.isEmpty) {
      final raw = rawError(tab.error!);
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(tab.error!),
        subtitle: raw.length > 160 ? raw.substring(0, 160) : raw,
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _loadMore(t)),
      );
    }
    if (tab.items.isEmpty) return EmptyState(icon: VI.search_off_rounded, title: emptyText, subtitle: 'جرب كلمات تانية.');
    return ListView.builder(
      controller: _ctl[t],
      padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl),
      cacheExtent: 900,
      itemCount: tab.items.length + 1,
      itemBuilder: (_, i) => i < tab.items.length ? row(tab.items[i]) : _footer(context, tab, t),
    );
  }

  Widget _shortsBody(BuildContext context) {
    final tab = _shorts;
    if (!tab.loaded || (tab.loading && tab.items.isEmpty)) return _skeleton();
    if (tab.error != null && tab.items.isEmpty) {
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(tab.error!),
        subtitle: '',
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: () => _loadMore(YtSearchType.shorts)),
      );
    }
    if (tab.items.isEmpty) return const EmptyState(icon: VI.search_off_rounded, title: 'مفيش Shorts', subtitle: 'جرب كلمات تانية.');
    return CustomScrollView(controller: _ctl[YtSearchType.shorts], slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: Sp.md, crossAxisSpacing: Sp.sm, childAspectRatio: 0.46),
          delegate: SliverChildBuilderDelegate(
            (_, i) => YtShortTile(video: tab.items[i], width: double.infinity, onTap: () => _openShort(tab.items[i], tab.items)),
            childCount: tab.items.length,
          ),
        ),
      ),
      SliverToBoxAdapter(child: _footer(context, tab, YtSearchType.shorts)),
    ]);
  }

  Widget _playlistRow(BuildContext context, YtPlaylist l) {
    final vk = context.vk;
    final digits = l.count.replaceAll(RegExp(r'[^\d٠-٩]'), '');
    return InkWell(
      onTap: () => _openPlaylist(l),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 8),
        child: Row(children: [
          SizedBox(
            width: 150,
            height: 84,
            child: Stack(children: [
              MediaThumb(url: l.thumbnail, width: 150, height: 84),
              PositionedDirectional(
                end: 0,
                top: 0,
                bottom: 0,
                width: 46,
                child: ClipRRect(
                  borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(Rd.lg)),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.62),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Ico(VI.playlist_play_rounded, size: 20, color: Colors.white),
                      if (digits.isNotEmpty) Text(digits, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.35)),
              if (l.channel.isNotEmpty) Text(l.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              const SizedBox(height: 3),
              Text('قائمة تشغيل${l.count.isEmpty ? '' : ' · ${l.count}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.accent, fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
      ),
    );
  }
}
