import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../subscriptions/auto_download.dart';
import '../subscriptions/auto_download_sheet.dart';
import '../player/listen.dart';
import 'yt_api.dart';
import 'yt_channel_widgets.dart';
import 'yt_login_screen.dart';
import 'yt_playlist_widgets.dart';
import 'yt_time.dart';
import 'yt_watch_screen.dart';

/// One channel: its latest 20 uploads (newest first by publish time), then more as you scroll.
class YtChannelScreen extends StatefulWidget {
  final YtChannel channel;
  const YtChannelScreen({super.key, required this.channel});
  @override
  State<YtChannelScreen> createState() => _YtChannelScreenState();
}

class _Item {
  final YtVideo video;
  final int order; // position in YouTube's own newest-first order
  final DateTime when; // approximate publish moment used for sorting
  const _Item(this.video, this.order, this.when);
}

class _YtChannelScreenState extends State<YtChannelScreen> {
  static const _pageSize = 20;
  final _scroll = ScrollController();
  final _all = <YtVideo>[];
  List<_Item> _sorted = const [];
  int _shown = _pageSize;
  String? _next;
  bool _loading = true;
  bool _more = false;
  Object? _err;
  int _token = 0;

  // "Playlists" tab
  int _tab = 0; // 0 videos, 1 playlists
  final _lists = <YtPlaylist>[];
  String? _listsNext;
  bool _listsLoading = false;
  bool _listsLoaded = false;
  Object? _listsErr;

  Future<void> _loadLists({bool more = false}) async {
    if (_listsLoading) return;
    setState(() {
      _listsLoading = true;
      _listsErr = null;
    });
    try {
      final p = await YtApi.fetchChannelPlaylists(widget.channel.id, continuation: more ? _listsNext : null);
      if (!mounted) return;
      final seen = {for (final l in _lists) l.id};
      _lists.addAll(p.playlists.where((l) => !seen.contains(l.id)));
      _listsNext = p.next;
      _listsLoaded = true;
    } catch (e) {
      if (mounted) _listsErr = e;
    } finally {
      if (mounted) setState(() => _listsLoading = false);
    }
  }

  void _selectTab(int t) {
    if (t == _tab) return;
    setState(() => _tab = t);
    if (t == 1 && !_listsLoaded && !_listsLoading) _loadLists();
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
    _loadWatched();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Items without readable dates inherit the previous item's moment, so YouTube's order is kept for them.
  void _resort() {
    var last = DateTime.now();
    final items = <_Item>[];
    for (var i = 0; i < _all.length; i++) {
      final w = parsePublished(_all[i].published);
      last = w?.at ?? last;
      items.add(_Item(_all[i], i, last));
    }
    items.sort((a, b) {
      final c = b.when.compareTo(a.when);
      return c != 0 ? c : a.order.compareTo(b.order);
    });
    _sorted = items;
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final p = await YtApi.fetchChannel(widget.channel.id);
      if (!mounted || token != _token) return;
      _all
        ..clear()
        ..addAll(p.videos);
      _next = p.next;
      _shown = _pageSize;
      _resort();
      setState(() {});
    } catch (e) {
      if (mounted && token == _token) setState(() => _err = e);
    } finally {
      if (mounted && token == _token) setState(() => _loading = false);
    }
  }

