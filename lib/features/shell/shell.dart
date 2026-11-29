import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../downloads/downloads_provider.dart';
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

  @override
  void initState() {
    super.initState();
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

    final pages = <Widget>[
      HomeScreen(onGoTab: (v) => setState(() => _i = v)),
      const SearchScreen(),
      const DownloadsScreen(),
      const SettingsScreen(),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: PopScope(canPop: _i == 0, onPopInvokedWithResult: (didPop, _) { if(!didPop) setState(()=>_i=0); }, child: Scaffold(
        body: IndexedStack(index: _i, children: pages),
        bottomNavigationBar: _Tabbar(
          index: _i,
          onTap: (v) => setState(() => _i = v),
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
                  Badge(
                    isLabelVisible: i == 2 && badgeOnDownloads > 0,
                    label: Text('$badgeOnDownloads'),
                    child: Icon(
                      i == index ? _items[i].$2 : _items[i].$1,
                      size: 26,
                      color: i == index ? vk.primary : vk.textSecondary,
                    ),
                  ),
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
