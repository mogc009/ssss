import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../browser/browser_screen.dart';
import '../discover/discover_screen.dart';
import '../downloads/downloads_provider.dart';
import '../downloads/downloads_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../profile/profile_screen.dart';

/// Five tabs: Home, Discover (search + browser), Downloads, Library, Profile.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _i = 0;
  final _visited = <int>{0, 1};
  final _discover = GlobalKey<DiscoverScreenState>();

  void _onBrowserRequest() {
    if (browserRequest.value != null && mounted) _go(1);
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

    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: vk.surface,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    );

    // Tabs other than Home/Discover are only built the first time they are opened.
    final pages = <Widget>[
      HomeScreen(onGoTab: _go),
      DiscoverScreen(key: _discover),
      const DownloadsScreen(),
      _visited.contains(3) ? const LibraryScreen() : const SizedBox.shrink(),
      _visited.contains(4) ? const ProfileScreen() : const SizedBox.shrink(),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: PopScope(
        canPop: _i == 0,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_i == 1 && await (_discover.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return;
          if (mounted) setState(() => _i = 0);
        },
        child: Scaffold(
          body: IndexedStack(index: _i, children: pages),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            const MiniPlayer(),
            _Tabbar(index: _i, onTap: _go, badgeOnDownloads: running),
          ]),
        ),
      ),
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
    (Icons.explore_outlined, Icons.explore_rounded, 'اكتشف'),
    (Icons.download_outlined, Icons.download_rounded, 'التحميلات'),
    (Icons.video_library_outlined, Icons.video_library_rounded, 'المكتبة'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'حسابي'),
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
        height: 64,
        child: Row(children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                label: _items[i].$3,
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    AnimatedContainer(
                      duration: Mo.toggle,
                      curve: Curves.easeOut,
                      width: i == index ? 56 : 40,
                      height: 30,
                      decoration: BoxDecoration(
                        color: i == index ? vk.primaryTint : Colors.transparent,
                        borderRadius: BorderRadius.circular(Rd.pill),
                      ),
                      alignment: Alignment.center,
                      child: Badge(
                        isLabelVisible: i == 2 && badgeOnDownloads > 0,
                        label: Text('$badgeOnDownloads'),
                        child: Icon(
                          i == index ? _items[i].$2 : _items[i].$1,
                          size: 23,
                          color: i == index ? vk.accent : vk.textTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _items[i].$3,
                      style: context.tt.labelSmall?.copyWith(
                        color: i == index ? vk.accent : vk.textTertiary,
                        fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