  void _onScroll() {
    if (_loading || _more) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) _showMore();
  }

  Future<void> _showMore() async {
    if (_shown < _sorted.length) {
      setState(() => _shown = (_shown + _pageSize).clamp(0, _sorted.length));
      return;
    }
    if (_next == null) return;
    final token = _token;
    setState(() => _more = true);
    try {
      final p = await YtApi.fetchChannel(widget.channel.id, continuation: _next);
      if (!mounted || token != _token) return;
      final seen = {for (final v in _all) v.id};
      _all.addAll(p.videos.where((v) => !seen.contains(v.id)));
      _next = p.next;
      _resort();
      setState(() => _shown = (_shown + _pageSize).clamp(0, _sorted.length));
    } catch (_) {
      if (mounted) setState(() => _next = null); // stop paging; pull to refresh retries
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  bool _watched = false;
  String get _autoUrl => 'https://www.youtube.com/channel/${widget.channel.id}/videos';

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
    final ok = await showAutoDownloadSheet(context, url: _autoUrl, title: widget.channel.title);
    if (ok && mounted) setState(() => _watched = true);
  }

  Future<void> _signIn() async {
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const YtLoginScreen()));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Scaffold(
      backgroundColor: vk.bg,
      appBar: AppBar(
        backgroundColor: vk.bg,
        elevation: 0,
        titleSpacing: 0,
        title: Row(children: [
          YtAvatar(widget.channel.thumbnail, radius: 15),
          const SizedBox(width: Sp.md),
          Expanded(child: Text(widget.channel.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium)),
        ]),
        actions: [
          IconButton(
            tooltip: _watched ? 'التحميل التلقائي شغّال' : 'اشتراك تلقائي',
            icon: Ico(_watched ? VI.check_circle_outline_rounded : VI.schedule_rounded, color: vk.accent, size: 22),
            onPressed: _toggleAuto,
          ),
        ],
      ),
      body: Column(children: [
        _tabs(vk),
        Expanded(child: _tab == 1 ? _playlistsBody(vk) : _body(vk)),
      ]),
    );
  }

  Widget _tabs(VkTokens vk) {
    Widget chip(int i, String label) {
      final sel = _tab == i;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: Sp.sm),
        child: GestureDetector(
          onTap: () => _selectTab(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: sel ? vk.primary : vk.surfaceAlt, borderRadius: BorderRadius.circular(17)),
            child: Text(label, style: context.tt.labelMedium?.copyWith(color: sel ? vk.onPrimary : vk.text, fontWeight: FontWeight.w600)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.sm),
      child: Row(children: [chip(0, 'الفيديوهات'), chip(1, 'قوائم التشغيل')]),
    );
  }

  Widget _playlistsBody(VkTokens vk) {
    if (_listsLoading && _lists.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_listsErr != null && _lists.isEmpty) {
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(_listsErr!),
        subtitle: 'مقدرناش نحمّل قوائم التشغيل.',
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _loadLists),
      );
    }
    if (_lists.isEmpty) {
      return const EmptyState(icon: VI.playlist_play_rounded, title: 'مفيش قوائم تشغيل', subtitle: 'القناة دي ماعملتش قوائم تشغيل.');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.lg, Sp.xl),
      child: Column(children: [
        Wrap(spacing: Sp.md, runSpacing: Sp.lg, children: [
          for (final l in _lists) YtPlaylistCard(playlist: l, onTap: () => openPlaylist(context, l)),
        ]),
        if (_listsNext != null) ...[
          const SizedBox(height: Sp.lg),
          _listsLoading
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : TextButton(onPressed: () => _loadLists(more: true), child: const Text('عرض المزيد')),
        ],
      ]),
    );
  }

  Widget _body(VkTokens vk) {
    if (_loading && _sorted.isEmpty) {
      return ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 8,
        separatorBuilder: (_, __) => const SizedBox(height: Sp.xs),
        itemBuilder: (_, __) => const YtCompactSkeleton(),
      );
    }
    if (_err != null && _sorted.isEmpty) {
      if (YtApi.isAuthError(_err!)) {
        return ListView(padding: const EdgeInsets.all(Sp.lg), children: [YtReauthCard(onSignIn: _signIn)]);
      }
      return EmptyState(
        icon: VI.wifi_off_rounded,
        title: friendlyError(_err!),
        subtitle: 'مقدرناش نحمّل فيديوهات القناة.',
        action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _load),
      );
    }
    if (_sorted.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
          SizedBox(
            height: 360,
            child: EmptyState(icon: VI.search_off_rounded, title: 'مفيش فيديوهات', subtitle: 'القناة دي مفيهاش فيديوهات منشورة.'),
          ),
        ]),
      );
    }
    final shown = _sorted.take(_shown).toList();
    final hasMore = _shown < _sorted.length || _next != null;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.xl),
        itemCount: shown.length + 1,
        itemBuilder: (context, i) {
          if (i == shown.length) {
            if (_more) return const Padding(padding: EdgeInsets.all(Sp.lg), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))));
            return hasMore
                ? Center(child: TextButton(onPressed: _showMore, child: const Text('عرض المزيد')))
                : const SizedBox(height: Sp.md);
          }
          final v = shown[i].video;
          return YtCompactRow(
            video: v,
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtWatchScreen(video: v))),
            onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()),
            onListen: () => showListenSheet(context, v.url, title: v.title),
          );
        },
      ),
    );
  }
}
