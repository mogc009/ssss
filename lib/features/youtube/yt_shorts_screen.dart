import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../formats/format_sheet.dart';
import '../player/listen.dart';
import 'yt_api.dart';
import 'yt_channel_api.dart';

/// The Shorts viewer: one short per page, swipe up / down to move between them, the current one
/// plays by itself and the next one is prepared in advance. A small download button sits on the side.
class YtShortsScreen extends StatefulWidget {
  /// Shorts already known (from the feed or from search results). May be empty: then [topic] is searched.
  final List<YtVideo> initial;
  final int start;

  /// More shorts are loaded for this topic while swiping.
  final String topic;
  const YtShortsScreen({super.key, this.initial = const [], this.start = 0, this.topic = 'شورتس'});

  @override
  State<YtShortsScreen> createState() => _YtShortsScreenState();
}

class _Slot {
  VideoPlayerController? c;
  bool loading = false;
  bool failed = false;
  int token = 0;
}

/// Stream urls resolved ahead of time (id -> stream), so a swipe finds the address already waiting.

class _YtShortsScreenState extends State<YtShortsScreen> {
  late final PageController _pc;
  final _items = <YtVideo>[];
  final _slots = <int, _Slot>{};
  final _ids = <String>{};
  int _index = 0;
  String? _next;
  bool _loadingList = true;
  bool _moreList = false;
  Object? _err;
  bool _paused = false;
  bool _muted = false;
  bool _hint = true;
  Timer? _hintTimer;

