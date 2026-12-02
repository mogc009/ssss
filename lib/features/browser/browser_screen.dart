import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/icon_sizes.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import '../formats/format_sheet.dart';
import '../settings/passwords_screen.dart';
import '../settings/settings_screen.dart';
import 'browser_home.dart';
import 'browser_library_screen.dart';
import 'browser_logic.dart';
import 'browser_parts.dart';
import 'browser_store.dart';
import 'detected_sheet.dart';
import 'file_detect.dart';
import 'file_download_flow.dart';
import 'gecko/gecko_engine.dart';
import 'gecko/gecko_prefs.dart';
import 'gecko/gecko_scripts.dart' show kChannelTiktok;
import 'gecko/gecko_view.dart';
import 'sniffer.dart';
import 'site_profiles.dart';
import 'yt_route.dart';

export 'browser_logic.dart' show kGoogleAccountUrl;

class SiteShortcut {
  final String id, name, url;
  final VIcon icon;
  final Color color;
  const SiteShortcut(this.id, this.name, this.url, this.icon, this.color);
}

const kSites = <SiteShortcut>[
  SiteShortcut('youtube', 'YouTube', 'https://m.youtube.com/', VI.smart_display_rounded, Color(0xFFFF0000)),
  SiteShortcut('facebook', 'Facebook', 'https://m.facebook.com/', VI.facebook, Color(0xFF1877F2)),
  SiteShortcut('instagram', 'Instagram', 'https://www.instagram.com/', VI.camera_alt_rounded, Color(0xFFE1306C)),
  SiteShortcut('tiktok', 'TikTok', 'https://www.tiktok.com/', VI.music_note_rounded, Color(0xFF111111)),
  SiteShortcut('x', 'X', 'https://x.com/', VI.close_rounded, Color(0xFF14171A)),
  SiteShortcut('soundcloud', 'SoundCloud', 'https://m.soundcloud.com/', VI.graphic_eq_rounded, Color(0xFFFF5500)),
  SiteShortcut('vimeo', 'Vimeo', 'https://vimeo.com/', VI.play_circle_fill_rounded, Color(0xFF1AB7EA)),
  SiteShortcut('dailymotion', 'Dailymotion', 'https://www.dailymotion.com/', VI.ondemand_video_rounded, Color(0xFF0066DC)),
  SiteShortcut('twitch', 'Twitch', 'https://m.twitch.tv/', VI.videogame_asset_rounded, Color(0xFF9146FF)),
  SiteShortcut('reddit', 'Reddit', 'https://www.reddit.com/', VI.forum_rounded, Color(0xFFFF4500)),
];

class BrowserRequest {
  final String url;
  BrowserRequest(this.url);
}

/// Anyone can ask the browser tab to open a URL (the shell switches tabs and the browser loads it).
final ValueNotifier<BrowserRequest?> browserRequest = ValueNotifier<BrowserRequest?>(null);
void openInBrowser(String url) {
  if (AdultGuard.isAdultUrl(url)) {
    AdultGuard.warn();
    return;
  }
  // YouTube is shown by the app's own native page, not by the YouTube website.
  if (isNativeYoutubeTarget(url)) {
    openNativeYoutube();
    return;
  }
  browserRequest.value = BrowserRequest(url);
}

bool looksLikeMedia(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  final h = uri.host.toLowerCase();
  final p = uri.path.toLowerCase();
  if (h.contains('youtube.com') || h == 'youtu.be') {
    return h == 'youtu.be' || p.startsWith('/watch') || p.startsWith('/shorts') || p.startsWith('/live');
  }
  if (h.contains('facebook.com') || h == 'fb.watch') {
    return h == 'fb.watch' || p.contains('/videos') || p.contains('/watch') || p.contains('/reel');
  }
  if (h.contains('instagram.com')) return p.startsWith('/p/') || p.startsWith('/reel') || p.startsWith('/tv/');
  if (h.contains('tiktok.com')) return p.contains('/video/') || h.startsWith('vm.');
  if (h.contains('twitter.com') || h == 'x.com' || h.endsWith('.x.com')) return p.contains('/status/');
  if (h.contains('soundcloud.com')) return p.split('/').where((s) => s.isNotEmpty).length >= 2;
  if (h.contains('vimeo.com')) return RegExp(r'^/\d+').hasMatch(p);
  if (h.contains('dailymotion.com')) return p.startsWith('/video');
  return false;
}

