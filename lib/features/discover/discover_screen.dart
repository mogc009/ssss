import 'package:flutter/material.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../browser/browser_screen.dart';
import '../search/search_screen.dart';

/// Discover = search + in-app browser in one tab (the browser is only built the first time it is opened).
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});
  @override
  State<DiscoverScreen> createState() => DiscoverScreenState();
}

class DiscoverScreenState extends State<DiscoverScreen> {
  int _tab = 0;
  bool _browserBuilt = false;
  final _browser = GlobalKey<BrowserScreenState>();

  @override
  void initState() {
    super.initState();
    browserRequest.addListener(_onRequest);
  }

  @override
  void dispose() {
    browserRequest.removeListener(_onRequest);
    super.dispose();
  }

  // Runs before the browser itself consumes the request, so it exists by the time it is needed.
  void _onRequest() {
    if (browserRequest.value == null || !mounted) return;
    setState(() {
      _tab = 1;
      _browserBuilt = true;
    });
  }

  void _select(int i) => setState(() {
        _tab = i;
        if (i == 1) _browserBuilt = true;
      });

  /// Back inside the browser first; from the browser's home return to search; then let the shell handle it.
  Future<bool> goBackIfPossible() async {
    if (_tab != 1) return false;
    if (await (_browser.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return true;
    setState(() => _tab = 0);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Column(children: [
      Container(
        color: vk.surface,
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
        child: VkTabs(labels: const ['بحث', 'تصفّح'], index: _tab, onChanged: _select),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: IndexedStack(index: _tab, children: [
            const SearchScreen(),
            _browserBuilt ? BrowserScreen(key: _browser) : const SizedBox.shrink(),
          ]),
        ),
      ),
    ]);
  }
}
