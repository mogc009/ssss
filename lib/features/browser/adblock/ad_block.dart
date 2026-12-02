import 'package:shared_preferences/shared_preferences.dart';
import 'ad_hosts.dart';
import 'ad_script.dart';

export 'ad_hosts.dart' show isBlockedAdHost, isSoftProfileHost, registrableDomain;

/// Settings and decisions of the in-app ad blocker.
///
/// One master switch (also in Settings) plus a per-site switch in the browser menu. The page-side
/// rules live in [buildAdBlockScript]; this class decides when to inject them and which
/// navigations to refuse.
class AdBlock {
  AdBlock._();

  static bool master = true;
  static final Set<String> _offSites = {};
  static bool _loaded = false;
  static String? _fullScript, _softScript;

  static const _kMaster = 'web_block_ads';
  static const _kSites = 'adblock_off_sites';

  static Future<void> init() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    master = p.getBool(_kMaster) ?? true;
    _offSites
      ..clear()
      ..addAll(p.getStringList(_kSites) ?? const []);
    _loaded = true;
  }

  static Future<void> setMaster(bool v) async {
    master = v;
    (await SharedPreferences.getInstance()).setBool(_kMaster, v);
  }

  static String _siteKey(String host) => registrableDomain(host);

  static bool siteEnabled(String? url) {
    if (!master) return false;
    final host = Uri.tryParse(url ?? '')?.host ?? '';
    if (host.isEmpty) return true;
    return !_offSites.contains(_siteKey(host));
  }

  static Future<void> setSite(String? url, bool enabled) async {
    final host = Uri.tryParse(url ?? '')?.host ?? '';
    if (host.isEmpty) return;
    if (enabled) {
      _offSites.remove(_siteKey(host));
    } else {
      _offSites.add(_siteKey(host));
    }
    (await SharedPreferences.getInstance()).setStringList(_kSites, _offSites.toList());
  }

  /// The script for [url], or null when blocking is off for it.
  static String? scriptFor(String? url) {
    if (!siteEnabled(url)) return null;
    final host = Uri.tryParse(url ?? '')?.host ?? '';
    if (host.isNotEmpty && isSoftProfileHost(host)) return _softScript ??= buildAdBlockScript(soft: true);
    return _fullScript ??= buildAdBlockScript(soft: false);
  }
}

/// Why a main-frame navigation was refused (null = allowed).
enum NavBlock { adHost, popunder, playerTap, scriptJump, adPattern }

/// Per-tab state for navigation decisions and the blocked counter.
///
/// Movie and file sites hijack the first tap on the player: it opens a pop-up or throws the
/// whole tab to an ad page (often a dead host: ERR_CONNECTION_REFUSED). The rules below keep the tab on the page:
///  - an ad host is always refused;
///  - a cross-site jump within [_playerWindow] after a tap on the player/overlay is refused;
///  - a cross-site jump with no touch or typed address at all in the last [_gestureWindow]
///    (a script, or a tap inside an iframe we cannot see) is refused;
///  - a tap on a real link to a site, and the redirect chain that follows it, is allowed.
/// Sign-in providers and the supported sites ([isAllowedHost]) are never refused.
class AdGuard {
  AdGuard({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  static const _playerWindow = Duration(milliseconds: 2500);
  static const _gestureWindow = Duration(seconds: 8);
  static final _never = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime _lastTyped = _never; // the person typed or chose an address
  DateTime _lastTap = _never; // the person touched the page
  DateTime _chainUntil = _never; // redirects after an allowed link tap
  bool _tapOnPlayer = false;
  String _tapLinkDomain = ''; // registrable domain of the tapped link, '' when it was not a link
  int navBlocked = 0;
  int pageBlocked = 0; // reported by the page script
  NavBlock? lastReason;
  int get total => navBlocked + pageBlocked;

  /// The person typed an address or chose a bookmark: whatever it redirects to is theirs.
  void userAction() => _lastTyped = _now();

  /// The person touched the page. [linkHost] is the host of the link under the finger (empty when none),
  /// [player] is true when the touch hit a video, player, iframe or a big overlay.
  void pageTap({String linkHost = '', bool player = false}) {
    _lastTap = _now();
    _tapOnPlayer = player && linkHost.isEmpty;
    _tapLinkDomain = linkHost.isEmpty ? '' : registrableDomain(linkHost);
  }

  void newPage() {
    navBlocked = 0;
    pageBlocked = 0;
  }

  bool _within(DateTime t, Duration d) => _now().difference(t) < d;

  static final _adLabel = RegExp(r'^(ads?|adv|adserver|click|clk|track|trk|pop|popup|popunder|redir|redirect|banner|push|rtb|dsp)\d*$');
  static final _adQuery = RegExp(r'(^|[?&])(zoneid|zone_id|campaignid|campaign_id|clickid|click_id|subid|sub_id|pubid|pub_id|aff_id|adid|ad_id|bannerid)=', caseSensitive: false);

  bool _looksLikeAd(Uri uri) =>
      _adLabel.hasMatch(uri.host.split('.').first) || _adQuery.hasMatch(uri.query.isEmpty ? '' : '?${uri.query}');

  /// The reason a main-frame navigation to [target] must be refused, or null to let it through.
  NavBlock? check(String target, String? pageUrl, {bool mainFrame = true}) {
    final uri = Uri.tryParse(target);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return null;
    if (!AdBlock.siteEnabled(pageUrl)) return null;
    final host = uri.host;
    if (isBlockedAdHost(host)) return NavBlock.adHost;
    final pageHost = Uri.tryParse(pageUrl ?? '')?.host ?? '';
    if (!mainFrame || pageHost.isEmpty || isSoftProfileHost(pageHost)) return null;
    final targetDomain = registrableDomain(host);
    if (targetDomain == registrableDomain(pageHost)) return null;
    if (isAllowedHost(host)) return null;
    if (_within(_lastTyped, _gestureWindow)) return null;
    if (_tapLinkDomain.isNotEmpty && _within(_lastTap, _gestureWindow) && targetDomain == _tapLinkDomain) {
      _chainUntil = _now().add(_gestureWindow);
      return null;
    }
    if (_now().isBefore(_chainUntil)) return _looksLikeAd(uri) ? NavBlock.adPattern : null;
    if (_tapOnPlayer && _within(_lastTap, _playerWindow)) return NavBlock.playerTap;
    if (!_within(_lastTap, _gestureWindow)) return NavBlock.scriptJump;
    return _looksLikeAd(uri) ? NavBlock.adPattern : null;
  }

  /// Whether a main-frame navigation to [target] must be refused (also counts it).
  bool shouldBlock(String target, String? pageUrl, {bool mainFrame = true}) {
    final why = check(target, pageUrl, mainFrame: mainFrame);
    if (why == null) return false;
    navBlocked++;
    lastReason = why;
    return true;
  }

  /// True when a failed page load right now is most likely the result of a redirect nobody asked for:
  /// no address was typed in the last seconds and the person did not tap a link.
  bool get failureLooksLikeRedirect =>
      !_within(_lastTyped, const Duration(seconds: 4)) && !(_tapLinkDomain.isNotEmpty && _within(_lastTap, _gestureWindow));
}
