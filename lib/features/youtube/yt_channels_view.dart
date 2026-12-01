import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import 'yt_api.dart';
import 'yt_channel_screen.dart';
import 'yt_channel_widgets.dart';
import 'yt_login_screen.dart';
import 'yt_watch_screen.dart';

/// Disk cache for the channels tab: instant first paint, refreshed in the background.
class YtChannelCache {
  static const _listKey = 'ytc_list';
  static String _vk(String id) => 'ytc_v_$id';

  static Future<List<YtChannel>> loadChannels() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_listKey);
      if (raw == null) return const [];
      return [
        for (final e in (jsonDecode(raw) as List).whereType<Map>()) YtChannel(e['id'].toString(), e['title'].toString(), e['thumbnail'].toString()),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveChannels(List<YtChannel> l) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_listKey, jsonEncode([for (final c in l) {'id': c.id, 'title': c.title, 'thumbnail': c.thumbnail}]));
    } catch (_) {}
  }

  /// Cached uploads of one channel and when they were fetched.
  static Future<(List<YtVideo>, DateTime?)> loadVideos(String id) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_vk(id));
      if (raw == null) return (<YtVideo>[], null);
      final j = jsonDecode(raw) as Map;
      return (
        [for (final e in (j['items'] as List).whereType<Map>()) YtVideo.fromMap(e)],
        DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
      );
    } catch (_) {
      return (<YtVideo>[], null);
    }
  }

  static Future<void> saveVideos(String id, List<YtVideo> v) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_vk(id), jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'items': [for (final x in v.take(20)) x.toMap()]}));
    } catch (_) {}
  }
}

class _ChState {
  List<YtVideo> videos = const [];
  bool loading = false; // a network fetch is queued or running
  bool loaded = false; // a fetch completed OK (or cache was read)
  bool fresh = false; // refreshed from the network this session
  bool cacheTried = false;
  Object? err;
}

/// "قنواتي": every subscribed channel with its latest three uploads.
class YtChannelsView extends StatefulWidget {
  const YtChannelsView({super.key});
  @override
  State<YtChannelsView> createState() => _YtChannelsViewState();
}

