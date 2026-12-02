import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/diagnostics/logger.dart';
import 'core/intake/clipboard_offer.dart';
import 'core/player/play.dart';
import 'core/settings/settings_provider.dart';
import 'core/safety/adult_warning.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/effects.dart';
import 'features/security/app_lock.dart';
import 'features/security/app_lock_gate.dart';
import 'features/shell/shell.dart';
import 'features/subscriptions/auto_start.dart';
import 'features/update/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Thumbnails are decoded at display size, so a smaller cache is plenty and keeps memory low.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 60 << 20;
  DiagLog.install();
  installAdultGuard();
  await AppLock.instance.init(); // before the first frame, so a locked app never flashes its pages
  final container = ProviderContainer();
  await container.read(settingsProvider.notifier).ready;
  runApp(UncontrolledProviderScope(container: container, child: const VidoraApp()));
  unawaited(ClipboardOffer.instance.init());
  unawaited(UpdateService.maybeAutoCheck());
  unawaited(autoDownloadOnStart(container));
}

class VidoraApp extends ConsumerWidget {
  const VidoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final palette = ref.watch(settingsProvider.select((s) => s.palette));
    return MaterialApp(
      title: 'ibetoo',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scrollBehavior: const SmoothScrollBehavior(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(Brightness.light, palette),
      darkTheme: buildTheme(Brightness.dark, palette),
      themeMode: mode,
      builder: (context, child) => AppLockGate(child: child ?? const SizedBox.shrink()),
      home: const Shell(),
    );
  }
}
