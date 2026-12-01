import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/theme/vk_tokens.dart';
import '../formats/format_sheet.dart';

class SiteShortcut {
  final String name, url;
  final IconData icon;
  final Color color;
  const SiteShortcut(this.name, this.url, this.icon, this.color);
}

const kSites = <SiteShortcut>[
  SiteShortcut('YouTube', 'https://m.youtube.com/', Icons.smart_display_rounded, Color(0xFFFF0000)),
  SiteShortcut('Facebook', 'https://m.facebook.com/', Icons.facebook, Color(0xFF1877F2)),
  SiteShortcut('Instagram', 'https://www.instagram.com/', Icons.camera_alt_rounded, Color(0xFFE1306C)),
  SiteShortcut('TikTok', 'https://www.tiktok.com/', Icons.music_note_rounded, Color(0xFF111111)),
  SiteShortcut('X', 'https://x.com/', Icons.close_rounded, Color(0xFF14171A)),
  SiteShortcut('SoundCloud', 'https://m.soundcloud.com/', Icons.graphic_eq_rounded, Color(0xFFFF5500)),
  SiteShortcut('Vimeo', 'https://vimeo.com/', Icons.play_circle_fill_rounded, Color(0xFF1AB7EA)),
  SiteShortcut('Dailymotion', 'https://www.dailymotion.com/', Icons.ondemand_video_rounded, Color(0xFF0066DC)),
  SiteShortcut('Twitch', 'https://m.twitch.tv/', Icons.videogame_asset_rounded, Color(0xFF9146FF)),
  SiteShortcut('Reddit', 'https://www.reddit.com/', Icons.forum_rounded, Color(0xFFFF4500)),
];

class BrowserRequest {
  final String url;
  BrowserRequest(this.url);
}

/// Anyone can ask the browser tab to open a URL (the shell switches tabs and the browser loads it).
final ValueNotifier<BrowserRequest?> browserRequest = ValueNotifier<BrowserRequest?>(null);
void openInBrowser(String url) => browserRequest.value = BrowserRequest(url);

bool looksLikeMedia(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  final h = uri.host.toLowerCase();
  final p = uri.path.toLowerCase();
  if (h.contains('youtube.com') || h == 'youtu.be') {
    return h == 'youtu.be' || p.startsWith('/watch') || p.startsWith('/shorts') || p.startsWith('/live');
  }
  if (h.contains('facebook.com') || h == 'fb.watch') {
    return h == 'fb.watch' || p.contains('/videos') || p.contains('/watch') || p.contains('/reel');
  }
  if (h.contains('instagram.com')) return p.startsWith('/p/') || p.startsWith('/reel') || p.startsWith('/tv/');
  if (h.contains('tiktok.com')) return p.contains('/video/') || h.startsWith('vm.');
  if (h.contains('twitter.com') || h == 'x.com' || h.endsWith('.x.com')) return p.contains('/status/');
  if (h.contains('soundcloud.com')) return p.split('/').where((s) => s.isNotEmpty).length >= 2;
  if (h.contains('vimeo.com')) return RegExp(r'^/\d+').hasMatch(p);
  if (h.contains('dailymotion.com')) return p.startsWith('/video');
  return false;
}

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key});
  @override
  State<BrowserScreen> createState() => BrowserScreenState();
}

