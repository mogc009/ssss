import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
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

class _ShellState extends ConsumerState<Shell> with SingleTickerProviderStateMixin {
  int _i = 0;
  final _visited = <int>{0, 1};
  final _discover = GlobalKey<DiscoverScreenState>();
  late final AnimationController _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  void _onBrowserRequest() {
    if (browserRequest.value != null && mounted) _go(1);
  }

  void _go(int v) {
    chromeHidden.value = false;
    if (v == _i) return;
    setState(() {
      _i = v;
      _visited.add(v);
    });
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    browserRequest.removeListener(_onBrowserRequest);
    _fade.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    browserRequest.addListener(_onBrowserRequest);
    // Heavy start-up work waits until the opening animation has finished, so it plays smoothly.
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      const MethodChannel("vidora/engine").invokeMethod("migrateVault").catchError((Object _) => null);
      Engine.init().catchError((Object _) {}); // warm up yt-dlp + FFmpeg (and refresh yt-dlp in background)
      Engine.requestNotifications().catchError((Object _) {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final running = ref.watch(activeDownloadsProvider);

    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: vk.surface,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    );

    // Tabs are only built the first time they are opened.
    Widget lazy(int index, Widget page) => _visited.contains(index) ? page : const SizedBox.shrink();
    final pages = <Widget>[
      HomeScreen(onGoTab: _go),
      lazy(1, DiscoverScreen(key: _discover)),
      lazy(2, const DownloadsScreen()),
      lazy(3, const LibraryScreen()),
      lazy(4, const ProfileScreen()),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: PopScope(
        canPop: _i == 0,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_i == 1 && await (_discover.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return;
          if (mounted) _go(0);
        },
        child: Scaffold(
          body: FadeTransition(
            opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
            child: IndexedStack(index: _i, children: [
              for (var k = 0; k < pages.length; k++) TickerMode(enabled: k == _i, child: pages[k]),
            ]),
          ),
          bottomNavigationBar: ValueListenableBuilder<bool>(
            valueListenable: chromeHidden,
            builder: (context, hidden, _) => Column(mainAxisSize: MainAxisSize.min, children: [
              Collapsible(
                hidden: hidden && _i == 1,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const MiniPlayer(),
                  _Tabbar(index: _i, onTap: _go, badgeOnDownloads: running),
                ]),
              ),
              // The system navigation area keeps its colour even when the tabs are hidden.
              Container(height: MediaQuery.of(context).padding.bottom, color: vk.surface),
            ]),
          ),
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

  static const _items = <(VIcon, String)>[
    (VI.home_rounded, 'الرئيسية'),
    (VI.explore_rounded, 'اكتشف'),
    (VI.download_rounded, 'التحميلات'),
    (VI.video_library_rounded, 'المكتبة'),
    (VI.person_rounded, 'حسابي'),
  ];

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      decoration: BoxDecoration(
        color: vk.surface,
        border: Border(top: BorderSide(color: vk.separator, width: 0.5)),
      ),
      child: SizedBox(
        height: 62,
        child: Row(children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                label: _items[i].$2,
                child: InkResponse(
                  onTap: () => onTap(i),
                  radius: 34,
                  highlightShape: BoxShape.circle,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    AnimatedContainer(
                      duration: Mo.toggle,
                      curve: Curves.easeOutCubic,
                      width: i == index ? 52 : 34,
                      height: 30,
                      decoration: BoxDecoration(
                        color: i == index ? vk.primaryTint : Colors.transparent,
                        borderRadius: BorderRadius.circular(Rd.pill),
                      ),
                      alignment: Alignment.center,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Ico(_items[i].$1, size: 22, soft: i == index, color: i == index ? vk.accent : vk.textTertiary),
                        if (i == 2 && badgeOnDownloads > 0)
                          PositionedDirectional(
                            top: -5,
                            end: -9,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(color: vk.primary, borderRadius: BorderRadius.circular(8), border: Border.all(color: vk.surface, width: 1.5)),
                              alignment: Alignment.center,
                              child: Text('$badgeOnDownloads', style: TextStyle(color: vk.onPrimary, fontSize: 9.5, fontWeight: FontWeight.w800, height: 1.1)),
                            ),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _items[i].$2,
                      style: context.tt.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: i == index ? vk.accent : vk.textTertiary,
                        fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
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
