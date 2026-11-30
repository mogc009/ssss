import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../downloads/downloads_provider.dart';
import '../browser/browser_screen.dart';
import '../downloads/downloads_screen.dart';
import '../home/home_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _i = 0;
  final _visited = <int>{0};
  final _browser = GlobalKey<BrowserScreenState>();

  void _onBrowserRequest() {
    if (browserRequest.value != null && mounted) _go(2);
  }

  void _go(int v) => setState(() {
        _i = v;
        _visited.add(v);
      });

  @override
  void dispose() {
    browserRequest.removeListener(_onBrowserRequest);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    browserRequest.addListener(_onBrowserRequest);
    const MethodChannel("vidora/engine").invokeMethod("migrateVault").catchError((Object _) => null);
    Engine.init().catchError((Object _) {}); // warm up yt-dlp + FFmpeg (and refresh yt-dlp in background)
    Engine.requestNotifications().catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final running = ref.watch(downloadsProvider).where((d) => d.status == DlStatus.running || d.status == DlStatus.queued).length;

    // Home has a blue hero under the status bar -> light icons there.
    final lightIcons = dark || _i == 0;
    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: lightIcons ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: vk.surface,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    );

    // Heavy tabs (web view, settings) are only built the first time they are opened.
    final pages = <Widget>[
      HomeScreen(onGoTab: _go),
      const SearchScreen(),
      _visited.contains(2) ? BrowserScreen(key: _browser) : const SizedBox.shrink(),
      const DownloadsScreen(),
      _visited.contains(4) ? const SettingsScreen() : const SizedBox.shrink(),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: PopScope(canPop: _i == 0, onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_i == 2 && await (_browser.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return;
        if (mounted) setState(() => _i = 0);
      }, child: Scaffold(
        body: IndexedStack(index: _i, children: pages),
        bottomNavigationBar: _Tabbar(
          index: _i,
          onTap: _go,
          badgeOnDownloads: running,
        ),
      )),
    );
  }
}

class _Tabbar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final int badgeOnDownloads;
  const _Tabbar({required this.index, required this.onTap, required this.badgeOnDownloads});

  static const _items = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home_rounded, 'الرئيسية'),
    (Icons.search_rounded, Icons.search_rounded, 'بحث'),
    (Icons.public_outlined, Icons.public_rounded, 'تصفّح'),
    (Icons.download_outlined, Icons.download_rounded, 'التحميلات'),
    (Icons.settings_outlined, Icons.settings_rounded, 'الإعدادات'),
  ];

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: vk.surface,
        border: Border(top: BorderSide(color: vk.separator, width: 0.5)),
      ),
      child: SizedBox(
        height: 58,
        child: Row(children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => onTap(i),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  AnimatedScale(
                    scale: i == index ? 1.15 : 1.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    child: Badge(
                    isLabelVisible: i == 3 && badgeOnDownloads > 0,
                    label: Text('$badgeOnDownloads'),
                    child: Icon(
                      i == index ? _items[i].$2 : _items[i].$1,
                      size: 26,
                      color: i == index ? vk.primary : vk.textSecondary,
                    ),
                  )),
                  const SizedBox(height: 2),
                  Text(
                    _items[i].$3,
                    style: context.tt.labelSmall?.copyWith(
                      color: i == index ? vk.primary : vk.textSecondary,
                      fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