  @override
  void initState() {
    super.initState();
    for (final v in widget.initial) {
      if (_ids.add(v.id)) _items.add(v);
    }
    _index = widget.start.clamp(0, _items.isEmpty ? 0 : _items.length - 1);
    _pc = PageController(initialPage: _index);
    _hintTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _hint = false);
    });
    if (_items.isEmpty) {
      _loadFirst();
    } else {
      _loadingList = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focus();
        if (_items.length < 6) _fetchMore(); // a short seed list: bring more right away
      });
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    for (final s in _slots.values) {
      s.token++;
      s.c?.dispose();
    }
    _slots.clear();
    _pc.dispose();
    super.dispose();
  }

  Future<void> _loadFirst() async {
    setState(() {
      _loadingList = true;
      _err = null;
    });
    try {
      final p = await YtChannelApi.shorts(widget.topic);
      if (!mounted) return;
      for (final v in p.videos) {
        if (_ids.add(v.id)) _items.add(v);
      }
      _next = p.next;
      _exhausted = p.next == null;
      setState(() => _loadingList = false);
      if (_items.isEmpty) {
        setState(() => _err = 'مفيش شورتس دلوقتي');
      } else {
        _focus();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingList = false;
          _err = e;
        });
      }
    }
  }

  Future<void> _fetchMore() async {
    if (_moreList || _exhausted) return;
    _moreList = true;
    try {
      final p = await YtChannelApi.shorts(widget.topic, continuation: _next);
      if (!mounted) return;
      var added = 0;
      for (final v in p.videos) {
        if (_ids.add(v.id)) {
          _items.add(v);
          added++;
        }
      }
      _next = p.next;
      if (p.next == null) _exhausted = true;
      if (added > 0) {
        setState(() {});
        _ensure(_index + 1);
      }
    } catch (_) {
      _exhausted = true; // paging simply stops; swiping back still works
    } finally {
      _moreList = false;
    }
  }

  bool _exhausted = false;

  // ------------------------------------------------------------------ players

  final _streams = <String, Future<PreviewStream>>{};

  /// A playable address for one short: YouTube's player API first (fast), yt-dlp only if that fails.
  Future<PreviewStream> _resolve(YtVideo v, {bool slow = false}) {
    if (slow) _streams.remove(v.id);
    final f = _streams.putIfAbsent(v.id, () async {
      if (!slow) {
        try {
          return await YtChannelApi.fastStream(v.id).timeout(const Duration(seconds: 7));
        } catch (_) {}
      }
      return Engine.previewStream(v.url).timeout(const Duration(seconds: 45));
    });
    f.then((_) {}, onError: (Object _) {
      _streams.remove(v.id);
    });
    return f;
  }

  void _focus() {
    for (final e in _slots.entries) {
      if (e.key != _index) e.value.c?.pause();
    }
    _ensure(_index);
    _ensure(_index + 1);
    // look further ahead: only the (cheap) addresses and the cover pictures, not the players
    for (var k = _index + 2; k <= _index + 4 && k < _items.length; k++) {
      _resolve(_items[k]);
    }
    for (var k = _index + 1; k <= _index + 3 && k < _items.length; k++) {
      final t = _items[k].thumbnail;
      if (t.isNotEmpty) precacheImage(NetworkImage(t), context).catchError((_) {});
    }
    final stale = [for (final k in _slots.keys) if ((k - _index).abs() > 1) k];
    for (final k in stale) {
      final s = _slots.remove(k)!;
      s.token++;
      s.c?.removeListener(_tick);
      s.c?.dispose();
    }
    // forget addresses that fell out of the window (a stale resolve is simply never used)
    final keep = <String>{
      for (var k = _index - 2; k <= _index + 4; k++)
        if (k >= 0 && k < _items.length) _items[k].id,
    };
    _streams.removeWhere((id, _) => !keep.contains(id));
    final cur = _slots[_index]?.c;
    if (cur != null && !_paused) cur.play();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  Future<VideoPlayerController?> _open(YtVideo v, _Slot slot, int token, {required bool slow}) async {
    final s = await _resolve(v, slow: slow);
    if (!mounted || token != slot.token) return null;
    final c = VideoPlayerController.networkUrl(Uri.parse(s.url), httpHeaders: s.headers);
    try {
      await c.initialize();
    } catch (e) {
      await c.dispose();
      rethrow;
    }
    if (!mounted || token != slot.token) {
      await c.dispose();
      return null;
    }
    return c;
  }

  Future<void> _ensure(int i) async {
    if (i < 0 || i >= _items.length) return;
    final slot = _slots.putIfAbsent(i, _Slot.new);
    if (slot.c != null || slot.loading) return;
    slot.loading = true;
    slot.failed = false;
    final token = ++slot.token;
    if (mounted) setState(() {});
    try {
      VideoPlayerController? c;
      try {
        c = await _open(_items[i], slot, token, slow: false);
      } catch (_) {
        // the quick address did not play: ask yt-dlp for a proper one
        if (!mounted || token != slot.token) return;
        c = await _open(_items[i], slot, token, slow: true);
      }
      if (c == null) return;
      await c.setLooping(true);
      await c.setVolume(_muted ? 0 : 1);
      slot.c = c;
      if (i == _index) c.addListener(_tick);
      if (i == _index && !_paused) await c.play();
      slot.loading = false;
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted || token != slot.token) return;
      slot.loading = false;
      slot.failed = true;
      setState(() {});
    }
  }

  void _onPage(int i) {
    _slots[_index]?.c?.removeListener(_tick);
    setState(() {
      _index = i;
      _hint = false;
      _paused = false;
    });
    _slots[i]?.c?.addListener(_tick);
    _focus();
    if (i >= _items.length - 3) _fetchMore();
  }

  void _toggle() {
    final c = _slots[_index]?.c;
    if (c == null) return;
    setState(() => _paused = c.value.isPlaying);
    c.value.isPlaying ? c.pause() : c.play();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    for (final s in _slots.values) {
      s.c?.setVolume(_muted ? 0 : 1);
    }
  }

  // ------------------------------------------------------------------ actions

  YtVideo get _cur => _items[_index];

  Future<void> _holdFor(Future<void> Function() action) async {
    final c = _slots[_index]?.c;
    final was = c?.value.isPlaying ?? false;
    c?.pause();
    await action();
    if (mounted && was) _slots[_index]?.c?.play();
  }

  Future<void> _download() => _holdFor(() => showFormatSheet(context, _cur.url, seed: _cur.toSearchItem()));
  Future<void> _listen() => _holdFor(() => showListenSheet(context, _cur.url, title: _cur.title));

  Future<void> _share() async {
    try {
      await const MethodChannel('vidora/engine').invokeMethod('shareText', 'https://www.youtube.com/shorts/${_cur.id}');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: 'https://www.youtube.com/shorts/${_cur.id}'));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ الرابط')));
    }
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    if (_loadingList) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    if (_items.isEmpty) {
      return Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Ico(VI.smart_display_rounded, size: 40, color: Colors.white54),
            const SizedBox(height: Sp.md),
            Text(_err == null ? 'مفيش شورتس' : friendlyError(_err!), style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: Sp.md),
            VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _loadFirst),
          ]),
        ),
        PositionedDirectional(top: top + 6, start: 4, child: _plain(VI.arrow_back_rounded, 'رجوع', () => Navigator.maybePop(context))),
      ]);
    }
    return Stack(children: [
      PageView.builder(
        controller: _pc,
        scrollDirection: Axis.vertical,
        onPageChanged: _onPage,
        itemCount: _items.length,
        itemBuilder: (context, i) => _page(context, vk, i),
      ),
      // soft dark fade at the very top so the white icons stay readable (no bar, no pill)
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: top + 96,
        child: const IgnorePointer(
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x8C000000), Colors.transparent]))),
        ),
      ),
      PositionedDirectional(top: top + 6, start: 4, child: _plain(VI.arrow_back_rounded, 'رجوع', () => Navigator.maybePop(context))),
      PositionedDirectional(
        top: top + 6,
        start: 0,
        end: 0,
        height: 44,
        child: const IgnorePointer(
          child: Center(child: Text('Shorts', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)]))),
        ),
      ),
      PositionedDirectional(
        top: top + 6,
        end: 4,
        child: Tooltip(
          message: _muted ? 'تشغيل الصوت' : 'كتم الصوت',
          child: GestureDetector(
            onTap: _toggleMute,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(width: 44, height: 44, child: Center(child: _shadowed(Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 20, color: Colors.white), Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 20, color: Colors.black)))),
          ),
        ),
      ),
    ]);
  }

  /// A white glyph with a soft blurred shadow under it (no circle, no card behind it).
  Widget _shadowed(Widget glyph, Widget dark) {
    return Stack(alignment: Alignment.center, children: [
      Opacity(opacity: 0.5, child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 1.6, sigmaY: 1.6), child: dark)),
      glyph,
    ]);
  }

  Widget _plain(VIcon icon, String label, VoidCallback onTap, {double size = 20}) {
    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(child: _shadowed(Ico(icon, size: size, color: Colors.white), Ico(icon, size: size, color: Colors.black))),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, VkTokens vk, int i) {
    final v = _items[i];
    final slot = _slots[i];
    final c = slot?.c;
    final size = MediaQuery.sizeOf(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    final current = i == _index;
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: Colors.black),
      // the cover shows at once; the video fades in over it as soon as its first frame is ready
      if (c == null || !c.value.isInitialized)
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Image.network(v.thumbnail, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        )
      else
        Image.network(v.thumbnail, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
      if (c != null && c.value.isInitialized)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 260),
          builder: (_, o, child) => Opacity(opacity: o, child: child),
          child: FittedBox(
            fit: c.value.aspectRatio < 1 ? BoxFit.cover : BoxFit.contain,
            child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
          ),
        ),
      // tap = play / pause
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: current ? _toggle : null)),
      if (slot != null && slot.loading) const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))),
      if (slot != null && slot.failed)
        Center(
          child: GestureDetector(
            onTap: () {
              slot.failed = false;
              _ensure(i);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(20)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Ico(VI.refresh_rounded, size: 18, color: Colors.white),
                SizedBox(width: 8),
                Text('مقدرتش أشغّله، اضغط للمحاولة', style: TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            ),
          ),
        ),
      if (current && _paused && c != null)
        IgnorePointer(
          child: Center(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
              child: const Ico(VI.play_arrow_rounded, size: 26, color: Colors.white),
            ),
          ),
        ),
      // soft shade under the text
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: size.height * 0.36,
        child: const IgnorePointer(
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xCC000000)]))),
        ),
      ),
      // side actions: icons only (22dp white, soft shadow), bottom-left in RTL, above the progress line
      PositionedDirectional(
        end: 10,
        bottom: bottom + 70,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _action(VI.download_rounded, 'تحميل', _download),
          const SizedBox(height: 18),
          _action(VI.headphones_rounded, 'استماع', _listen),
          const SizedBox(height: 18),
          _action(VI.share_rounded, 'مشاركة', _share),
        ]),
      ),
      // title + channel
      PositionedDirectional(
        start: 14,
        end: 64,
        bottom: bottom + 24,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (v.channel.isNotEmpty)
            Text(v.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, shadows: [Shadow(color: Color(0x99000000), blurRadius: 5)])),
          const SizedBox(height: 4),
          Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.35, shadows: [Shadow(color: Color(0x99000000), blurRadius: 5)])),
          if (v.views.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(v.views, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
          ],
        ]),
      ),
      // first open only: a short centered hint that fades out by itself (never over the title)
      if (i == 0)
        Positioned(
          left: 0,
          right: 0,
          top: size.height * 0.5 - 18,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: current && _hint ? 1 : 0,
              duration: const Duration(milliseconds: 400),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(16)),
                  child: const Text('اسحب لأعلى للتالي', style: TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
            ),
          ),
        ),
      // thin white progress bar (scrub by dragging near the bottom edge)
      if (current && c != null && c.value.isInitialized)
        Positioned(left: 0, right: 0, bottom: bottom, child: _ThinBar(c)),
    ]);
  }

  Widget _action(VIcon icon, String label, VoidCallback onTap) {
    const shadow = [Shadow(color: Color(0xB3000000), blurRadius: 5)];
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 48,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _shadowed(Ico(icon, size: 22, color: Colors.white), Ico(icon, size: 22, color: Colors.black)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 10, shadows: shadow)),
        ]),
      ),
    );
  }
}

/// A 3dp white progress line with a generous touch area for scrubbing.
class _ThinBar extends StatelessWidget {
  final VideoPlayerController c;
  const _ThinBar(this.c);

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, box) {
      void seek(double dx) {
        final d = c.value.duration.inMilliseconds;
        if (d <= 0) return;
        var f = (dx / box.maxWidth).clamp(0.0, 1.0);
        if (rtl) f = 1 - f;
        c.seekTo(Duration(milliseconds: (d * f).round()));
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) => seek(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
        onTapDown: (d) => seek(d.localPosition.dx),
        child: SizedBox(
          height: 22,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (_, v, __) {
                final total = v.duration.inMilliseconds;
                final f = total <= 0 ? 0.0 : (v.position.inMilliseconds / total).clamp(0.0, 1.0);
                return Container(
                  height: 3,
                  color: Colors.white24,
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(widthFactor: f, child: Container(color: Colors.white)),
                );
              },
            ),
          ),
        ),
      );
    });
  }
}
