import 'dart:async';
import '../../core/widgets/preparation_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/player/watch_player.dart';
import '../../core/player/watch_history.dart';
import '../../core/player/listen_history.dart';
import '../../core/engine/engine.dart';
import '../../core/diagnostics/logger.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../browser/browser_screen.dart';
import '../formats/format_sheet.dart';
import '../../core/player/play.dart';
import '../player/listen.dart';
import '../player/markers_sheet.dart';
import '../search/search_screen.dart' show openSearch;
import 'yt_api.dart';
import 'yt_channel_widgets.dart';
import 'yt_description.dart';
import 'yt_login_screen.dart';
import 'yt_result_widgets.dart';
import 'yt_watch_sheet.dart';

/// The in-app video page, laid out like YouTube: the player on top (play / pause, seek bar, next /
/// previous, full screen), then the title with "المزيد", the channel with subscribe, like / save /
/// download / listen / share, and the related videos. Tapping a related video plays it right here
/// (back returns to the previous one); when a video ends the next related one starts by itself.
class YtWatchScreen extends StatefulWidget {
  final YtVideo video;
  final Duration? start;
  final Stopwatch? startup;
  const YtWatchScreen({super.key, required this.video, this.start, this.startup});
  @override
  State<YtWatchScreen> createState() => _YtWatchScreenState();
}

class _YtWatchScreenState extends State<YtWatchScreen> {
  static const _native = MethodChannel('vidora/engine');

  late YtVideo _cur = widget.video;
  final _history = <YtVideo>[];

  WatchPlayer? _vc;
  WatchPlayer? _pendingWatch;
  int? _relatedPrefetchToken;
  Duration? _resumeAfterFailure;
  bool _streamLoading = true;
  bool _opening = false;
  String? _streamErr;
  PlaybackLookup? _lookup;
  PlaybackLookup? _qualityLookup;
  WatchPlayer? _incomingQuality;
  int? _switchingHeight;
  bool _committingQuality = false;
  bool _retryCached = false;
  bool _refreshLink = false;
  int _token = 0;

  YtWatchDetails? _details;
  Object? _dataErr;
  final _related = <YtVideo>[];
  String? _relNext;
  bool _relLoading = false;

