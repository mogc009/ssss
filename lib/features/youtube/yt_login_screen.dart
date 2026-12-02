import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../browser/browser_logic.dart';
import '../browser/browser_parts.dart';
import '../browser/gecko/gecko_engine.dart';
import '../browser/gecko/gecko_prefs.dart';
import '../browser/gecko/gecko_view.dart';

/// Google sign-in inside the app, in a Firefox (Gecko) tab. When the sign-in lands on YouTube the
/// session cookies are read from the engine and stored natively (never shown or uploaded anywhere),
/// and the YouTube tab starts showing the person's own feed.
class YtLoginScreen extends StatefulWidget {
  const YtLoginScreen({super.key});
  @override
  State<YtLoginScreen> createState() => _YtLoginScreenState();
}

class _YtLoginScreenState extends State<YtLoginScreen> {
  GeckoTab? _tab;
  StreamSubscription<GeckoEvent>? _sub;
  bool _done = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    GeckoEngine.I.status.addListener(_onStatus);
    _start();
  }

  void _onStatus() {
    if (mounted) setState(() {});
  }

  Future<void> _start({bool retry = false}) async {
    final ok = await GeckoPrefs.boot(retry: retry);
    if (!mounted || !ok) {
      if (mounted) setState(() {});
      return;
    }
    final t = await GeckoEngine.I.createTab(url: kYoutubeLoginUrl);
    if (t == null) return;
    if (!mounted) {
      GeckoEngine.I.closeTab(t);
      return;
    }
    _sub = GeckoEngine.I.eventsOf(t.id).listen(_onEvent);
    setState(() => _tab = t);
  }

  void _onEvent(GeckoEvent e) {
    if (_done || (e.type != 'url' && e.type != 'loading')) return;
    final u = _tab?.url.value ?? '';
    if (isYoutubeSignedInUrl(u)) _finish();
  }

  /// Reads the cookies of YouTube and Google and hands the Cookie header to the native side.
  Future<void> _finish() async {
    if (_done || _checking) return;
    _checking = true;
    try {
      for (var i = 0; i < 4 && mounted && !_done; i++) {
        final yt = await GeckoEngine.I.getAllCookies('youtube.com');
        final google = parseCookieString(await GeckoEngine.I.getCookies('https://www.google.com/'));
        final header = buildCookieHeader([...yt, ...google]);
        if (isSignedInCookieHeader(header)) {
          final r = await const MethodChannel('vidora/engine').invokeMethod<Object?>('ytSaveCookieHeader', {'cookie': header});
          if (r != false && mounted) {
            _done = true;
            Navigator.pop(context, true);
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    } catch (_) {
      // not signed in yet: the next page event tries again
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    GeckoEngine.I.status.removeListener(_onStatus);
    final t = _tab;
    if (t != null) GeckoEngine.I.closeTab(t);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final t = _tab;
    final status = GeckoEngine.I.status.value;
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        PanelHeader(
          title: 'تسجيل الدخول بحساب Google',
          leading: IconButton(icon: Ico(VI.close_rounded, size: 20, color: vk.text), onPressed: () => Navigator.pop(context, false)),
        ),
        if (t != null)
          ValueListenableBuilder<bool>(
            valueListenable: t.loading,
            builder: (_, loading, __) => !loading
                ? const SizedBox(height: 2)
                : ValueListenableBuilder<double>(
                    valueListenable: t.progress,
                    builder: (_, p, __) => LinearProgressIndicator(value: p, minHeight: 2, color: vk.primary, backgroundColor: vk.surfaceAlt),
                  ),
          ),
        Expanded(
          child: t == null
              ? GeckoSplash(status: status, error: GeckoEngine.I.error, onRetry: () => _start(retry: true))
              : GeckoView(key: ValueKey('login-${t.id}'), tabId: t.id),
        ),
      ]),
    );
  }
}