class _YtChannelsViewState extends State<YtChannelsView> {
  static const _parallel = 3;
  List<YtChannel> _channels = const [];
  bool _loadingList = true;
  Object? _listErr;
  final _state = <String, _ChState>{};
  final _queue = <String>[];
  int _running = 0;
  int _gen = 0; // bumps on refresh so stale responses are dropped

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final cached = await YtChannelCache.loadChannels();
    if (!mounted) return;
    if (cached.isNotEmpty) setState(() => _channels = cached);
    await _loadList();
  }

  Future<void> _loadList() async {
    setState(() {
      _loadingList = true;
      _listErr = null;
    });
    try {
      final all = <YtChannel>[];
      final seen = <String>{};
      String? next;
      var pages = 0;
      do {
        final p = await YtApi.fetch('channels', continuation: next);
        for (final c in p.channels) {
          if (seen.add(c.id)) all.add(c);
        }
        next = p.next;
        pages++;
      } while (next != null && pages < 4);
      if (!mounted) return;
      setState(() => _channels = all);
      YtChannelCache.saveChannels(all);
    } catch (e) {
      if (!mounted) return;
      // keep showing cached channels when we have them
      if (_channels.isEmpty) setState(() => _listErr = e);
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  Future<void> _refresh() async {
    _gen++;
    _queue.clear();
    for (final s in _state.values) {
      s.fresh = false;
      s.loading = false;
      s.err = null;
    }
    setState(() {});
    await _loadList();
    if (mounted) setState(() {}); // rows re-run _ensure when rebuilt
  }

  /// Called when a channel row is first built: cached uploads show at once, then the network refreshes them.
  void _ensure(YtChannel c) {
    final st = _state.putIfAbsent(c.id, _ChState.new);
    if (!st.cacheTried) {
      st.cacheTried = true;
      YtChannelCache.loadVideos(c.id).then((r) {
        if (!mounted) return;
        if (r.$1.isNotEmpty && !st.fresh) setState(() => st.videos = r.$1.take(3).toList());
        st.loaded = r.$1.isNotEmpty;
      });
    }
    if (!st.fresh && !st.loading && st.err == null) _enqueue(c.id);
  }

  void _enqueue(String id) {
    final st = _state[id]!;
    st.loading = true;
    _queue.add(id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    _pump();
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      _running++;
      final gen = _gen;
      _fetchOne(id, gen).whenComplete(() {
        _running--;
        _pump();
      });
    }
  }

  Future<void> _fetchOne(String id, int gen) async {
    final st = _state[id]!;
    try {
      final p = await YtApi.fetchChannel(id);
      if (!mounted || gen != _gen) return;
      setState(() {
        st.videos = p.videos.take(3).toList();
        st.loaded = true;
        st.fresh = true;
        st.err = null;
        st.loading = false;
      });
      YtChannelCache.saveVideos(id, p.videos);
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        st.err = e;
        st.loading = false;
      });
    }
  }

  void _retry(String id) {
    final st = _state[id];
    if (st == null) return;
    setState(() => st.err = null);
    _enqueue(id);
  }

  Future<void> _signIn() async {
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const YtLoginScreen()));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    if (_channels.isEmpty) {
      if (_loadingList) return const _ChannelsSkeleton();
      if (_listErr != null) {
        if (YtApi.isAuthError(_listErr!)) {
          return ListView(padding: const EdgeInsets.all(Sp.lg), children: [YtReauthCard(onSignIn: _signIn)]);
        }
        return EmptyState(
          icon: VI.wifi_off_rounded,
          title: friendlyError(_listErr!),
          subtitle: 'مقدرناش نجيب قنواتك. تأكد من الاتصال وحاول تاني.',
          action: VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _loadList),
        );
      }
      return EmptyState(
        icon: VI.person_rounded,
        title: 'مفيش قنوات',
        subtitle: 'مفيش اشتراكات على حسابك لسه. اشترك في قنوات على يوتيوب وهتظهر هنا.',
        action: VkButton(label: 'تحديث', mode: VkButtonMode.secondary, expand: false, onPressed: _loadList),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.xs, Sp.lg, Sp.xl),
        itemCount: _channels.length,
        cacheExtent: 400,
        itemBuilder: (context, i) {
          final c = _channels[i];
          _ensure(c);
          return _section(vk, c, _state[c.id]!);
        },
      ),
    );
  }

  Widget _section(VkTokens vk, YtChannel c, _ChState st) {
    void open() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtChannelScreen(channel: c)));
    final Widget body;
    if (st.videos.isNotEmpty) {
      body = Column(children: [
        for (final v in st.videos)
          YtCompactRow(
            video: v,
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => YtWatchScreen(video: v))),
            onDownload: () => showFormatSheet(context, v.url, seed: v.toSearchItem()),
            onListen: () => showListenSheet(context, v.url, title: v.title),
          ),
      ]);
    } else if (st.err != null) {
      body = YtApi.isAuthError(st.err!)
          ? YtReauthCard(onSignIn: _signIn)
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Sp.sm),
              child: Row(children: [
                Ico(VI.wifi_off_rounded, size: 18, color: vk.textTertiary),
                const SizedBox(width: Sp.sm),
                Expanded(child: Text('مقدرناش نحمّل فيديوهات القناة دي.', style: context.tt.bodySmall)),
                TextButton(onPressed: () => _retry(c.id), child: const Text('إعادة المحاولة')),
              ]),
            );
    } else if (st.fresh) {
      body = Padding(padding: const EdgeInsets.symmetric(vertical: Sp.sm), child: Text('مفيش فيديوهات منشورة في القناة دي.', style: context.tt.bodySmall));
    } else {
      body = const Column(children: [YtCompactSkeleton(), YtCompactSkeleton(), YtCompactSkeleton()]);
    }
    return Container(
      margin: const EdgeInsets.only(bottom: Sp.md),
      padding: const EdgeInsets.fromLTRB(Sp.md, Sp.sm, Sp.md, Sp.sm),
      decoration: BoxDecoration(color: vk.surface, borderRadius: BorderRadius.circular(Rd.xl), border: Border.all(color: vk.separator, width: 0.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: open,
          borderRadius: BorderRadius.circular(Rd.lg),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              YtAvatar(c.thumbnail, radius: 18),
              const SizedBox(width: Sp.md),
              Expanded(child: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall)),
              TextButton(onPressed: open, child: const Text('عرض الكل')),
            ]),
          ),
        ),
        body,
      ]),
    );
  }
}

class _ChannelsSkeleton extends StatelessWidget {
  const _ChannelsSkeleton();
  @override
  Widget build(BuildContext context) => ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(Sp.lg),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(height: Sp.lg),
        itemBuilder: (_, __) => const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [VkSkeleton(width: 36, height: 36, radius: 18), SizedBox(width: Sp.md), VkSkeleton(width: 140, height: 14)]),
          SizedBox(height: Sp.sm),
          YtCompactSkeleton(),
          YtCompactSkeleton(),
        ]),
      );
}