class BrowserScreen extends StatefulWidget {
  final VoidCallback? onClose;
  final bool active; // only the visible tab reacts to scrolling and shows the floating arrow
  final String? initialUrl;
  final bool isPrivate; // a private tab keeps no history and no cookies after it closes
  final int tabCount;
  final VoidCallback? onTabs;
  final void Function(String? url, {bool isPrivate})? onNewTab;
  final void Function(String title, String? url)? onInfo;
  const BrowserScreen({
    super.key,
    this.onClose,
    this.active = true,
    this.initialUrl,
    this.isPrivate = false,
    this.tabCount = 1,
    this.onTabs,
    this.onNewTab,
    this.onInfo,
  });
  @override
  State<BrowserScreen> createState() => BrowserScreenState();
}

class BrowserScreenState extends State<BrowserScreen> {
  final _store = BrowserStore();
  final _addr = TextEditingController();
  final _focus = FocusNode();
  final _media = <String, SniffedMedia>{};
  GeckoTab? _tab;
  StreamSubscription<GeckoEvent>? _sub;
  String? _url; // null = browser home
  String _title = '';
  String? _wanted; // address waiting for the engine and the tab
  bool _creating = false;
  bool _hasVideo = false;
  bool _find = false;
  bool _full = false;
  String? _siteVideo; // real page address of the video on a known site (TikTok, Facebook, X ...)
  Timer? _probeTimer;
  bool _probing = false;
  Offset _fab = const Offset(16, 20); // distance from the end and bottom edges
  String? _lastRouteUrl;
  DateTime _lastRouteAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLongPress = DateTime.fromMillisecondsSinceEpoch(0);
  static String? _lastDlUrl; // shared by all tabs so one download never opens two sheets
  static DateTime _lastDlAt = DateTime.fromMillisecondsSinceEpoch(0);