  final _scroll = ScrollController();
  bool _controls = true;
  Timer? _hide;
  bool _fs = false;
  bool _autoNext = true;
  bool _ended = false;
  PreviewStream? _ps;
  String _psAudioUrl = '';
  int _maxH = 0;
  bool _manual = false;
  bool _audioOnly = false;
  int _checkpoint = -1;
  Offset _doubleTapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // the state already starts in "loading": read the stream and the page data in parallel
    final tok = ++_token;
    unawaited(_loadStream(_cur, tok, resume: widget.start, startup: widget.startup));
    unawaited(_loadData(_cur, tok));
  }

  @override
  void dispose() {
    _lookup?.cancel();
    _token++;
    _hide?.cancel();
    _scroll.dispose();
    _releasePlayer();
    if (_fs) _setFullscreen(false);
    super.dispose();
  }

  // ------------------------------------------------------------------ loading
  void _releasePlayer() {
    _cancelQualityChange();
    _pendingWatch?.dispose();
    _pendingWatch = null;
    final c = _vc;
    if (c != null && c.value.isInitialized) {
      unawaited(WatchHistory.save(_cur.id, _title, _ended ? Duration.zero : c.value.position));
    }
    _vc = null;
    c?.removeListener(_tick);
    c?.dispose();
  }

  void _cancelQualityChange() {
    _qualityLookup?.cancel();
    _qualityLookup = null;
    _incomingQuality?.dispose();
    _incomingQuality = null;
    _switchingHeight = null;
    _committingQuality = false;
  }

  /// Starts [v]: the stream (to play) and the page data (details + related) are read in parallel.
  void _start(YtVideo v, {Stopwatch? startup}) {
    _releasePlayer();
    _hide?.cancel();
    final tok = ++_token;
    setState(() {
      _ps = null;
      _psAudioUrl = '';
      _resumeAfterFailure = null;
      _retryCached = _refreshLink = false;
      _manual = false;
      _checkpoint = -1;
      _audioOnly = false;
      _cur = v;
      _details = null;
      _dataErr = null;
      _related.clear();
      _relNext = null;
      _relLoading = false;
      _streamLoading = true;
      _streamErr = null;
      _ended = false;
      _controls = true;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadStream(v, tok, startup: startup));
    unawaited(_loadData(v, tok));
  }

  /// Opens another video on this page and remembers the current one for the back button.
  void _goto(YtVideo v) {
    if (v.id == _cur.id) return;
    final startup = Stopwatch()..start();
    _history.add(_cur);
    _start(v, startup: startup);
  }

  Future<void> _loadStream(YtVideo v, int tok, {Duration? resume, Stopwatch? startup}) async {
    _lookup?.cancel();
    final lookup = _lookup = PlaybackLookup();
    _opening = false;
    final cached = _retryCached ? _ps : null;
    var audioUrl = cached == null ? '' : _psAudioUrl;
    final refresh = _refreshLink;
    _retryCached = false;
    final timer = startup ?? (Stopwatch()..start());
    _resumeAfterFailure = resume;
    int? resolvedMs;
    bool opening = false;
    WatchPlayer? pending;
    bool current() => mounted && tok == _token && identical(_lookup, lookup);
    try {
      if (!_manual && cached == null) {
        final preferred = await WatchPlayer.channel.invokeMethod<int>('preferred')
            .timeout(const Duration(milliseconds: 350), onTimeout: () => null) ?? 0;
        if (!current()) return;
        _maxH = preferred;
      }
      var stream = cached ?? await lookup.resolve(v.url, _maxH, fallback: refresh);
      if (!current()) return;
      if (cached == null && _maxH > 0) {
        final options = stream.qualities.where((q) => q.url.isNotEmpty && q.height <= _maxH && (q.muxed || q.audioUrl.isNotEmpty)).toList()
          ..sort((a, b) => b.height.compareTo(a.height));
        if (options.isNotEmpty) {
          final q = options.first;
          stream = PreviewStream(q.url, q.headers, height: q.height, qualities: stream.qualities, audioTracks: stream.audioTracks);
          audioUrl = q.audioUrl;
        }
      }
      resolvedMs = timer.elapsedMilliseconds;
      _ps = stream;
      _psAudioUrl = audioUrl;
      opening = true;
      setState(() => _opening = true);
      final c = WatchPlayer();
      pending = _pendingWatch = c;
      await c.open(stream.url, stream.headers, audio: audioUrl, start: resume,
          autoPlay: true, fastStart: true, waitForFirstFrame: true);
      if (!current()) return;
      timer.stop();
      DiagLog.add('playback', 'stage=first_frame elapsedMs=${timer.elapsedMilliseconds} resolveMs=$resolvedMs');
      if (_audioOnly) await c.audio(true);
      if (!current()) return;
      c.addListener(_tick);
      pending = _pendingWatch = null;
      setState(() {
        _vc = c;
        _resumeAfterFailure = null;
        _streamLoading = false;
        _refreshLink = false;
      });
      unawaited(_prefetchRelatedWhenReady(tok));
      _poke();
    } catch (e) {
      if (!current()) return;
      if (e is AdultBlockedException) {
        Navigator.of(context).maybePop();
        return;
      }
      DiagLog.add('playback', 'stage=${opening ? "open" : "resolve"} elapsedMs=${timer.elapsedMilliseconds} resolveMs=${resolvedMs ?? "-"}');
      final detail = friendlyError(e);
      setState(() {
        _streamLoading = false;
        _retryCached = opening && cached == null && !refresh;
        _refreshLink = opening && !_retryCached;
        _streamErr = e is TimeoutException || detail == 'تعذر تنفيذ العملية'
            ? (opening ? 'المشغّل مقدرش يفتح الفيديو' : 'تعذّر تجهيز رابط الفيديو')
            : detail;
      });
    } finally {
      if (identical(_pendingWatch, pending)) _pendingWatch = null;
      pending?.dispose();
    }
  }

  void _cancelStream() {
    _lookup?.cancel();
    _lookup = null;
    _pendingWatch?.dispose();
    _pendingWatch = null;
    setState(() {
      _streamLoading = false;
      _opening = false;
      _streamErr = 'ألغيت تجهيز الفيديو';
    });
  }

  void _retryStream() {
    if (_streamLoading) return;
    setState(() {
      _streamLoading = true;
      _streamErr = null;
    });
    unawaited(_loadStream(_cur, _token, resume: _resumeAfterFailure));
  }

  Future<void> _loadData(YtVideo v, int tok) async {
    try {
      final d = await YtApi.watch(v.id);
      if (!mounted || tok != _token) return;
      if (AdultGuard.isAdultResult(title: d.details.title, uploader: d.details.channel)) {
        AdultGuard.warn();
        Navigator.of(context).maybePop();
        return;
      }
      setState(() {
        _details = d.details;
        _related
          ..clear()
          ..addAll([for (final r in d.related.videos) if (r.id != v.id) r]);
        _relNext = d.related.next;
      });
      unawaited(_prefetchRelatedWhenReady(tok));
    } catch (e) {
      if (!mounted || tok != _token) return;
      setState(() => _dataErr = e);
    }
  }

  Future<void> _prefetchRelatedWhenReady(int token) async {
    if (_vc?.firstFrame != true || _related.isEmpty || _relatedPrefetchToken == token) return;
    _relatedPrefetchToken = token;
    try {
      if (!await Engine.isUnmeteredWifi() || !mounted || token != _token || _vc?.firstFrame != true) return;
      await Engine.prefetch([for (final r in _related.take(2)) r.url]);
    } catch (_) {}
  }

  Future<void> _loadRelated() async {
    final next = _relNext;
    if (_relLoading || next == null) return;
    final tok = _token;
    setState(() => _relLoading = true);
    try {
      final p = await YtApi.watchMore(_cur.id, next);
      if (!mounted || tok != _token) return;
      setState(() {
        final known = {for (final r in _related) r.id, _cur.id};
        _related.addAll([for (final r in p.videos) if (known.add(r.id)) r]);
        _relNext = p.next;
        _relLoading = false;
      });
    } catch (_) {
      if (mounted && tok == _token) {
        setState(() {
          _relLoading = false;
          _relNext = null; // a failed page stops the endless scroll instead of retrying in a loop
        });
      }
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 700) _loadRelated();
  }

  // ------------------------------------------------------------------ player
  void _tick() {
    final c = _vc;
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.hasError) {
      _cancelQualityChange();
      c.removeListener(_tick);
      _vc = null;
      _resumeAfterFailure = v.position;
      scheduleMicrotask(c.dispose);
      setState(() { _streamErr = 'حصل خطأ أثناء التشغيل. جرب تاني'; _refreshLink = true; });
      return;
    }
    final checkpoint = v.position.inSeconds ~/ 5;
    if (checkpoint != _checkpoint && v.isPlaying) {
      _checkpoint = checkpoint;
      unawaited(WatchHistory.save(_cur.id, _title, v.position));
      if (_audioOnly) unawaited(ListenHistory.checkpoint(_cur.url, v.position));
    }
    if (!_ended && v.isInitialized && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 400) && !v.isPlaying) {
      _ended = true;
      final next = _nextVideo();
      if (_autoNext && next != null) {
        _goto(next);
        return;
      }
      _controls = true;
    }
    setState(() {});
  }

  YtVideo? _nextVideo() {
    for (final r in _related) {
      if (!r.isShort) return r;
    }
    return _related.isEmpty ? null : _related.first;
  }

  void _poke() {
    _hide?.cancel();
    if (!_controls && mounted) setState(() => _controls = true);
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_vc?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    if (_controls && (_vc?.value.isPlaying ?? false)) {
      _hide?.cancel();
      setState(() => _controls = false);
    } else {
      _poke();
    }
  }

  void _playPause() {
    final c = _vc;
    if (c == null) return;
    if (_ended) {
      _ended = false;
      c.seekTo(Duration.zero);
      c.play();
    } else {
      c.value.isPlaying ? c.pause() : c.play();
    }
    _poke();
  }

  void _skip(int seconds) {
    final c = _vc;
    if (c == null) return;
    final t = c.value.position + Duration(seconds: seconds);
    final max = c.value.duration;
    c.seekTo(t < Duration.zero ? Duration.zero : (t > max ? max : t));
    _poke();
  }

  void _previous() {
    if (_history.isNotEmpty) {
      _start(_history.removeLast());
    } else {
      _vc?.seekTo(Duration.zero);
      _poke();
    }
  }

  void _next() {
    final n = _nextVideo();
    if (n != null) _goto(n);
  }

  void _setFullscreen(bool on) {
    if (on) {
      SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _toggleFullscreen() {
    final on = !_fs;
    _setFullscreen(on);
    setState(() => _fs = on);
    _poke();
  }

  // ------------------------------------------------------------------ actions
  String get _title => (_details?.title.isNotEmpty ?? false) ? _details!.title : _cur.title;
  String get _channelName => (_details?.channel.isNotEmpty ?? false) ? _details!.channel : _cur.channel;

  void _snack(String msg, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), action: action));
  }

  /// Like / subscribe / save need the Google sign-in: offers it instead of failing silently.
  bool _needLogin() {
    if (YtApi.signedIn.value) return false;
    _snack('سجّل دخول بحساب Google الأول', action: SnackBarAction(label: 'تسجيل الدخول', onPressed: _login));
    return true;
  }

  Future<void> _login() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const YtLoginScreen()));
    if (ok == true && mounted) {
      YtApi.forgetWatch(_cur.id);
      _loadData(_cur, _token);
    }
  }

  void _failed(Object e, String fallback) {
    if (YtApi.isAuthError(e)) {
      _snack('انتهت جلسة الدخول، سجّل دخول تاني', action: SnackBarAction(label: 'تسجيل الدخول', onPressed: _login));
    } else {
      _snack(fallback);
    }
  }

  Future<void> _like() async {
    final d = _details;
    if (d == null || _needLogin()) return;
    final on = !d.liked;
    setState(() => _details = d.copyWith(liked: on));
    try {
      await YtApi.like(_cur.id, on);
    } catch (e) {
      if (mounted) setState(() => _details = _details?.copyWith(liked: !on));
      _failed(e, 'مقدرتش أسجل الإعجاب');
    }
  }

  Future<void> _subscribe() async {
    final d = _details;
    if (d == null || d.channelId.isEmpty) {
      _snack('لسه بحمّل بيانات القناة');
      return;
    }
    if (_needLogin()) return;
    final on = !d.subscribed;
    setState(() => _details = d.copyWith(subscribed: on));
    try {
      await YtApi.subscribe(d.channelId, on, params: on ? d.subParams : d.unsubParams);
      _snack(on ? 'تم الاشتراك في ${d.channel}' : 'تم إلغاء الاشتراك');
    } catch (e) {
      if (mounted) setState(() => _details = _details?.copyWith(subscribed: !on));
      _failed(e, 'مقدرتش أنفّذ الاشتراك');
    }
  }

  Future<void> _save() async {
    if (_needLogin()) return;
    try {
      await YtApi.saveToWatchLater(_cur.id);
      _snack('اتحفظ في "المشاهدة لاحقًا"');
    } catch (e) {
      _failed(e, 'مقدرتش أحفظ الفيديو');
    }
  }

  Future<void> _share() async {
    try {
      await _native.invokeMethod('shareText', _cur.url);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: _cur.url));
      _snack('تم نسخ الرابط');
    }
  }

  Future<void> _download() => _openDownload(_cur);

  Future<void> _openDownload(YtVideo video) async {
    final player = _vc;
    final wasPlaying = player?.value.isPlaying ?? false;
    try {
      if (wasPlaying) await player!.pause();
      if (!mounted) return;
      await showFormatSheet(context, video.url, seed: video.toSearchItem());
    } finally {
      if (mounted && wasPlaying && identical(_vc, player)) await player!.play();
    }
  }

  Future<void> _listen() async {
    if (_committingQuality) return;
    final c = _vc;
    if (c == null) return;
    final on = !_audioOnly;
    await c.audio(on);
    if (!mounted || c != _vc) return;
    setState(() => _audioOnly = on);
    if (on) await ListenHistory.record(url: _cur.url, title: _title, thumb: _cur.thumbnail);

  }

  void _openChannel() {
    final d = _details;
    final id = (d != null && d.channelId.isNotEmpty) ? d.channelId : _cur.channelId;
    if (id.isEmpty) return;
    _vc?.pause();
    openYtChannel(context, YtChannel(id, _channelName, (d != null && d.channelAvatar.isNotEmpty) ? d.channelAvatar : _cur.avatar));
  }

  void _openMore() {
    final d = _details ?? const YtWatchDetails();
    showYtMoreSheet(
      context,
      video: _cur,
      details: d,
      subscribed: d.subscribed,
      onPart: _onPart,
      onDownload: _download,
      onChannel: _openChannel,
      onSubscribe: _subscribe,
    );
  }

  void _onPart(YtDescPart p) {
    switch (p.type) {
      case 'seek':
        final s = int.tryParse(p.value);
        if (s != null) {
          _vc?.seekTo(Duration(seconds: s));
          _vc?.play();
          if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
          _poke();
        }
      case 'hashtag':
        _vc?.pause();
        Navigator.of(context).popUntil((r) => r.isFirst);
        openSearch('#${p.value}');
      case 'channel':
        _vc?.pause();
        openYtChannel(context, YtChannel(p.value, '', ''));
      case 'video':
        if (p.value.isNotEmpty) _goto(_stub(p.value));
      case 'url':
        final u = p.value;
        final id = _youtubeId(u);
        if (id != null) {
          _goto(_stub(id));
        } else {
          _vc?.pause();
          Navigator.of(context).popUntil((r) => r.isFirst);
          openInBrowser(u);
        }
    }
  }

  static YtVideo _stub(String id) => YtVideo(id, '', '', '', '', '', 0, 'https://i.ytimg.com/vi/$id/hqdefault.jpg');

  /// The video id of a youtube.com / youtu.be watch link (null for any other address).
  static String? _youtubeId(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return null;
    final h = u.host.toLowerCase();
    if (!(h.endsWith('youtube.com') || h == 'youtu.be')) return null;
    final id = YtVideo.idOf(url);
    return RegExp(r'^[\w-]{11}$').hasMatch(id) ? id : null;
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return PopScope(
      canPop: _history.isEmpty && !_fs,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_fs) {
          _toggleFullscreen();
        } else if (_history.isNotEmpty) {
          _start(_history.removeLast());
        }
      },
      child: Scaffold(
        backgroundColor: vk.bg,
        body: _fs ? _player(context, full: true) : _page(context, vk),
      ),
    );
  }

  Widget _page(BuildContext context, VkTokens vk) {
    final top = MediaQuery.of(context).padding.top;
    final head = 4; // title, channel, actions, related header
    final count = head + _related.length + 1;
    return Column(children: [
      Container(color: Colors.black, padding: EdgeInsets.only(top: top), child: AspectRatio(aspectRatio: 16 / 9, child: _player(context))),
      Expanded(
        child: ListView.builder(
          controller: _scroll,
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewPadding.bottom + Sp.xl),
          cacheExtent: 600,
          itemCount: count,
          itemBuilder: (context, i) {
            switch (i) {
              case 0:
                return _titleBlock(context, vk);
              case 1:
                return _channelRow(context, vk);
              case 2:
                return _actions(context, vk);
              case 3:
                return _relatedHeader(context, vk);
            }
            final k = i - head;
            if (k < _related.length) {
              final v = _related[k];
              return YtRelatedRow(
                key: ValueKey(v.id),
                video: v,
                onOpen: () => _goto(v),
                onDownload: () => _openDownload(v),
              );
            }
            return _relatedFooter(context);
          },
        ),
      ),
    ]);
  }

  // ---- player
  Widget _player(BuildContext context, {bool full = false}) {
    final vk = context.vk;
    final c = _vc;
    final ready = c != null && c.value.isInitialized;
    final v = c?.value;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
      onDoubleTap: () {
        final w = context.size?.width ?? 0;
        _skip(_doubleTapAt.dx < w / 2 ? -10 : 10);
      },
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        if (!ready)
          Image.network(_cur.thumbnail, fit: BoxFit.cover, color: Colors.black.withValues(alpha: 0.45), colorBlendMode: BlendMode.darken, errorBuilder: (_, __, ___) => const SizedBox.shrink())
        else
          Center(child: AspectRatio(aspectRatio: v!.aspectRatio <= 0 ? 16 / 9 : v.aspectRatio, child: _audioOnly ? const Center(child: Icon(Icons.headphones, color: Colors.white, size: 48)) : Texture(textureId: c.texture!))),
        if (_streamLoading) Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          PreparationProgress(_opening ? 'فتح المشغّل' : 'تجهيز الفيديو', key: ValueKey(_lookup), opening: _opening),
          const SizedBox(height: 6),
          VkButton(label: 'إلغاء', mode: VkButtonMode.secondary, expand: false, onPressed: _cancelStream),
        ])),
        if (_streamErr != null) _playerError(context),
        if (ready && v!.isBuffering && v.isPlaying) const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
        if (ready && !_streamLoading && _streamErr == null) AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: _controls ? 1 : 0,
          child: IgnorePointer(ignoring: !_controls, child: _overlay(context, vk, ready, full)),
        ),
        if (_switchingHeight case final int height)
          PositionedDirectional(
            bottom: 46,
            start: 10,
            child: IgnorePointer(
              child: PreparationProgress(height == 0 ? 'تجهيز الجودة التلقائية' : 'تجهيز ${height}p'),
            ),
          ),
      ]),
    );
  }

  Widget _playerError(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Sp.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_streamErr!, maxLines: 3, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
            const SizedBox(height: Sp.sm),
            VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _retryStream),
          ]),
        ),
      );

  void _showQuality() {
    final ps = _ps;
    if (ps == null) return;
    final heights = [for (final q in ps.qualities) if (q.muxed || q.audioUrl.isNotEmpty) q];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Sp.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('الجودة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: Sp.sm),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: Text(ps.height > 0 && _maxH == 0 ? 'تلقائي · ${ps.height}p' : 'تلقائي'), selected: _maxH == 0, onSelected: (_) { Navigator.pop(ctx); _setHeight(0); }),
              for (final q in heights)
                ChoiceChip(
                  label: Text('${q.height}p${q.muxed ? '' : ' •'}'),
                  selected: _maxH == q.height,
                  onSelected: (_) {
                    Navigator.pop(ctx);
                    _setHeight(q.height, q);
                  },
                ),
            ]),
            if (ps.audioTracks.length > 1) ...[
              const SizedBox(height: Sp.md),
              const Text('الدبلجة / لغة الصوت', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: Sp.sm),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in ps.audioTracks) ActionChip(label: Text(t.name.isEmpty ? t.id : t.name), onPressed: () { Navigator.pop(ctx); _openNative(); }),
              ]),
            ],
            const SizedBox(height: Sp.sm),
            if (heights.isEmpty) const Text('المصدر أتاح مسار تشغيل واحد للفيديو ده.'),
            TextButton(onPressed: () { Navigator.pop(ctx); _vc?.pause(); showListenSheet(context, _cur.url, title: _title); }, child: const Text('استماع في الخلفية')),
            TextButton(onPressed: () { Navigator.pop(ctx); _openNative(); }, child: const Text('خيارات المشغّل الكامل')),
          ]),
        ),
      ),
    );
  }

  Future<void> _setHeight(int height, [StreamQuality? choice]) async {
    final previous = _vc;
    final previousStream = _ps;
    if (previous == null || previousStream == null) return;
    if (_switchingHeight == height || _committingQuality) return;
    _cancelQualityChange();
    if (height == _maxH && (height == 0 || previousStream.height == height)) {
      setState(() {});
      return;
    }

    final lookup = _qualityLookup = PlaybackLookup();
    final candidate = _incomingQuality = WatchPlayer();
    final video = _cur;
    bool current() => mounted && identical(_vc, previous) && identical(_incomingQuality, candidate);
    setState(() => _switchingHeight = height);
    try {
      var catalog = previousStream;
      if (height == 0 || choice == null || choice.url.isEmpty) {
        catalog = await lookup.resolve(video.url, height);
        choice = height == 0 ? null : _exactQuality(catalog, height);
      }
      if (!current()) return;
      final selection = _qualityStream(catalog, height, choice);
      await candidate.open(
        selection.url, selection.headers,
        audio: choice?.audioUrl ?? '', start: previous.value.position,
        waitForFirstFrame: true,
      );
      if (!current()) return;
      await candidate.alignWith(previous);
      if (!current()) return;
      _committingQuality = true;
      await candidate.takeOver(previous, audioOnly: _audioOnly);
      if (!current()) return;

      previous.removeListener(_tick);
      candidate.addListener(_tick);
      setState(() {
        _vc = candidate;
        _incomingQuality = null;
        _switchingHeight = null;
        _committingQuality = false;
        _qualityLookup = null;
        _ps = selection;
        _psAudioUrl = choice?.audioUrl ?? '';
        _maxH = height;
        _manual = true;
        _retryCached = _refreshLink = false;
      });
      // Keep the old texture alive through the frame that inserts its replacement.
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      _poke();
    } catch (error) {
      if (!current()) return;
      DiagLog.add('playback', 'stage=quality height=$height error=$error');
      setState(_cancelQualityChange);
      _snack('الجودة دي ما اشتغلتش. الفيديو مكمل بالجودة الحالية.');
    }
  }

  StreamQuality? _exactQuality(PreviewStream catalog, int height) {
    for (final quality in catalog.qualities) {
      if (quality.height == height && quality.url.isNotEmpty && (quality.muxed || quality.audioUrl.isNotEmpty)) {
        return quality;
      }
    }
    return null;
  }

  PreviewStream _qualityStream(PreviewStream catalog, int height, StreamQuality? choice) {
    if (choice == null) {
      if (height != 0 && catalog.height != height) throw StateError('الجودة المطلوبة غير متاحة');
      return catalog;
    }
    return PreviewStream(choice.url, choice.headers, height: choice.height, qualities: catalog.qualities, audioTracks: catalog.audioTracks);
  }

  void _openNative([StreamQuality? quality]) {
    _vc?.pause();
    unawaited(playVideoQueue([QueueVideo(uri: _cur.url, title: _title, thumb: _cur.thumbnail, lazy: quality == null, quality: quality)], start: _vc?.value.position.inMilliseconds));
  }

  void _showMarkers() {
    final controller = _vc;
    final video = _cur;
    if (controller == null) return;
    unawaited(showPlaybackMarkers(
      context, uri: video.url, position: controller.value.position.inMilliseconds,
      seek: (position) async {
        if (!mounted || !identical(_vc, controller) || _cur.id != video.id) return;
        await controller.seekTo(Duration(milliseconds: position));
      },
    ));
  }

  Widget _circle(VIcon icon, VoidCallback tap, {double size = 30, double glyph = 15}) => GestureDetector(
        onTap: tap,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(color: Color(0x40000000), shape: BoxShape.circle),
          child: Ico(icon, size: glyph, color: Colors.white),
        ),
      );

  Widget _overlay(BuildContext context, VkTokens vk, bool ready, bool full) {
    final c = _vc;
    final v = c?.value;
    final playing = v?.isPlaying ?? false;
    final dur = v?.duration ?? Duration.zero;
    final pos = v?.position ?? Duration.zero;
    return Stack(fit: StackFit.expand, children: [
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xB3000000)], stops: [0, 0.3, 0.6, 1]))),
      PositionedDirectional(
        top: full ? 12 : 6,
        start: 8,
        end: 8,
        child: Row(children: [
          _circle(VI.arrow_forward_rounded, () {
            if (_fs) {
              _toggleFullscreen();
            } else {
              Navigator.maybePop(context);
            }
          }),
          const SizedBox(width: Sp.sm),
          if (full) Expanded(child: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5))) else const Spacer(),
          if (ready) ...[
            Tooltip(message: 'علامات التشغيل', child: _circle(VI.bookmark_add_outlined, _showMarkers)),
            const SizedBox(width: Sp.xs),
          ],
          if (ready) _circle(VI.settings_rounded, _showQuality, size: 30, glyph: 15),
        ]),
      ),
      Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _circle(VI.skip_previous_rounded, _previous, size: 32, glyph: 14),
          const SizedBox(width: 22),
          GestureDetector(
            onTap: ready || _ended ? _playPause : null,
            child: Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: Ico(_ended ? VI.refresh_rounded : (playing ? VI.pause_rounded : VI.play_arrow_rounded), size: 20, color: const Color(0xFF17142E)),
            ),
          ),
          const SizedBox(width: 22),
          _circle(VI.skip_next_rounded, _next, size: 32, glyph: 14),
        ]),
      ),
      PositionedDirectional(
        start: 12,
        end: 8,
        bottom: 4,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            Text(_fmt(pos), style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Expanded(
              child: c == null || !(v?.isInitialized ?? false)
                  ? const SizedBox(height: 3)
                  : Slider(value: pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble(),
                      max: dur.inMilliseconds <= 0 ? 1 : dur.inMilliseconds.toDouble(),
                      activeColor: vk.primary,
                      onChanged: (n) => c.seekTo(Duration(milliseconds: n.round())),
                    ),
            ),
            const SizedBox(width: 8),
            Text(_fmt(dur), style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: _toggleFullscreen,
              behavior: HitTestBehavior.opaque,
              child: SizedBox(width: 30, height: 30, child: Center(child: Ico(VI.aspect_rounded, size: 16, color: Colors.white))),
            ),
          ]),
        ),
      ),
    ]);
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(d.inHours > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  // ---- below the player
  Widget _titleBlock(BuildContext context, VkTokens vk) {
    final d = _details;
    final views = (d?.views.isNotEmpty ?? false) ? d!.views : _cur.views;
    final date = (d?.date.isNotEmpty ?? false) ? d!.date : _cur.published;
    final meta = [views, date].where((e) => e.isNotEmpty).join(' · ');
    final title = _title;
    return InkWell(
      onTap: _openMore,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title.isEmpty)
            const VkSkeleton(height: 16)
          else
            Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.45)),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(children: [
              if (meta.isNotEmpty) TextSpan(text: '$meta · '),
              TextSpan(text: 'المزيد', style: TextStyle(color: vk.accent, fontWeight: FontWeight.w800)),
            ]),
            style: context.tt.bodySmall?.copyWith(color: vk.textSecondary),
          ),
        ]),
      ),
    );
  }

  Widget _channelRow(BuildContext context, VkTokens vk) {
    final d = _details;
    final avatar = (d?.channelAvatar.isNotEmpty ?? false) ? d!.channelAvatar : _cur.avatar;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.sm),
      child: Row(children: [
        GestureDetector(onTap: _openChannel, child: YtAvatar(avatar, radius: 19)),
        const SizedBox(width: Sp.md),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _openChannel,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_channelName.isEmpty ? '…' : _channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (d != null && d.subscribers.isNotEmpty) Text(d.subscribers, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
            ]),
          ),
        ),
        YtSubscribeButton(subscribed: d?.subscribed ?? false, onTap: _subscribe),
      ]),
    );
  }

  Widget _actions(BuildContext context, VkTokens vk) {
    final d = _details;
    Widget chip(VIcon icon, String label, VoidCallback tap, {bool on = false, bool primary = false}) {
      final bg = primary ? vk.primary : (on ? vk.primaryTint : vk.surfaceAlt);
      final fg = primary ? vk.onPrimary : (on ? vk.accent : vk.text);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: Sp.sm),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                height: 36,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Ico(icon, size: 16, color: fg),
                  if (label.isNotEmpty) ...[const SizedBox(width: 6), Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12.5))],
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 4), children: [
        chip(ytLikeIcon, (d?.likes.isNotEmpty ?? false) ? d!.likes : 'إعجاب', _like, on: d?.liked ?? false),
        chip(VI.bookmark_rounded, 'حفظ', _save),
        chip(VI.download_rounded, 'تحميل', _download, primary: true),
        chip(VI.headphones_rounded, _audioOnly ? 'رجوع للفيديو' : 'استماع', _listen),
        chip(VI.share_rounded, '', _share),
      ]),
    );
  }

  Widget _relatedHeader(BuildContext context, VkTokens vk) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.lg, Sp.xs),
      child: Row(children: [
        Expanded(child: Text('فيديوهات مقترحة', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
        GestureDetector(
          onTap: () => setState(() => _autoNext = !_autoNext),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('تشغيل تلقائي', style: context.tt.labelMedium?.copyWith(color: vk.textSecondary)),
            const SizedBox(width: 6),
            Switch.adaptive(value: _autoNext, activeTrackColor: vk.primary, onChanged: (v) => setState(() => _autoNext = v)),
          ]),
        ),
      ]),
    );
  }

  Widget _relatedFooter(BuildContext context) {
    if (_related.isEmpty) {
      if (_dataErr != null) {
        return Padding(
          padding: const EdgeInsets.all(Sp.lg),
          child: Column(children: [
            Text(friendlyError(_dataErr!), textAlign: TextAlign.center, style: context.tt.bodySmall),
            const SizedBox(height: Sp.sm),
            VkButton(label: 'إعادة المحاولة', mode: VkButtonMode.secondary, expand: false, onPressed: _retryStream),
          ]),
        );
      }
      return Column(children: [
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Sp.lg, vertical: 6),
            child: Row(children: [
              VkSkeleton(width: 140, height: 79, radius: Rd.lg),
              SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [VkSkeleton(height: 13), SizedBox(height: 8), VkSkeleton(width: 90, height: 11)])),
            ]),
          ),
      ]);
    }
    if (_relLoading || _relNext != null) {
      return const Padding(padding: EdgeInsets.all(Sp.lg), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))));
    }
    return const SizedBox(height: Sp.lg);
  }
}
