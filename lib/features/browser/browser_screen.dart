import '../formats/format_sheet.dart';
import 'copy_link_guide.dart';
import '../../core/safety/adult_shield_script.dart';
import '../../core/safety/adult_guard.dart';
import '../../core/icons/vk_icons.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/links.dart';
import '../../core/engine/passwords.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import 'adblock/ad_block.dart';
import '../settings/passwords_screen.dart';
import 'blob_script.dart';
import 'browser_home.dart';
import 'browser_library_screen.dart';
import 'browser_ua.dart';
import 'browser_store.dart';
import 'detected_sheet.dart';
import 'file_detect.dart';
import 'file_download_flow.dart';
import 'password_flow.dart';
import 'password_js.dart';
import 'sniffer.dart';
import 'site_profiles.dart';
import 'yt_route.dart';

/// Hides every scroll bar inside web pages; scrolling by touch is unchanged.
const String kHideScrollbarsScript = '''(function(){try{if(document.getElementById('ib-noscroll'))return;var s=document.createElement('style');s.id='ib-noscroll';s.textContent='html,body,*{scrollbar-width:none!important;-ms-overflow-style:none!important}*::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}';(document.head||document.documentElement).appendChild(s);}catch(e){}})();''';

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
  final int tabCount;
  final VoidCallback? onTabs;
  final VoidCallback? onNewTab;
  final void Function(String title, String? url)? onInfo;
  const BrowserScreen({super.key, this.onClose, this.active = true, this.initialUrl, this.tabCount = 1, this.onTabs, this.onNewTab, this.onInfo});
  @override
  State<BrowserScreen> createState() => BrowserScreenState();
}

class BrowserScreenState extends State<BrowserScreen> {
  static const _mobileUa = kChromeMobileUa; // same Chrome identity as the Google sign-in page
  static const _desktopUa = kChromeDesktopUa;
  late final WebViewController _wc;
  final _store = BrowserStore();
  final _guard = AdGuard(); // ad blocker: touch tracking and the blocked counter for this tab
  final _addr = TextEditingController();
  final _focus = FocusNode();
  // Progress changes many times per page: it repaints only the bar, not the whole browser.
  final _progress = ValueNotifier<int>(0);
  final _media = <String, SniffedMedia>{};
  String? _url; // null = browser home
  String _title = '';
  String? _failed;
  bool _loading = false;
  bool _hasVideo = false;
  String? _siteVideo; // real page address of the video on a known site (TikTok, Facebook, X ...)
  Timer? _probeTimer;
  bool _probing = false;
  bool _canForward = false;
  bool _sslBad = false; // certificate rejected for the current page: never show the secure lock
  Offset _fab = const Offset(16, 20); // distance from the end and bottom edges
  DateTime _lastMainNav = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastBlockToast = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<dynamic>? _dlSub; // downloads the page asks for (pdf, zip, apk ...)
  static String? _lastDlUrl; // shared by all tabs so one download never opens two sheets
  static DateTime _lastDlAt = DateTime.fromMillisecondsSinceEpoch(0);
  late final BlobReceiver _blob = BlobReceiver(
    onDone: (n) => _toast('اتحفظ الملف: $n ✅'),
    onError: (m) => _toast('تعذر حفظ الملف: $m'),
  );
  List<LoginChoice>? _logins; // saved logins for the page on screen (the "تعبئة" chip)
  bool _pwPrompting = false;

  String get _ua => _store.desktop ? _desktopUa : _mobileUa;