  GeckoEngine get _gecko => GeckoEngine.I;
  String get _ua => _gecko.userAgent(desktop: _tab?.desktop.value ?? _store.desktop);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    _gecko.status.addListener(_onStatus);
    _probeTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _probeSiteVideo());
    _store.load().then((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      GeckoPrefs.boot(); // warm the engine up while the start page is shown
      final first = widget.initialUrl;
      if (first != null) _open(first);
    });
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _sub?.cancel();
    _gecko.status.removeListener(_onStatus);
    _focus.removeListener(_onFocus);
    if (_full) _setImmersive(false);
    final t = _tab;
    if (t != null) _gecko.closeTab(t);
    _addr.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BrowserScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _tab?.setActive();
  }

  void _onStatus() {
    if (mounted) setState(() {});
  }

  void _onFocus() {
    if (!mounted) return;
    if (_focus.hasFocus) chromeHidden.value = false;
    setState(() {});
  }

  /// Opens an address or a search in this tab.
  void openUrl(String input) => _open(input);

  /// True while this tab shows its start page (no site loaded).
  bool get atHome => _url == null;

  String get currentTitle => _title;
  String? get currentUrl => _url;

  void goToStart() => _goHome();

  void _report() => widget.onInfo?.call(_title, _url);

  void _toast(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---- tab and engine ------------------------------------------------------------------------------

  /// Loads [url] in this tab; the Gecko tab is created the first time it is needed.
  void _navigate(String url) {
    final t = _tab;
    if (t != null) {
      t.load(url);
      return;
    }
    _wanted = url;
    _ensureTab();
  }

  Future<void> _ensureTab() async {
    if (_creating) return;
    _creating = true;
    try {
      final ok = await GeckoPrefs.boot();
      if (!mounted) return;
      if (!ok) {
        setState(() {});
        return;
      }
      final first = _wanted;
      final t = await _gecko.createTab(url: first, desktop: _store.desktop, isPrivate: widget.isPrivate);
      if (t == null) {
        if (mounted) setState(() {});
        return;
      }
      if (!mounted) {
        _gecko.closeTab(t);
        return;
      }
      _sub = _gecko.eventsOf(t.id).listen(_onEvent);
      if (widget.active) t.setActive();
      setState(() => _tab = t);
      final now = _wanted;
      if (now != null && now != first) t.load(now);
      _wanted = null;
    } finally {
      _creating = false;
    }
  }

  Future<void> _retryEngine() async {
    await GeckoPrefs.boot(retry: true);
    if (!mounted) return;
    if (_tab == null && (_wanted != null || _url != null)) {
      _wanted ??= _url;
      _ensureTab();
    }
    setState(() {});
  }

  // ---- events from the engine ----------------------------------------------------------------------

  void _onEvent(GeckoEvent e) {
    if (!mounted) return;
    switch (e.type) {
      case 'loading':
        if (e.flag('loading')) {
          final u = e.str('url');
          if (u.isEmpty || u == 'about:blank') return;
          if (_guardNavigation(u)) return;
          chromeHidden.value = false;
          if (_url == null || _url!.split('#').first != u.split('#').first) _clearPage();
          _onUrl(u);
        } else {
          final u = _tab?.url.value ?? '';
          if (u.isNotEmpty && u != 'about:blank') _onUrl(u);
          final url = _url;
          if (url != null && url.startsWith('http') && !widget.isPrivate) _store.visit(url, _title);
          _probeSiteVideo();
        }
        break;
      case 'url':
        final nowUrl = e.str('url');
        if (nowUrl.isEmpty || nowUrl == 'about:blank') return;
        if (_guardNavigation(nowUrl)) return;
        _onUrl(nowUrl);
        break;
      case 'title':
        setState(() => _title = e.str('title'));
        _report();
        break;
      case 'error':
        setState(() {});
        break;
      case 'webdl':
        final d = WebDownload.fromEvent(e.data);
        if (d != null) _offerDownload(d);
        break;
      case 'dlprogress':
        if (e.flag('done')) {
          final err = e.data['error'];
          _toast(err is String && err.isNotEmpty ? 'تعذر حفظ الملف: $err' : 'اتحفظ الملف: ${e.str('filename')} ✅');
        }
        break;
      case 'media':
        _onMedia(e.data);
        break;
      case 'jsmsg':
        _onJsMessage(e.str('channel'), e.data['data']);
        break;
      case 'newtab':
        final target = e.str('url');
        if (target.isNotEmpty) widget.onNewTab?.call(target, isPrivate: widget.isPrivate);
        break;
      case 'popup':
        if (widget.active) _toast('تم منع نافذة منبثقة');
        break;
      case 'close':
        if (_tab?.canGoBack.value ?? false) {
          _tab?.back();
        } else {
          _goHome();
        }
        break;
      case 'crash':
        _toast('الصفحة وقفت، بنعيد تحميلها');
        break;
      case 'fullscreen':
        _fullscreen(e.flag('on'));
        break;
      case 'contextmenu':
        final kind = e.data['kind'];
        final isImage = kind == 1 || (kind is String && kind.toLowerCase().contains('image'));
        _longPress(link: e.str('link'), image: isImage ? e.str('src') : '');
        break;
    }
  }

  void _clearPage() {
    _media.clear();
    _hasVideo = false;
    _siteVideo = null;
    _title = '';
  }

  void _onUrl(String u) {
    if (_url == u) return;
    final samePage = _url != null && _url!.split('#').first == u.split('#').first;
    setState(() {
      _url = u;
      if (!samePage) _clearPage();
      if (!_focus.hasFocus) _addr.text = u;
    });
    _report();
  }

  /// Adult sites and YouTube pages that the app shows itself are stopped as soon as the engine
  /// reports them: the page is left (back, or the start page) and the right screen opens.
  bool _guardNavigation(String url) {
    if (AdultGuard.isAdultUrl(url)) {
      AdultGuard.warn();
      _leaveBlocked();
      return true;
    }
    if (GeckoPrefs.ytInternal.value) {
      final route = classifyYoutubeUrl(url);
      if (route.kind != YtRouteKind.none) {
        final now = DateTime.now();
        if (_lastRouteUrl == url && now.difference(_lastRouteAt) < const Duration(seconds: 3)) return true;
        _lastRouteUrl = url;
        _lastRouteAt = now;
        _leaveBlocked();
        if (widget.active) openYoutubeRoute(context, route);
        return true;
      }
    }
    return false;
  }

  Future<void> _leaveBlocked() async {
    final t = _tab;
    if (t == null) return;
    await t.stop();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    if (t.canGoBack.value) {
      await t.back();
    } else {
      _goHome();
    }
  }

  void _onMedia(Map<String, dynamic> d) {
    final m = sniffedFromEvent(d);
    // Pictures are not "media to download" here: long-press saves them.
    if (m == null || m.image || _url == null || _media.length >= 300 || _media.containsKey(m.url)) return;
    setState(() {
      _media[m.url] = m;
      _hasVideo = true;
    });
  }

  void _onJsMessage(String channel, Object? data) {
    if (_url == null) return;
    if (channel == kChannelTiktok) {
      final u = tiktokVideoUrl(data);
      if (u != null && widget.active) showFormatSheet(context, u);
      return;
    }
    final m = decodePageData(data);
    if (m == null) return;
    switch (m['type']) {
      case 'scroll':
        if (widget.active && !_focus.hasFocus) chromeHidden.value = m['hide'] == true;
        break;
      case 'media':
        final items = m['items'];
        var changed = false;
        if (items is List) {
          for (final raw in items) {
            final s = SniffedMedia.tryParse(raw);
            if (s != null && _media.length < 300 && !_media.containsKey(s.url)) {
              _media[s.url] = s;
              changed = true;
            }
          }
        }
        final video = m['video'] == true;
        if (changed || (video && !_hasVideo)) setState(() => _hasVideo = _hasVideo || video);
        break;
      case 'image':
        final u = m['u'];
        if (u is String) _longPress(link: '', image: u);
        break;
    }
  }

  // ---- full screen video ---------------------------------------------------------------------------

  void _setImmersive(bool on) {
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  void _fullscreen(bool on) {
    if (_full == on) return;
    setState(() => _full = on);
    chromeHidden.value = on;
    _setImmersive(on);
  }

  // ---- long press ----------------------------------------------------------------------------------

  Future<void> _longPress({required String link, required String image}) async {
    final now = DateTime.now();
    if (!mounted || !widget.active || now.difference(_lastLongPress) < const Duration(milliseconds: 700)) return;
    final l = link.startsWith('http') ? link : null;
    final i = image.startsWith('http') ? image : null;
    if (l == null && i == null) return;
    _lastLongPress = now;
    HapticFeedback.mediumImpact();
    final a = await showLinkSheet(context, link: l, image: i);
    if (a == null || !mounted) return;
    switch (a) {
      case LinkAction.openNewTab:
        widget.onNewTab?.call(l, isPrivate: widget.isPrivate);
        break;
      case LinkAction.copyLink:
        await Clipboard.setData(ClipboardData(text: l ?? i ?? ''));
        _toast('تم نسخ الرابط');
        break;
      case LinkAction.saveImage:
        final u = i;
        if (u == null) return;
        try {
          await startFileDownload(WebDownload(url: u, userAgent: _ua, referer: _url, mimeType: 'image/jpeg'), imageFileName(u));
          _downloadStarted();
        } catch (e) {
          _toast('تعذر حفظ الصورة: ${rawError(e).split('<-').first}');
        }
        break;
      case LinkAction.share:
        await _share(l ?? i ?? '');
        break;
    }
  }

  Future<void> _share(String text) async {
    if (text.isEmpty) return;
    await const MethodChannel('vidora/engine').invokeMethod('shareText', text);
  }

  // ---- file downloads ------------------------------------------------------------------------------

  void _downloadStarted() {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: const Text('بدأ التحميل'), action: SnackBarAction(label: 'التحميلات', onPressed: () => goToTab(2))));
  }

  /// The engine holds a file download until the person answers: ask what to call it, then accept or reject it.
  Future<void> _offerDownload(WebDownload event) async {
    final id = event.downloadId;
    Future<void> reject() async {
      if (id != null) await _gecko.rejectDownload(id);
    }

    if (!mounted || event.isStreamManifest || (!event.isWeb && !event.isBlob && !event.isData)) {
      await reject();
      return;
    }
    final now = DateTime.now();
    if (_lastDlUrl == event.url && now.difference(_lastDlAt) < const Duration(seconds: 4)) {
      await reject();
      return;
    }
    _lastDlUrl = event.url;
    _lastDlAt = now;
    if (AdultGuard.isAdultUrl(event.url)) {
      AdultGuard.warn();
      await reject();
      return;
    }
    final d = WebDownload(
      url: event.url,
      userAgent: event.userAgent ?? _ua,
      referer: event.referer ?? _url,
      contentDisposition: event.contentDisposition,
      mimeType: event.mimeType,
      contentLength: event.contentLength,
      downloadId: id,
      tabId: event.tabId ?? _tab?.id,
      filename: event.filename,
    );
    final name = await showFileDownloadSheet(context, d);
    if (name == null || !mounted) {
      await reject();
      return;
    }
    try {
      if (id != null) {
        if (await _gecko.acceptDownload(id, filename: name)) {
          _downloadStarted();
        } else {
          _toast('انتهت مهلة التحميل، افتح الرابط تاني');
        }
      } else if (d.isData) {
        await saveDataUrl(d, name);
        _toast('اتحفظ الملف: $name ✅');
      } else if (d.isWeb) {
        await startFileDownload(d, name);
        _downloadStarted();
      }
    } catch (e) {
      _toast('تعذر بدء التحميل: ${rawError(e).split('<-').first}');
    }
  }

  // ---- navigation ----------------------------------------------------------------------------------

  void _open(String input) {
    final t = input.trim();
    if (t.isEmpty) return;
    final target = parseBrowserInput(t);
    FocusScope.of(context).unfocus();
    if (AdultGuard.isAdultQuery(t) || AdultGuard.isAdultUrl(target.toString())) {
      AdultGuard.warn();
      return;
    }
    chromeHidden.value = false;
    setState(() {
      _url = target.toString();
      _addr.text = _url!;
      _find = false;
      _clearPage();
    });
    _report();
    _navigate(target.toString());
  }

  void _goHome() {
    _pausePage();
    chromeHidden.value = false;
    setState(() {
      _url = null;
      _addr.clear();
      _find = false;
      _clearPage();
    });
    _report();
    _tab?.load('about:blank');
  }

  /// Back inside the page when possible; false means "nothing left to go back to" (the host closes the browser).
  Future<bool> goBackIfPossible() async {
    chromeHidden.value = false;
    if (_full) {
      _tab?.exitFullscreen();
      return true;
    }
    if (_find) {
      setState(() => _find = false);
      return true;
    }
    if (_url == null) return false;
    final t = _tab;
    if (t != null && t.canGoBack.value) {
      await t.back();
      return true;
    }
    return false;
  }

  Future<void> _back() async {
    if (!await goBackIfPossible()) widget.onClose?.call();
  }

  void _pausePage() {
    _tab?.eval("document.querySelectorAll('video,audio').forEach(function(m){m.pause()})");
  }

  // ---- video on the page ---------------------------------------------------------------------------

  /// On a known site, finds the video the person is looking at and keeps its real page address,
  /// so the download button is ready at once and one tap shows the engine's full information.
  Future<void> _probeSiteVideo() async {
    if (!mounted || !widget.active || _probing) return;
    final u = _url;
    if (u == null || profileFor(u) == null) return;
    if (u.contains('youtube.com') && youtubeVideoId(u) == null) return;
    _probing = true;
    try {
      final found = await _currentVideoUrl();
      if (!mounted || _url != u) return;
      final next = found.isEmpty ? null : found;
      if (next != _siteVideo) setState(() => _siteVideo = next);
    } finally {
      _probing = false;
    }
  }

  /// The address of the video the person is looking at right now. On YouTube result lists the
  /// address bar still shows the list, so the playing preview is traced back to its own link.
  Future<String> _currentVideoUrl() async {
    final t = _tab;
    if (t == null) return '';
    final s = decodeEvalString(await t.eval(kFindVideoScript));
    final uri = Uri.tryParse(s);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return s;
    return '';
  }

  Future<void> _openDetected() async {
    final url = _url;
    if (url == null) return;
    var found = await _currentVideoUrl();
    if (found.isEmpty) found = _siteVideo ?? '';
    if (!mounted) return;
    final browse = isYoutubeBrowsePage(url);
    final videoUrl = found.isNotEmpty ? found : (browse ? '' : url);
    showDetectedSheet(
      context,
      pageUrl: url,
      videoUrl: videoUrl,
      pageTitle: _title,
      userAgent: _ua,
      media: _media.values.toList(),
      hasVideo: _hasVideo,
      pausePage: _pausePage,
    );
  }

  // ---- menu ----------------------------------------------------------------------------------------

  Future<void> _menu(String action) async {
    final url = _url;
    final t = _tab;
    switch (action) {
      case 'home':
        _goHome();
        break;
      case 'newtab':
        widget.onNewTab?.call(null, isPrivate: false);
        break;
      case 'private':
        widget.onNewTab?.call(null, isPrivate: true);
        break;
      case 'forward':
        await t?.forward();
        break;
      case 'bookmark':
        if (url == null) return;
        await _store.toggleBookmark(url, _title);
        if (mounted) setState(() {});
        _toast(_store.bookmarked(url) ? 'اتحفظت الصفحة' : 'اتشالت من المحفوظات');
        break;
      case 'desktop':
        final on = !(t?.desktop.value ?? _store.desktop);
        await _store.setFlag('web_desktop', on);
        if (t != null) {
          await t.setDesktop(on);
          if (url != null) await t.reload();
        }
        if (mounted) setState(() {});
        break;
      case 'find':
        if (url != null) setState(() => _find = true);
        break;
      case 'ads':
        await GeckoPrefs.setTracking(!GeckoPrefs.trackingProtection.value);
        if (url != null) await t?.reload();
        if (mounted) setState(() {});
        break;
      case 'ytinternal':
        await GeckoPrefs.setYtInternal(!GeckoPrefs.ytInternal.value);
        break;
      case 'ytclean':
        await GeckoPrefs.setYtClean(!GeckoPrefs.ytClean.value);
        if (url != null && url.contains('youtube.com')) await t?.reload();
        break;
      case 'google':
        _open(kGoogleAccountUrl);
        break;
      case 'passwords':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PasswordsScreen()));
        break;
      case 'settings':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
        break;
      case 'downloads':
        goToTab(2);
        break;
      case 'clear':
        await _clearData();
        break;
      case 'library':
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (ctx) => BrowserLibraryScreen(
              store: _store,
              onOpen: (u) {
                Navigator.pop(ctx);
                _open(u);
              },
            ),
          ),
        );
        if (mounted) setState(() {});
        break;
      case 'copy':
        if (url == null) return;
        await Clipboard.setData(ClipboardData(text: url));
        _toast('تم نسخ الرابط');
        break;
      case 'share':
        if (url == null) return;
        await _share(url);
        break;
      case 'close':
        widget.onClose?.call();
        break;
    }
  }

  Future<void> _clearData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح بيانات التصفح؟'),
        content: const Text('هيتمسح السجل والكوكيز والملفات المؤقتة. كلمات المرور المحفوظة مش هتتأثر.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    await _gecko.clearData(cookies: true, cache: true, history: true, passwords: false);
    await _store.clearHistory();
    if (mounted) setState(() {});
    _toast('تم مسح بيانات التصفح');
  }

  // ---- screen --------------------------------------------------------------------------------------

  Widget _header() {
    final vk = context.vk;
    final t = _tab;
    return Container(
      color: widget.isPrivate ? vk.primaryTint : vk.surface,
      padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.xs, Sp.xs, Sp.sm),
      child: Row(children: [
        IconButton(tooltip: 'رجوع', icon: const Ico(VI.arrow_back_rounded, size: IconSz.browser), onPressed: _back),
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: t?.secure ?? ValueNotifier<bool>(false),
            builder: (_, secure0, __) {
              final err = t?.error.value;
              final warn = err != null && err.isCertificate;
              final secure = (_url?.startsWith('https://') ?? false) && secure0 && !warn;
              return ValueListenableBuilder<bool>(
                valueListenable: t?.loading ?? ValueNotifier<bool>(false),
                builder: (_, loading, __) => TextField(
                  controller: _addr,
                  focusNode: _focus,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onSubmitted: _open,
                  textDirection: TextDirection.ltr,
                  style: context.tt.bodyMedium,
                  onTap: () => _addr.selection = TextSelection(baseOffset: 0, extentOffset: _addr.text.length),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: widget.isPrivate ? 'تصفح خفي · ابحث أو اكتب عنوان' : 'ابحث أو اكتب عنوان موقع',
                    hintTextDirection: TextDirection.rtl,
                    hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textSecondary),
                    prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 36),
                    prefixIcon: Center(
                      widthFactor: 1,
                      child: Ico(
                        warn ? VI.error_outline_rounded : (secure ? VI.lock_rounded : (widget.isPrivate ? VI.lock_outline_rounded : VI.public_rounded)),
                        size: 16,
                        color: warn ? vk.danger : (secure ? vk.success : vk.textSecondary),
                      ),
                    ),
                    suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 36),
                    suffixIcon: _url == null
                        ? null
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: _store.bookmarked(_url!) ? 'إزالة من المحفوظات' : 'حفظ الصفحة',
                              visualDensity: VisualDensity.compact,
                              icon: Ico(VI.star_rounded, size: 19, color: _store.bookmarked(_url!) ? vk.primary : vk.textSecondary),
                              onPressed: () => _menu('bookmark'),
                            ),
                            IconButton(
                              tooltip: loading ? 'إيقاف' : 'تحديث',
                              visualDensity: VisualDensity.compact,
                              icon: Ico(loading ? VI.close_rounded : VI.refresh_rounded, size: IconSz.browser),
                              onPressed: () => loading ? t?.stop() : t?.reload(),
                            ),
                          ]),
                    filled: true,
                    fillColor: vk.surfaceAlt,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide(color: vk.primary, width: 1.5)),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.onTabs != null) ...[
          const SizedBox(width: Sp.sm),
          Semantics(
            button: true,
            label: 'التبويبات',
            child: InkResponse(
              onTap: widget.onTabs,
              radius: 24,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), border: Border.all(color: vk.textSecondary, width: 1.75)),
                    child: Text('${widget.tabCount}', style: TextStyle(color: vk.text, fontSize: 12, fontWeight: FontWeight.w800, height: 1.0)),
                  ),
                ),
              ),
            ),
          ),
        ],
        PopupMenuButton<String>(
          tooltip: 'القائمة',
          icon: const Ico(VI.more_vert_rounded, size: IconSz.browser),
          onSelected: _menu,
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'newtab', child: Text('تبويب جديد')),
            const PopupMenuItem(value: 'private', child: Text('تبويب خفي')),
            const PopupMenuItem(value: 'home', child: Text('صفحة البداية')),
            if ((t?.canGoForward.value ?? false) && _url != null) const PopupMenuItem(value: 'forward', child: Text('للأمام')),
            if (_url != null) PopupMenuItem(value: 'bookmark', child: Text(_store.bookmarked(_url!) ? 'إزالة من المحفوظات' : 'حفظ الصفحة')),
            if (_url != null) const PopupMenuItem(value: 'find', child: Text('بحث في الصفحة')),
            if (_url != null) const PopupMenuItem(value: 'copy', child: Text('نسخ الرابط')),
            if (_url != null) const PopupMenuItem(value: 'share', child: Text('مشاركة')),
            CheckedPopupMenuItem(value: 'desktop', checked: t?.desktop.value ?? _store.desktop, child: const Text('نسخة الكمبيوتر')),
            CheckedPopupMenuItem(value: 'ads', checked: GeckoPrefs.trackingProtection.value, child: const Text('حظر الإعلانات والتتبع')),
            CheckedPopupMenuItem(value: 'ytinternal', checked: GeckoPrefs.ytInternal.value, child: const Text('فتح روابط يوتيوب بالصفحات الداخلية')),
            CheckedPopupMenuItem(value: 'ytclean', checked: GeckoPrefs.ytClean.value, child: const Text('تنظيف واجهة يوتيوب')),
            const PopupMenuItem(value: 'library', child: Text('الإشارات والسجل')),
            const PopupMenuItem(value: 'downloads', child: Text('التحميلات')),
            const PopupMenuItem(value: 'google', child: Text('حسابي Google')),
            const PopupMenuItem(value: 'passwords', child: Text('كلمات المرور المحفوظة')),
            const PopupMenuItem(value: 'clear', child: Text('مسح بيانات التصفح')),
            const PopupMenuItem(value: 'settings', child: Text('الإعدادات')),
            const PopupMenuItem(value: 'close', child: Text('إغلاق المتصفح')),
          ],
        ),
      ]),
    );
  }

  Widget _progressBar() {
    final t = _tab;
    if (t == null) return const SizedBox(height: 2.5);
    return SizedBox(
      height: 2.5,
      child: ValueListenableBuilder<bool>(
        valueListenable: t.loading,
        builder: (_, loading, __) => !loading
            ? const SizedBox.shrink()
            : ValueListenableBuilder<double>(
                valueListenable: t.progress,
                builder: (_, p, __) => LinearProgressIndicator(value: p <= 0.02 ? null : p, minHeight: 2.5),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    final t = _tab;
    final canDownload = _url != null && !isTiktokUrl(_url) && (looksLikeMedia(_url!) || _siteVideo != null || _hasVideo || _media.isNotEmpty);
    final videos = _media.values.where((m) => !m.image).length;
    final status = _gecko.status.value;
    final failed = _url != null && status == GeckoStatus.failed;
    final starting = _url != null && t == null && !failed;
    return Material(
      color: vk.bg,
      child: Column(children: [
        if (!_full) ...[
          // The status bar strip always stays; the toolbar below it slides away while reading.
          Container(height: top, color: vk.surface),
          ValueListenableBuilder<bool>(
            valueListenable: chromeHidden,
            builder: (_, hidden, child) => Collapsible(hidden: hidden && _url != null, alignment: Alignment.bottomCenter, child: child!),
            child: _header(),
          ),
          _progressBar(),
        ],
        Expanded(
          child: Stack(children: [
            // Kept in the tree on the start page too, so reopening a site is instant.
            if (t != null) Positioned.fill(child: Offstage(offstage: _url == null, child: GeckoView(key: ValueKey('gv-${t.id}'), tabId: t.id))),
            if (_url == null)
              Positioned.fill(
                child: BrowserHome(
                  store: _store,
                  sites: [
                    for (var i = 0; i < kSites.length; i++)
                      SiteTile(id: kSites[i].id, name: kSites[i].name, index: i, onTap: () => kSites[i].id == 'youtube' ? openSite(kSites[i]) : _open(kSites[i].url)),
                  ],
                  onOpen: _open,
                  onClearHistory: () async {
                    await _store.clearHistory();
                    if (mounted) setState(() {});
                  },
                ),
              ),
            if (failed || starting) Positioned.fill(child: GeckoSplash(status: status, error: _gecko.error, onRetry: _retryEngine)),
            if (_url != null && t != null)
              Positioned.fill(
                child: ValueListenableBuilder<GeckoError?>(
                  valueListenable: t.error,
                  builder: (_, err, __) => err == null
                      ? const SizedBox.shrink()
                      : ColoredBox(
                          color: vk.bg,
                          child: EmptyState(
                            icon: VI.wifi_off_rounded,
                            title: 'الصفحة مش راضية تفتح',
                            subtitle: 'اتأكد من الرابط والإنترنت\n${err.reason}',
                            action: VkButton(
                              label: 'حاول تاني',
                              icon: VI.refresh_rounded,
                              expand: false,
                              onPressed: () {
                                t.error.value = null;
                                t.reload();
                              },
                            ),
                          ),
                        ),
                ),
              ),
            if (_url != null && t != null && !_full) PositionedDirectional(top: 6, start: 8, child: AdblockChip(tab: t)),
            // Floating download arrow: appears when the page has something to save, and can be dragged anywhere.
            if (!_full)
              LayoutPositionedFab(
                visible: canDownload,
                offset: _fab,
                count: videos == 0 && _siteVideo != null ? 1 : videos,
                onTap: _openDetected,
                onDrag: (delta) => setState(() {
                  final size = MediaQuery.of(context).size;
                  final rtl = Directionality.of(context) == TextDirection.rtl;
                  _fab = Offset(
                    (_fab.dx + (rtl ? delta.dx : -delta.dx)).clamp(8.0, size.width - 42).toDouble(),
                    (_fab.dy - delta.dy).clamp(8.0, size.height * 0.65).toDouble(),
                  );
                }),
              ),
            if (_find && t != null)
              Positioned(left: 0, right: 0, bottom: MediaQuery.of(context).viewInsets.bottom, child: FindBar(tab: t, onClose: () => setState(() => _find = false))),
          ]),
        ),
      ]),
    );
  }
}

class LayoutPositionedFab extends StatelessWidget {
  final bool visible;
  final Offset offset;
  final int count;
  final VoidCallback onTap;
  final ValueChanged<Offset> onDrag;
  const LayoutPositionedFab({super.key, required this.visible, required this.offset, required this.count, required this.onTap, required this.onDrag});

  @override
  Widget build(BuildContext context) {
    return PositionedDirectional(
      end: offset.dx,
      bottom: offset.dy,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedScale(
          scale: visible ? 1 : 0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          child: GestureDetector(
            onPanUpdate: (d) => onDrag(d.delta),
            child: Semantics(
              button: true,
              label: 'تحميل من الصفحة',
              child: Pressable(
                onTap: onTap,
                child: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, height: 1.0)),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  largeSize: 14,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      color: Color(0xEEFFFFFF),
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: const Ico(VI.arrow_downward_rounded, color: Color(0xFF17142E), size: 15),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
