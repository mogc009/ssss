import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/browser/browser_screen.dart' show looksLikeMedia;
import '../../features/browser/site_profiles.dart';
import '../engine/links.dart';
import '../player/play.dart';
import '../safety/adult_guard.dart';
import '../theme/vk_tokens.dart';

/// Smart clipboard: when the app comes to the front and the clipboard holds a media link we have not
/// offered yet, a slim banner at the top asks "download?". Adult / gambling links are ignored silently.
class ClipboardOffer extends ChangeNotifier with WidgetsBindingObserver {
  ClipboardOffer._();
  static final ClipboardOffer instance = ClipboardOffer._();

  bool enabled = true;
  bool _inited = false;
  String? _last; // last link already offered or dismissed
  OverlayEntry? _entry;
  Timer? _timer;

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    final p = await SharedPreferences.getInstance();
    enabled = p.getBool('clip_offer') ?? true;
    _last = p.getString('clip_offer_last');
    WidgetsBinding.instance.addObserver(this);
    // the first check waits for the first frame so the overlay exists
    WidgetsBinding.instance.addPostFrameCallback((_) => Future<void>.delayed(const Duration(milliseconds: 900), check));
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    if (!v) _hide();
    (await SharedPreferences.getInstance()).setBool('clip_offer', v);
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Android only lets the focused app read the clipboard: wait for the window to be ready
      Future<void>.delayed(const Duration(milliseconds: 500), check);
    }
  }

  Future<void> check() async {
    if (!enabled) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final link = extractMediaLink(data?.text?.trim());
      if (link == null || link == _last) return;
      if (AdultGuard.isAdultUrl(link)) return; // never offered, never remembered as a suggestion
      if (!looksLikeMedia(link)) return;
      _last = link;
      unawaited(SharedPreferences.getInstance().then((p) => p.setString('clip_offer_last', link)));
      _show(link);
    } catch (_) {}
  }

  void _hide() {
    _timer?.cancel();
    _entry?.remove();
    _entry = null;
  }

  void _show(String link) {
    final overlay = navigatorKey.currentState?.overlay;
    final ctx = navigatorKey.currentContext;
    if (overlay == null || ctx == null) return;
    _hide();
    final host = (Uri.tryParse(link)?.host ?? link).replaceFirst(RegExp(r'^(www|m)\.'), '');
    late final OverlayEntry entry;
    entry = OverlayEntry(builder: (c) {
      final vk = c.vk;
      return Positioned(
        top: MediaQuery.of(c).padding.top + 8,
        left: 12,
        right: 12,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
            decoration: BoxDecoration(
              color: vk.surfaceElevated,
              borderRadius: BorderRadius.circular(Rd.xl),
              border: Border.all(color: vk.separator, width: 0.5),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 4))],
            ),
            child: Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('لقينا رابط منسوخ', style: c.tt.labelLarge),
                  Text(host, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                ]),
              ),
              TextButton(onPressed: _hide, child: Text('تجاهل', style: TextStyle(color: vk.textSecondary))),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 16)),
                onPressed: () {
                  _hide();
                  final cx = navigatorKey.currentContext;
                  if (cx != null) openMediaLink(cx, link);
                },
                child: const Text('تحميل'),
              ),
            ]),
          ),
        ),
      );
    });
    _entry = entry;
    overlay.insert(entry);
    _timer = Timer(const Duration(seconds: 12), _hide);
  }
}
