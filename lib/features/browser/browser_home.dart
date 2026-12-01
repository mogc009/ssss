import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/effects.dart';
import 'browser_store.dart';

/// Start page of the in-app browser: favourite sites, bookmarks and recent pages.
class BrowserHome extends StatelessWidget {
  final BrowserStore store;
  final List<Widget> sites;
  final ValueChanged<String> onOpen;
  final VoidCallback onClearHistory;
  const BrowserHome({super.key, required this.store, required this.sites, required this.onOpen, required this.onClearHistory});

  Widget _entry(BuildContext context, WebEntry e, VIcon icon) => ListTile(
        dense: true,
        leading: Ico(icon, color: context.vk.textSecondary),
        title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(e.host, maxLines: 1, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
        onTap: () => onOpen(e.url),
      );

  Widget _heading(BuildContext context, String text, [Widget? action]) => Padding(
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.sm, Sp.sm),
        child: Row(children: [Expanded(child: Text(text, style: context.tt.titleMedium)), if (action != null) action]),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.only(bottom: Sp.xl), children: [
      _heading(context, 'المواقع'),
      FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.md),
          child: GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate:
                const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, mainAxisSpacing: Sp.lg, crossAxisSpacing: Sp.xs, mainAxisExtent: 86),
            children: sites,
          ),
        ),
      ),
      if (store.bookmarks.isNotEmpty) ...[
        _heading(context, 'المحفوظات'),
        for (final e in store.bookmarks.take(20)) _entry(context, e, VI.bookmark_rounded),
      ],
      if (store.history.isNotEmpty) ...[
        _heading(context, 'زرتها مؤخرًا', TextButton(onPressed: onClearHistory, child: const Text('مسح'))),
        for (final e in store.history.take(25)) _entry(context, e, VI.history_rounded),
      ],
    ]);
  }
}
