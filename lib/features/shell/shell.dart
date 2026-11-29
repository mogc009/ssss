import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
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
    Engine.init().catchError((_) {}); // warm up yt-dlp + FFmpeg in the background
  }

  @override
  Widget build(BuildContext context) {
    final running = ref.watch(downloadsProvider).where((d) => d.status == DlStatus.running).length;
    final pages = <Widget>[
      HomeScreen(onOpenDownloads: () => setState(() => _i = 2)),
      const SearchScreen(),
      const DownloadsScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _i, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _i,
        onDestinationSelected: (v) => setState(() => _i = v),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          const NavigationDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: 'بحث'),
          NavigationDestination(
            icon: Badge(isLabelVisible: running > 0, label: Text('$running'), child: const Icon(Icons.download_outlined)),
            selectedIcon: Badge(isLabelVisible: running > 0, label: Text('$running'), child: const Icon(Icons.download_rounded)),
            label: 'التحميلات',
          ),
          const NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'الإعدادات'),
        ],
      ),
    );
  }
}