  @override
  void initState() {
    super.initState();
    _wc = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(_mobileUa)
      ..addJavaScriptChannel('IbetooBridge', onMessageReceived: (m) => _onPageMessage(m.message))
      ..addJavaScriptChannel(kBlobChannel, onMessageReceived: (m) => _blob.handle(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (!mounted) return;
          _progress.value = p;
          if (p >= 10 && p < 30) {
            _cleanYoutube();
            _blockAds();
            if (isTiktokUrl(_url)) _wc.runJavaScript(kTiktokScript).catchError((Object _) {});
          }
          if (p >= 40 && p < 55) _inject();
        },
        onSslAuthError: (SslAuthError e) {
          // Invalid certificate: refuse the connection and say so honestly.
          e.cancel();
          if (!mounted) return;
          setState(() {
            _sslBad = true;
            _loading = false;
            _failed = 'شهادة الأمان للموقع غير صالحة، تم إيقاف الاتصال لحمايتك.';
          });
        },
        onPageStarted: (u) {
          if (!mounted) return;
          if (AdultGuard.isAdultUrl(u)) {
            AdultGuard.warn();
            _wc.loadRequest(Uri.parse('about:blank'));
            return;
          }
          setState(() {
            _loading = true;
            _failed = null;
            if (u != _url) {
              _sslBad = false;
              _guard.newPage();
            }
          });
          chromeHidden.value = false;
          _onUrl(u);
          _cleanYoutube();
          _blockAds(u);
        },
        onPageFinished: (u) async {
          if (!mounted) return;
          setState(() => _loading = false);
          _onUrl(u);
          _cleanYoutube();
          _blockAds(u);
          _inject();
          _probeSiteVideo();
          final title = await _wc.getTitle() ?? '';
          final forward = await _wc.canGoForward();
          if (!mounted) return;
          setState(() {
            _title = title;
            _canForward = forward;
          });
          _report();
          if (u.startsWith('http')) _store.visit(u, title);
        },
        onUrlChange: (c) {
          final u = c.url;
          if (u != null) _onUrl(u);
        },
        onWebResourceError: (e) {
          if (mounted && e.isForMainFrame == true) {
            if (_recoverFromRedirect(e)) return;
            setState(() {
              if (e.errorType == WebResourceErrorType.failedSslHandshake) _sslBad = true;
              _failed = e.description;
              _loading = false;
            });
          }
        },
        onNavigationRequest: (r) {
          final uri = Uri.tryParse(r.url);
          if (uri == null) return NavigationDecision.prevent;
          if (AdultGuard.isAdultUrl(r.url)) {
            if (r.isMainFrame) AdultGuard.warn();
            return NavigationDecision.prevent;
          }
          if (_guard.shouldBlock(r.url, _url, mainFrame: r.isMainFrame)) {
            if (r.isMainFrame) _announceBlocked();
            return NavigationDecision.prevent;
          }
          if (r.isMainFrame && classifyCopyLink(r.url) != CopyLinkRoute.browser) {
            // Social / video platforms are never loaded here (also when a redirect lands on one): copy-link guide instead.
            final target = r.url;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) handleGuidedUrl(context, target);
            });
            return NavigationDecision.prevent;
          }
          if (r.isMainFrame && r.url != _url) {
            // Playlists, videos and channels of YouTube open in the app's own pages.
            final route = classifyYoutubeUrl(r.url);
            if (route.kind != YtRouteKind.none) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) openYoutubeRoute(context, route);
              });
              return NavigationDecision.prevent;
            }
          }
          if (r.isMainFrame && isFileNavigation(r.url)) {
            // A link to a file (zip, pdf, apk, Drive/Dropbox direct link ...): offer to save it instead of opening it.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _offerDownload(WebDownload(url: r.url, userAgent: _ua, referer: _url));
            });
            return NavigationDecision.prevent;
          }
          if (r.isMainFrame) _lastMainNav = DateTime.now();
          if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'about') return NavigationDecision.navigate;
          return NavigationDecision.prevent; // intent:, vnd.youtube:, market: ...
        },
      ));
    _focus.addListener(_onFocus);
    _dlSub = Engine.webDownloadEvents.listen((dynamic e) {
      if (e is! Map) return;
      final d = WebDownload.fromEvent(e);
      if (d != null && mounted && widget.active) _offerDownload(d);
    });
    AdBlock.init();
    _probeTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _probeSiteVideo());
    _store.load().then((_) {
      if (!mounted) return;
      if (_store.desktop) _wc.setUserAgent(_desktopUa);
      setState(() {});
    });
    final first = widget.initialUrl;
    if (first != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _open(first) : null);
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _dlSub?.cancel();
    _focus.removeListener(_onFocus);
    _addr.dispose();
    _focus.dispose();
    _progress.dispose();
    super.dispose();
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

  DateTime _lastYtClean = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _cleanYoutube() async {
    final u = _url;
    if (u == null || !u.contains('youtube.com') || u.contains('music.youtube.com')) return;
    // The script is idempotent but runs on every progress tick: once per second is plenty and keeps scrolling smooth.
    final now = DateTime.now();
    if (now.difference(_lastYtClean) < const Duration(seconds: 1)) return;
    _lastYtClean = now;
    try {
      await _wc.runJavaScript(kYoutubeCleanScript);
    } catch (_) {}
  }

  /// On a known site, finds the video the person is looking at and keeps its real page address,
  /// so the download button is ready at once and one tap shows the engine's full information.
  Future<void> _probeSiteVideo() async {
    if (!mounted || !widget.active || _probing) return;
    final u = _url;
    if (u == null || profileFor(u) == null) return;
    // YouTube lists have nothing to find (the native page replaces them): skip the page scan there.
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

  /// Injects the ad-blocking rules (light rules on supported sites, full rules elsewhere).
  Future<void> _blockAds([String? u]) async {
    // adult shield: always on, whatever the ad-blocker setting is
    try {
      await _wc.runJavaScript(adultShieldScript());
    } catch (_) {}
    final script = AdBlock.scriptFor(u ?? _url);
    if (script == null) return;
    try {
      await _wc.runJavaScript(script);
    } catch (_) {}
  }

  Future<void> _inject() async {
    try {
      if (isTiktokUrl(_url)) await _wc.runJavaScript(kTiktokScript);
      await _wc.runJavaScript(kSnifferScript);
      await _wc.runJavaScript(kHideScrollbarsScript);
      await _wc.runJavaScript(kPasswordScript);
    } catch (_) {
      // The page may be navigating away; the next load injects again.
    }
  }

  void _pausePage() {
    _wc.runJavaScript("document.querySelectorAll('video,audio').forEach(function(m){m.pause()})").catchError((Object _) {});
  }

  void _onPageMessage(String message) {
    if (!mounted || _url == null) return;
    final data = decodeBridgeMessage(message);
    if (data == null) return;
    switch (data['type']) {
      case 'tap':
        _guard.pageTap(
          linkHost: data['link'] is String ? data['link'] as String : '',
          player: data['player'] == true,
        );
        break;
      case 'ttdl':
        if (_url != null) {
          showFormatSheet(context, _url!);
        }
        break;
      case 'adblock':
        final n = data['n'];
        if (n is int) _guard.pageBlocked = n;
        break;
      case 'scroll':
        if (widget.active && !_focus.hasFocus) chromeHidden.value = data['hide'] == true;
        break;
      case 'media':
        final items = data['items'];
        var changed = false;
        if (items is List) {
          for (final raw in items) {
            final m = SniffedMedia.tryParse(raw);
            if (m != null && _media.length < 300 && !_media.containsKey(m.url)) {
              _media[m.url] = m;
              changed = true;
            }
          }
        }
        final video = data['video'] == true;
        if (changed || video != _hasVideo) setState(() => _hasVideo = video);
        break;
      case 'image':
        final m = SniffedMedia.tryParse({'u': data['u'], 'k': 'i'});
        if (m != null) _imageSheet(m);
        break;
      case 'pwsave':
        _onPasswordSubmit(data);
        break;
      case 'pwfield':
        _onPasswordField();
        break;
    }
  }

  // ---- saved passwords ----------------------------------------------------------------------------

  Future<List<LoginChoice>> _loginsFor(String host) async {
    if (host.isEmpty) return const [];
    // the engine also matches saved logins of the parent domain
    return [for (final e in await Passwords.find(host)) LoginChoice(e.user, e.pass)];
  }

  /// The person submitted a login: offer to save it (or update it), unless they said never for this site.
  Future<void> _onPasswordSubmit(Map<String, dynamic> data) async {
    final cap = parsePasswordMessage(data, passwordHostOf(_url));
    if (cap == null || _pwPrompting) return;
    _pwPrompting = true;
    try {
      if (await PasswordNever.contains(cap.host)) return;
      var update = false;
      for (final e in await Passwords.find(cap.host)) {
        if (e.user == cap.user) {
          if (e.pass == cap.pass) return; // already saved exactly like this
          update = true;
        }
      }
      if (!mounted) return;
      final choice = await showSavePasswordSheet(context, host: cap.host, user: cap.user, update: update);
      if (choice == SaveChoice.save) {
        await Passwords.save(host: cap.host, user: cap.user, pass: cap.pass);
        _toast(update ? 'اتحدّثت كلمة السر' : 'اتحفظت كلمة السر');
      } else if (choice == SaveChoice.never) {
        await PasswordNever.add(cap.host);
      }
    } catch (_) {
      // storage unavailable: the page keeps working, nothing is saved
    } finally {
      _pwPrompting = false;
    }
  }

  /// A login form is on screen: show the "تعبئة" chip when logins are saved for this site.
  Future<void> _onPasswordField() async {
    final host = passwordHostOf(_url);
    if (host.isEmpty) return;
    try {
      final list = await _loginsFor(host);
      if (!mounted || list.isEmpty || passwordHostOf(_url) != host) return;
      setState(() => _logins = list);
    } catch (_) {}
  }

  Future<void> _fillLogin(LoginChoice c) async {
    try {
      await _wc.runJavaScript(passwordFillScript(c.user, c.pass));
    } catch (_) {}
    if (mounted) setState(() => _logins = null);
  }

  // ---- file downloads -----------------------------------------------------------------------------

  void _downloadStarted() {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: const Text('بدأ التحميل'), action: SnackBarAction(label: 'التحميلات', onPressed: () => goToTab(2))));
  }

  /// A page asked for a file (or a link points to one): ask what to call it, then save it.
  Future<void> _offerDownload(WebDownload event) async {
    if (!mounted || !widget.active || event.isStreamManifest) return;
    if (!event.isWeb && !event.isBlob && !event.isData) return;
    final now = DateTime.now();
    if (_lastDlUrl == event.url && now.difference(_lastDlAt) < const Duration(seconds: 4)) return;
    _lastDlUrl = event.url;
    _lastDlAt = now;
    if (AdultGuard.isAdultUrl(event.url)) {
      AdultGuard.warn();
      return;
    }
    final d = WebDownload(
      url: event.url,
      userAgent: event.userAgent ?? _ua,
      referer: event.referer ?? _url,
      contentDisposition: event.contentDisposition,
      mimeType: event.mimeType,
      contentLength: event.contentLength,
    );
    final name = await showFileDownloadSheet(context, d);
    if (name == null || !mounted) return;
    try {
      if (d.isBlob) {
        _blob.reset();
        _toast('بنجهّز الملف…');
        await _wc.runJavaScript(blobFetchScript(url: d.url, id: '${DateTime.now().microsecondsSinceEpoch}', name: name, mime: d.mimeType));
      } else if (d.isData) {
        await saveDataUrl(d, name);
        _toast('اتحفظ الملف: $name ✅');
      } else {
        await startFileDownload(d, name);
        _downloadStarted();
      }
    } catch (e) {
      _toast('تعذر بدء التحميل: ${rawError(e).split('<-').first}');
    }
  }

  void _onUrl(String u) {
    if (!mounted || u == 'about:blank' || u.isEmpty) return;
    if (_url != u) {
      final samePage = _url != null && _url!.split('#').first == u.split('#').first;
      setState(() {
        _url = u;
        if (!samePage) {
          _logins = null;
          _media.clear();
          _hasVideo = false;
          _siteVideo = null;
          _title = '';
        }
        if (!_focus.hasFocus) _addr.text = u;
      });
      _report();
    }
  }

  void _open(String input) {
    final t = input.trim();
    if (t.isEmpty) return;
    Uri? uri;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(t)) {
      uri = Uri.tryParse(t);
      if (uri != null && uri.scheme != 'http' && uri.scheme != 'https') uri = null;
    } else if (!t.contains(' ') && t.contains('.')) {
      uri = Uri.tryParse('https://$t');
    }
    final target = uri ?? Uri.https('www.google.com', '/search', {'q': t});
    if (AdultGuard.isAdultQuery(t) || AdultGuard.isAdultUrl(target.toString())) {
      FocusScope.of(context).unfocus();
      AdultGuard.warn();
      return;
    }
    FocusScope.of(context).unfocus();
    if (handleGuidedUrl(context, target.toString())) return;
    _guard.userAction();
    chromeHidden.value = false;
    _progress.value = 0;
    setState(() {
      _url = target.toString();
      _addr.text = _url!;
      _failed = null;
      _media.clear();
      _hasVideo = false;
      _title = '';
    });
    _report();
    _wc.loadRequest(target);
  }

  void _goHome() {
    _pausePage();
    chromeHidden.value = false;
    setState(() {
      _url = null;
      _addr.clear();
      _failed = null;
      _loading = false;
      _media.clear();
      _hasVideo = false;
      _title = '';
    });
    _report();
    _wc.loadRequest(Uri.parse('about:blank'));
  }

  /// Back inside the page when possible; false means "nothing left to go back to" (the host closes the browser).
  Future<bool> goBackIfPossible() async {
    chromeHidden.value = false;
    if (_url == null) return false;
    if (await _wc.canGoBack()) {
      await _wc.goBack();
      return true;
    }
    return false;
  }

  Future<void> _back() async {
    if (!await goBackIfPossible()) widget.onClose?.call();
  }

  /// A redirect to an ad page was refused: say so quietly, at most once every few seconds.
  void _announceBlocked() {
    final now = DateTime.now();
    if (!mounted || now.difference(_lastBlockToast) < const Duration(seconds: 4)) return;
    _lastBlockToast = now;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(const SnackBar(duration: Duration(seconds: 2), content: Text('تم منع تحويل إعلاني والبقاء في الصفحة')));
  }

  /// A page that just loaded through a redirect nobody asked for and failed (ERR_CONNECTION_REFUSED,
  /// name not resolved, timeout...): go back to the page the person was on instead of showing the error.
  bool _recoverFromRedirect(WebResourceError e) {
    const recoverable = {
      WebResourceErrorType.connect,
      WebResourceErrorType.hostLookup,
      WebResourceErrorType.timeout,
      WebResourceErrorType.badUrl,
      WebResourceErrorType.redirectLoop,
      WebResourceErrorType.unknown,
    };
    if (!recoverable.contains(e.errorType) || !_guard.failureLooksLikeRedirect) return false;
    if (DateTime.now().difference(_lastMainNav) > const Duration(seconds: 15)) return false;
    if (!AdBlock.siteEnabled(_url)) return false;
    _wc.canGoBack().then((can) {
      if (!mounted) return;
      if (can) {
        _wc.goBack();
        _announceBlocked();
        setState(() => _loading = false);
      } else {
        setState(() {
          _failed = e.description;
          _loading = false;
        });
      }
    });
    return true;
  }

  void _toast(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _menu(String action) async {
    final url = _url;
    switch (action) {
      case 'home':
        _goHome();
        break;
      case 'newtab':
        widget.onNewTab?.call();
        break;
      case 'forward':
        await _wc.goForward();
        break;
      case 'bookmark':
        if (url == null) return;
        await _store.toggleBookmark(url, _title);
        if (mounted) setState(() {});
        _toast(_store.bookmarked(url) ? 'اتحفظت الصفحة' : 'اتشالت من المحفوظات');
        break;
      case 'desktop':
        await _store.setFlag('web_desktop', !_store.desktop);
        await _wc.setUserAgent(_ua);
        if (url != null) await _wc.reload();
        if (mounted) setState(() {});
        break;
      case 'ads':
        await AdBlock.setMaster(!AdBlock.master);
        await _store.setFlag('web_block_ads', AdBlock.master);
        if (url != null) await _wc.reload();
        if (mounted) setState(() {});
        break;
      case 'adsite':
        await AdBlock.setSite(url, !AdBlock.siteEnabled(url));
        if (url != null) await _wc.reload();
        if (mounted) setState(() {});
        break;
      case 'google':
        _open(kGoogleAccountUrl);
        break;
      case 'passwords':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PasswordsScreen()));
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
        await const MethodChannel('vidora/engine').invokeMethod('shareText', url);
        break;
      case 'close':
        widget.onClose?.call();
        break;
    }
  }

  Future<void> _imageSheet(SniffedMedia m) async {
    HapticFeedback.mediumImpact();
    final page = _url ?? '';
    final save = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Sp.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            MediaThumb(url: m.url, width: 220, height: 160),
            const SizedBox(height: Sp.lg),
            VkButton(label: 'تحميل الصورة', icon: VI.download_rounded, onPressed: () => Navigator.pop(ctx, true)),
          ]),
        ),
      ),
    );
    if (save != true) return;
    try {
      await Engine.saveImage(m.url, page);
      _toast('تم حفظ الصورة في المعرض ✅');
    } catch (e) {
      _toast('تعذر حفظ الصورة: ${rawError(e).split('<-').first}');
    }
  }

  /// The address of the video the person is looking at right now. On YouTube result lists the
  /// address bar still shows the list, so the playing preview is traced back to its own link.
  Future<String> _currentVideoUrl() async {
    try {
      final r = await _wc.runJavaScriptReturningResult(kFindVideoScript);
      var s = r.toString();
      if (s.startsWith('"')) s = jsonDecode(s) as String;
      final uri = Uri.tryParse(s);
      if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return s;
    } catch (_) {}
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

  Widget _header() {
    final vk = context.vk;
    final secure = (_url?.startsWith('https://') ?? false) && !_sslBad;
    final warn = _sslBad;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.xs, Sp.xs, Sp.sm),
      child: Row(children: [
        IconButton(tooltip: 'رجوع', icon: const Ico(VI.arrow_back_rounded, size: 20), onPressed: _back),
        Expanded(
          child: TextField(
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
              hintText: 'ابحث أو اكتب عنوان موقع',
              hintTextDirection: TextDirection.rtl,
              hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textSecondary),
              prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 36),
              prefixIcon: Center(
                widthFactor: 1,
                child: Ico(
                  warn ? VI.error_outline_rounded : (secure ? VI.lock_rounded : VI.public_rounded),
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
                        tooltip: _loading ? 'إيقاف' : 'تحديث',
                        visualDensity: VisualDensity.compact,
                        icon: Ico(_loading ? VI.close_rounded : VI.refresh_rounded, size: 20),
                        onPressed: () {
                          if (_loading) {
                            _wc.runJavaScript('window.stop()').catchError((Object _) {});
                            setState(() => _loading = false);
                          } else {
                            _wc.reload();
                          }
                        },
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
          icon: const Ico(VI.more_vert_rounded, size: 20),
          onSelected: _menu,
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'home', child: Text('صفحة البداية')),
            if (_canForward && _url != null) const PopupMenuItem(value: 'forward', child: Text('للأمام')),
            if (_url != null)
              PopupMenuItem(value: 'bookmark', child: Text(_store.bookmarked(_url!) ? 'إزالة من المحفوظات' : 'حفظ الصفحة')),
            if (_url != null) const PopupMenuItem(value: 'copy', child: Text('نسخ الرابط')),
            if (_url != null) const PopupMenuItem(value: 'share', child: Text('مشاركة')),
            CheckedPopupMenuItem(value: 'desktop', checked: _store.desktop, child: const Text('نسخة الكمبيوتر')),
            CheckedPopupMenuItem(value: 'ads', checked: AdBlock.master, child: const Text('حظر الإعلانات والتتبع')),
            if (_url != null && AdBlock.master)
              CheckedPopupMenuItem(value: 'adsite', checked: AdBlock.siteEnabled(_url), child: const Text('الحظر في هذا الموقع')),
            if (_url != null && AdBlock.siteEnabled(_url) && _guard.total > 0)
              PopupMenuItem(enabled: false, height: 32, child: Text('تم حظر ${_guard.total} إعلان', style: const TextStyle(fontSize: 12))),
            const PopupMenuItem(value: 'library', child: Text('الإشارات والسجل')),
            const PopupMenuItem(value: 'google', child: Text('حسابي Google')),
            const PopupMenuItem(value: 'passwords', child: Text('كلمات المرور المحفوظة')),
            const PopupMenuItem(value: 'newtab', child: Text('تبويب جديد')),
            const PopupMenuItem(value: 'close', child: Text('إغلاق المتصفح')),
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    final canDownload = _url != null && !isTiktokUrl(_url) && (looksLikeMedia(_url!) || _siteVideo != null || _hasVideo || _media.isNotEmpty);
    final videos = _media.values.where((m) => !m.image).length;
    return Material(
      color: vk.bg,
      child: Column(children: [
        // The status bar strip always stays; the toolbar below it slides away while reading.
        Container(height: top, color: vk.surface),
        ValueListenableBuilder<bool>(
          valueListenable: chromeHidden,
          builder: (_, hidden, child) => Collapsible(hidden: hidden && _url != null, alignment: Alignment.bottomCenter, child: child!),
          child: Container(color: vk.surface, child: _header()),
        ),
        SizedBox(
          height: 2.5,
          child: _loading
              ? ValueListenableBuilder<int>(
                  valueListenable: _progress,
                  builder: (_, p, __) => LinearProgressIndicator(value: p <= 0 ? null : p / 100, minHeight: 2.5),
                )
              : null,
        ),
        Expanded(
          child: Stack(children: [
            // Kept in the tree on the start page too, so reopening a site is instant.
            Positioned.fill(child: Offstage(offstage: _url == null, child: WebViewWidget(controller: _wc))),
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
            if (_url != null && _failed != null)
              Positioned.fill(
                child: ColoredBox(
                  color: vk.bg,
                  child: EmptyState(
                    icon: VI.wifi_off_rounded,
                    title: 'الصفحة مش راضية تفتح',
                    subtitle: 'اتأكد من الرابط والإنترنت\n$_failed',
                    action: VkButton(
                      label: 'حاول تاني',
                      icon: VI.refresh_rounded,
                      expand: false,
                      onPressed: () {
                        setState(() => _failed = null);
                        _wc.reload();
                      },
                    ),
                  ),
                ),
              ),
            if (_url != null && _logins != null && _logins!.isNotEmpty)
              Positioned(
                left: Sp.md,
                right: Sp.md,
                bottom: 12 + MediaQuery.of(context).viewInsets.bottom,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FillChip(logins: _logins!, onFill: _fillLogin, onClose: () => setState(() => _logins = null)),
                ),
              ),
            // Floating download arrow: appears when the page has something to save, and can be dragged anywhere.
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
