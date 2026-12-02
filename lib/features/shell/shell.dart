import '../../core/icons/vk_icons.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/icon_sizes.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
import '../browser/browser_screen.dart';
import '../browser/site_profiles.dart';
import '../discover/discover_screen.dart';
import '../downloads/downloads_provider.dart';
import '../downloads/downloads_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../profile/profile_screen.dart';
import '../update/update_service.dart';
import '../update/update_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Five tabs: Home, Discover (search + browser), Downloads, Library, Profile.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _i = 0;
  // While the app is in the background (or just returned) the bar must not move: web pages report
  // scroll state and the system reports transient insets in that moment, which made the bar jump.
  bool _frozen = false;
  double _inset = 0;
  Timer? _thaw;
  final _visited = <int>{0, 1};
  final _discover = GlobalKey<DiscoverScreenState>();
  late final AnimationController _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  void _onBrowserRequest() {
    if (browserRequest.value != null && mounted) _go(1);
  }

  void _onTabRequest() {
    final v = tabRequest.value;
    if (v == null || !mounted) return;
    tabRequest.value = null;
    _go(v);
  }

  void _go(int v) {
    chromeHidden.value = false;
    if (v == _i) return;
    setState(() {
      _i = v;
      _visited.add(v);
    });
    _fade.forward(from: 0);
    SharedPreferences.getInstance().then((p) => p.setInt('last_tab', v)).catchError((Object _) => true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      chromeHidden.value = false;
      _thaw?.cancel();
      _thaw = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _frozen = false);
      });
    } else {
      _thaw?.cancel();
      if (!_frozen) setState(() => _frozen = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _thaw?.cancel();
    browserRequest.removeListener(_onBrowserRequest);
    tabRequest.removeListener(_onTabRequest);
    UpdateService.available.removeListener(_promptUpdate);
    _fade.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    browserRequest.addListener(_onBrowserRequest);
    tabRequest.addListener(_onTabRequest);
    UpdateService.available.addListener(_promptUpdate);
    // Back where the person was (after the system closed the app, or an update): the last tab opens again.
    SharedPreferences.getInstance().then((p) {
      final t = p.getInt('last_tab') ?? 0;
      if (mounted && t > 0 && t < 5 && _i == 0) _go(t);
    }).catchError((Object _) => null);
    Future<void>.delayed(const Duration(seconds: 5), _promptUpdate);
    // Heavy start-up work waits until the opening animation has finished, so it plays smoothly.
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      const MethodChannel("vidora/engine").invokeMethod("migrateVault").catchError((Object _) => null);
      Engine.init().catchError((Object _) {}); // warm up yt-dlp + FFmpeg (and refresh yt-dlp in background)
      Engine.requestNotifications().catchError((Object _) {});
    });
  }

  /// A new release pops up once per version (the account badge and the system notification stay until installed).
  Future<void> _promptUpdate() async {
    final info = UpdateService.available.value;
    if (info == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt('update_prompted') ?? 0) >= info.code) return;
    await prefs.setInt('update_prompted', info.code);
    if (!mounted) return;
    await showUpdateSheet(context, info);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final running = ref.watch(activeDownloadsProvider);
    final rawInset = MediaQuery.viewPaddingOf(context).bottom;
    if (!_frozen || _inset == 0) _inset = rawInset;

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
                hidden: hidden && _i == 1 && !_frozen,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const MiniPlayer(),
                  _Tabbar(index: _i, onTap: _go, badgeOnDownloads: running),
                ]),
              ),
              // The system navigation area keeps its colour even when the tabs are hidden.
              Container(height: _inset, color: vk.surface),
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
    const n = 5;
    return Container(
      decoration: BoxDecoration(
        color: vk.surface,
        border: Border(top: BorderSide(color: vk.separator, width: 0.5)),
      ),
      child: SizedBox(
        height: 52,
        child: Stack(children: [
          // One pill, centered exactly on the active icon; it glides between tabs.
          Positioned.fill(
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional(-1 + 2 * index / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                child: Center(
                  child: Container(
                    width: 46,
                    height: 32,
                    decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: _items[i].$2,
                  child: Tooltip(
                    message: _items[i].$2,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: Center(
                        child: SizedBox(
                          width: 46,
                          height: 32,
                          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                            TweenAnimationBuilder<Color?>(
                              tween: ColorTween(end: i == index ? vk.accent : vk.textTertiary),
                              duration: const Duration(milliseconds: 180),
                              builder: (_, c, __) => Ico(_items[i].$1, size: IconSz.nav, color: c),
                            ),
                            if (i == 2 && badgeOnDownloads > 0)
                              PositionedDirectional(
                                top: -2,
                                end: 0,
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(color: vk.primary, borderRadius: BorderRadius.circular(8), border: Border.all(color: vk.surface, width: 1.5)),
                                  alignment: Alignment.center,
                                  child: Text('$badgeOnDownloads', style: TextStyle(color: vk.onPrimary, fontSize: 9.5, fontWeight: FontWeight.w800, height: 1.1)),
                                ),
                              ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}
