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

/// Per-tab state for navigation decisions and the blocked counter.
class AdGuard {
  DateTime _lastAction = DateTime.fromMillisecondsSinceEpoch(0);
  int navBlocked = 0;
  int pageBlocked = 0; // reported by the page script
  int get total => navBlocked + pageBlocked;

  /// The person touched the page or typed an address.
  void userAction() => _lastAction = DateTime.now();

  bool get _recentAction => DateTime.now().difference(_lastAction) < const Duration(seconds: 5);

  void newPage() {
    navBlocked = 0;
    pageBlocked = 0;
  }

  static final _adLabel = RegExp(r'^(ads?|adv|adserver|click|clk|track|trk|pop|popup|popunder|redir|redirect|banner|push|rtb|dsp)\d*$');
  static final _adQuery = RegExp(r'(^|[?&])(zoneid|zone_id|campaignid|campaign_id|clickid|click_id|subid|sub_id|pubid|pub_id|aff_id|adid|ad_id|bannerid)=', caseSensitive: false);

  /// Whether a main-frame navigation to [target] must be refused.
  /// [pageUrl] is the page the person is on. Refuses known ad hosts always; refuses cross-site
  /// jumps that nobody asked for (no touch in the last seconds) when the target looks like an ad redirector.
  bool shouldBlock(String target, String? pageUrl, {bool mainFrame = true}) {
    final uri = Uri.tryParse(target);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
    if (!AdBlock.siteEnabled(pageUrl)) return false;
    final host = uri.host;
    if (isBlockedAdHost(host)) {
      navBlocked++;
      return true;
    }
    final pageHost = Uri.tryParse(pageUrl ?? '')?.host ?? '';
    if (!mainFrame || pageHost.isEmpty || isSoftProfileHost(pageHost) || _recentAction) return false;
    if (registrableDomain(host) == registrableDomain(pageHost)) return false;
    final suspicious = _adLabel.hasMatch(host.split('.').first) || _adQuery.hasMatch(uri.query.isEmpty ? '' : '?${uri.query}');
    if (suspicious) {
      navBlocked++;
      return true;
    }
    return false;
  }
}
