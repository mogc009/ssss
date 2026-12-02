import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/effects.dart';
import '../../core/widgets/brand_icons.dart';
import 'browser_screen.dart';

class _Tab {
  final int id;
  final GlobalKey<BrowserScreenState> key = GlobalKey<BrowserScreenState>();
  final String? initial;
  final bool isPrivate;
  String title = '';
  String? url;
  _Tab(this.id, this.initial, {this.isPrivate = false}) : url = initial;
}

/// Several browser tabs: every tab keeps its own page alive, so switching is instant.
class BrowserHost extends StatefulWidget {
  final VoidCallback? onClose;
  const BrowserHost({super.key, this.onClose});
  @override
  State<BrowserHost> createState() => BrowserHostState();
}

class BrowserHostState extends State<BrowserHost> {
  static const _maxTabs = 8;
  final _tabs = <_Tab>[];
  int _active = 0;
  int _seq = 0;
  bool _switcher = false;

  @override
  void initState() {
    super.initState();
    _tabs.add(_Tab(_seq++, null));
    browserRequest.addListener(_onRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void dispose() {
    browserRequest.removeListener(_onRequest);
    super.dispose();
  }

  void _onRequest() {
    final r = browserRequest.value;
    if (r == null || !mounted) return;
    browserRequest.value = null;
    final current = _tabs[_active];
    if (!_switcher && (current.key.currentState?.atHome ?? true)) {
      current.key.currentState?.openUrl(r.url);
      if (current.key.currentState == null) {
        // The tab is not mounted yet: it will open the address as soon as it is.
        setState(() => _tabs[_active] = _Tab(current.id, r.url, isPrivate: current.isPrivate));
      }
    } else {
      _newTab(r.url);
    }
  }

  void _newTab([String? url, bool isPrivate = false]) {
    if (_tabs.length >= _maxTabs) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وصلت للحد الأقصى من التبويبات. اقفل واحد الأول')));
      return;
    }
    chromeHidden.value = false;
    setState(() {
      _tabs.add(_Tab(_seq++, url, isPrivate: isPrivate));
      _active = _tabs.length - 1;
      _switcher = false;
    });
  }

  void _close(int i) {
    if (_tabs.length == 1) {
      _tabs[0].key.currentState?.goToStart();
      setState(() {
        _tabs[0].title = '';
        _tabs[0].url = null;
      });
      return;
    }
    setState(() {
      _tabs.removeAt(i);
      if (_active > i || _active >= _tabs.length) _active = (_active - 1).clamp(0, _tabs.length - 1);
    });
  }

  void _select(int i) {
    chromeHidden.value = false;
    setState(() {
      _active = i;
      _switcher = false;
    });
  }

  /// Back inside the page, then close the tab switcher, then the extra tab, then the browser.
  Future<bool> goBackIfPossible() async {
    if (_switcher) {
      setState(() => _switcher = false);
      return true;
    }
    if (await (_tabs[_active].key.currentState?.goBackIfPossible() ?? Future<bool>.value(false))) return true;
    if (_tabs.length > 1) {
      _close(_active);
      return true;
    }
    return false;
  }

  Widget _tabView(_Tab tab, bool current) {
    return Positioned.fill(
      key: ValueKey('tab-${tab.id}'),
      child: Offstage(
        offstage: !current || _switcher,
        child: TickerMode(
          enabled: current && !_switcher,
          child: BrowserScreen(
            key: tab.key,
            active: current && !_switcher,
            initialUrl: tab.initial,
            isPrivate: tab.isPrivate,
            tabCount: _tabs.length,
            onClose: widget.onClose,
            onTabs: () {
              FocusScope.of(context).unfocus();
              setState(() => _switcher = true);
            },
            onNewTab: (u, {bool isPrivate = false}) => _newTab(u, isPrivate),
            onInfo: (title, url) {
              final changed = tab.title != title || tab.url != url;
              tab.title = title;
              tab.url = url;
              if (changed && _switcher && mounted) setState(() {});
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      for (var i = 0; i < _tabs.length; i++) _tabView(_tabs[i], i == _active),
      if (_switcher) Positioned.fill(child: _switcherView(context)),
    ]);
  }

  String _siteFor(String? url) {
    final host = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    for (final s in kSites) {
      if (host.contains(s.id)) return s.id;
    }
    return '';
  }

  Widget _switcherView(BuildContext context) {
    final vk = context.vk;
    return Material(
      color: vk.bg,
      child: Column(children: [
        Container(
          color: vk.surface,
          padding: EdgeInsets.fromLTRB(Sp.sm, MediaQuery.of(context).padding.top + Sp.sm, Sp.sm, Sp.sm),
          child: Row(children: [
            IconButton(icon: const Ico(VI.arrow_back_rounded, size: 20), onPressed: () => setState(() => _switcher = false)),
            Expanded(child: Text('التبويبات (${_tabs.length})', style: context.tt.titleMedium)),
            if (_tabs.length > 1)
              TextButton(
                onPressed: () => setState(() {
                  final keep = _tabs[_active];
                  _tabs
                    ..clear()
                    ..add(keep);
                  _active = 0;
                }),
                child: const Text('إغلاق الباقي'),
              ),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(Sp.md),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.05),
            itemCount: _tabs.length,
            itemBuilder: (_, i) {
              final t = _tabs[i];
              final on = i == _active;
              final host = Uri.tryParse(t.url ?? '')?.host.replaceFirst(RegExp(r'^(www|m)\.'), '') ?? '';
              final site = _siteFor(t.url);
              return GestureDetector(
                onTap: () => _select(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.all(Sp.md),
                  decoration: BoxDecoration(
                    color: t.isPrivate ? vk.primaryTint : vk.surface,
                    borderRadius: BorderRadius.circular(Rd.dialog),
                    border: Border.all(color: on ? vk.primary : vk.separator, width: on ? 2 : 1),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (t.isPrivate)
                        Ico(VI.lock_outline_rounded, color: vk.accent)
                      else if (site.isNotEmpty)
                        SiteLogo(site, size: 28)
                      else
                        Ico(t.url == null ? VI.home_rounded : VI.public_rounded, color: vk.accent),
                      const Spacer(),
                      InkResponse(
                        onTap: () => _close(i),
                        radius: 18,
                        child: Padding(padding: const EdgeInsets.all(4), child: Ico(VI.close_rounded, size: 18, color: vk.textSecondary)),
                      ),
                    ]),
                    const Spacer(),
                    Text(t.url == null ? (t.isPrivate ? 'تبويب خفي' : 'صفحة البداية') : (t.title.isEmpty ? host : t.title),
                        maxLines: 3, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                    const SizedBox(height: 4),
                    Text(t.url == null ? 'ابحث أو اختار موقع' : host,
                        maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: context.tt.bodySmall),
                  ]),
                ),
              );
            },
          ),
        ),
        Container(
          color: vk.surface,
          padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md + MediaQuery.of(context).viewPadding.bottom),
          child: Row(children: [
            Expanded(child: VkButton(label: 'تبويب خفي', icon: VI.lock_outline_rounded, mode: VkButtonMode.secondary, onPressed: () => _newTab(null, true))),
            const SizedBox(width: Sp.sm),
            Expanded(child: VkButton(label: 'تبويب جديد', icon: VI.add_rounded, onPressed: _newTab)),
          ]),
        ),
      ]),
    );
  }
}