class BrowserScreenState extends State<BrowserScreen> {
  static const _ua =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  late final WebViewController _wc;
  final _addr = TextEditingController();
  final _focus = FocusNode();
  String? _url; // null = browser home
  int _progress = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _wc = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(_ua)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (u) {
          if (mounted) setState(() => _loading = true);
          _onUrl(u);
        },
        onPageFinished: (u) {
          if (mounted) setState(() => _loading = false);
          _onUrl(u);
        },
        onUrlChange: (c) {
          final u = c.url;
          if (u != null) _onUrl(u);
        },
        onNavigationRequest: (r) {
          final uri = Uri.tryParse(r.url);
          if (uri == null) return NavigationDecision.prevent;
          if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'about') return NavigationDecision.navigate;
          return NavigationDecision.prevent; // intent:, vnd.youtube:, market: ...
        },
      ));
    browserRequest.addListener(_onRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void dispose() {
    browserRequest.removeListener(_onRequest);
    _addr.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onRequest() {
    final r = browserRequest.value;
    if (r == null) return;
    browserRequest.value = null;
    if (mounted) _open(r.url);
  }

  void _onUrl(String u) {
    if (!mounted || u == 'about:blank' || u.isEmpty) return;
    if (_url != u) {
      setState(() {
        _url = u;
        if (!_focus.hasFocus) _addr.text = u;
      });
    }
  }

  void _open(String input) {
    final t = input.trim();
    if (t.isEmpty) return;
    Uri? uri;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(t)) {
      uri = Uri.tryParse(t);
    } else if (!t.contains(' ') && t.contains('.')) {
      uri = Uri.tryParse('https://$t');
    }
    final target = uri ?? Uri.https('www.google.com', '/search', {'q': t});
    FocusScope.of(context).unfocus();
    setState(() {
      _url = target.toString();
      _addr.text = _url!;
      _progress = 0;
    });
    _wc.loadRequest(target);
  }

  /// Back inside the page first; at the first page return to the browser home.
  Future<bool> goBackIfPossible() async {
    if (_url == null) return false;
    if (await _wc.canGoBack()) {
      await _wc.goBack();
      return true;
    }
    if (mounted) {
      setState(() {
        _url = null;
        _addr.clear();
      });
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top; // 0 when hosted inside Discover
    final media = _url != null && looksLikeMedia(_url!);
    return Column(children: [
      Container(
        padding: EdgeInsets.fromLTRB(Sp.sm, top + Sp.sm, Sp.sm, Sp.sm),
        decoration: BoxDecoration(color: vk.surface, border: Border(bottom: BorderSide(color: vk.separator, width: 0.5))),
        child: Row(children: [
          IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _url == null ? null : goBackIfPossible,
          ),
          Expanded(
            child: TextField(
              controller: _addr,
              focusNode: _focus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: _open,
              textDirection: TextDirection.ltr,
              style: context.tt.bodyMedium,
              onTap: () => _addr.selection = TextSelection(baseOffset: 0, extentOffset: _addr.text.length),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'ابحث أو اكتب عنوان موقع',
                hintTextDirection: TextDirection.rtl,
                hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textSecondary),
                prefixIcon: Icon(Icons.public_rounded, size: 20, color: vk.textSecondary),
                filled: true,
                fillColor: vk.surfaceAlt,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
              ),
            ),
          ),
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _url == null ? null : () => _wc.reload(),
          ),
        ]),
      ),
      if (_url != null && _loading) LinearProgressIndicator(value: _progress <= 0 ? null : _progress / 100, minHeight: 2),
      Expanded(
        child: _url == null
            ? _home(vk)
            : Stack(children: [
                WebViewWidget(controller: _wc),
                PositionedDirectional(
                  end: Sp.lg,
                  bottom: Sp.lg,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: media
                        ? FloatingActionButton.small(
                            key: const ValueKey('dl-on'),
                            heroTag: 'browser_download',
                            elevation: 2,
                            tooltip: 'تحميل',
                            backgroundColor: vk.primary,
                            foregroundColor: vk.onPrimary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.xl)),
                            onPressed: () => showFormatSheet(context, _url!),
                            child: const Icon(Icons.arrow_downward_rounded),
                          )
                        : const SizedBox.shrink(key: ValueKey('dl-off')),
                  ),
                ),
              ]),
      ),
    ]);
  }

  Widget _home(VkTokens vk) {
    return ListView(padding: const EdgeInsets.all(Sp.lg), children: [
      Text('تصفّح وحمّل من أي موقع', style: context.tt.titleLarge),
      const SizedBox(height: 4),
      Text('افتح أي موقع من هنا، وبمجرد ما توصل لفيديو أو أغنية اضغط زر «تحميل» وهتختار الجودة.', style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
      const SizedBox(height: Sp.xl),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: kSites.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: Sp.lg, crossAxisSpacing: Sp.sm, childAspectRatio: 0.85),
        itemBuilder: (_, i) {
          final s = kSites[i];
          return InkWell(
            borderRadius: BorderRadius.circular(Rd.xl),
            onTap: () => _open(s.url),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: s.color.withAlpha(34), shape: BoxShape.circle),
                child: Icon(s.icon, color: s.color, size: 28),
              ),
              const SizedBox(height: 6),
              Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall),
            ]),
          );
        },
      ),
    ]);
  }
}
