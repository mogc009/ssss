import 'package:flutter/material.dart';
import 'app_lock.dart';
import 'lock_screen.dart';

/// Wraps the whole app (above every page and sheet): while locked, nothing underneath can be touched or read.
class AppLockGate extends StatelessWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final lock = AppLock.instance;
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) {
        final locked = lock.locked;
        return Stack(fit: StackFit.expand, children: [
          ExcludeSemantics(excluding: locked, child: IgnorePointer(ignoring: locked, child: child)),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: locked ? const LockScreen(key: ValueKey('lock')) : const SizedBox.shrink(key: ValueKey('open')),
          ),
        ]);
      },
    );
  }
}
