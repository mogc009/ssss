import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'yt_api.dart';

/// Google sign-in inside the app. When the session cookies appear they are stored natively
/// (never shown or uploaded anywhere) and the YouTube tab starts showing the person's own feed.
class YtLoginScreen extends StatefulWidget {
  const YtLoginScreen({super.key});
  @override
  State<YtLoginScreen> createState() => _YtLoginScreenState();
}

class _YtLoginScreenState extends State<YtLoginScreen> {
  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  late final WebViewController _wc;
  int _progress = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _wc = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_ua)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageFinished: (u) async {
          final host = Uri.tryParse(u)?.host ?? '';
          if (_done || !(host.endsWith('youtube.com') || host.endsWith('google.com'))) return;
          if (await YtApi.saveLogin() && mounted) {
            _done = true;
            Navigator.pop(context, true);
          }
        },
      ))
      ..loadRequest(Uri.parse('https://accounts.google.com/ServiceLogin?service=youtube&hl=ar&continue=https%3A%2F%2Fm.youtube.com%2F%3Fnoapp%3D1'));
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        PanelHeader(
          title: 'تسجيل الدخول بحساب Google',
          leading: IconButton(icon: Ico(VI.close_rounded, size: 20, color: vk.text), onPressed: () => Navigator.pop(context, false)),
        ),
        if (_progress < 100) LinearProgressIndicator(value: _progress / 100, minHeight: 2, color: vk.primary, backgroundColor: vk.surfaceAlt),
        Expanded(child: WebViewWidget(controller: _wc)),
      ]),
    );
  }
}
