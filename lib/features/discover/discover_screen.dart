import 'package:flutter/material.dart';
import '../browser/site_profiles.dart';
import '../../core/widgets/effects.dart';
import '../browser/browser_host.dart';
import '../browser/browser_screen.dart';
import '../search/search_screen.dart' show searchRequest;
import '../youtube/yt_feed_screen.dart';

/// Discover = ONE screen: the app's own YouTube feed with a search box that also opens sites. The in-app browser slides over it
/// (kept alive once opened, so closing and reopening a page is instant).
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});
  @override
  State<DiscoverScreen> createState() => DiscoverScreenState();
}

class DiscoverScreenState extends State<DiscoverScreen> {
  bool _browserBuilt = false;
  bool _browserOpen = false;
  final _browser = GlobalKey<BrowserHostState>();

  @override
  void initState() {
    super.initState();
    browserRequest.addListener(_onRequest);
    searchRequest.addListener(_closeBrowserForSearch);
    nativeYoutubeTick.addListener(_closeBrowser);
  }

  void _closeBrowserForSearch() {
    if (searchRequest.value != null) _closeBrowser();
  }

  @override
  void dispose() {
    browserRequest.removeListener(_onRequest);
    searchRequest.removeListener(_closeBrowserForSearch);
    nativeYoutubeTick.removeListener(_closeBrowser);
    super.dispose();
  }

  // Runs before the browser itself consumes the request, so it exists by the time it is needed.
  void _onRequest() {
    if (browserRequest.value == null || !mounted) return;
    chromeHidden.value = false;
    setState(() {
      _browserBuilt = true;
      _browserOpen = true;
    });
  }

  void _closeBrowser() {
    chromeHidden.value = false;
    if (mounted) setState(() => _browserOpen = false);
  }

  /// Back inside the page first; then close the browser; then let the shell handle it.
  Future<bool> goBackIfPossible() async {
    if (!_browserOpen) return false;
    if (await (_browser.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return true;
    _closeBrowser();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      const Positioned.fill(child: YtFeedScreen()),
      if (_browserBuilt)
        Positioned.fill(
          child: Offstage(
            offstage: !_browserOpen,
            child: TickerMode(
              enabled: _browserOpen,
              child: BrowserHost(key: _browser, onClose: _closeBrowser),
            ),
          ),
        ),
    ]);
  }
}
