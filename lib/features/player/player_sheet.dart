import 'package:flutter/material.dart';
import '../../core/theme/vk_tokens.dart';

/// One look for the music player's bottom sheets: handle, title, scrollable body.
Future<void> showPlayerSheet(BuildContext context, {required String title, Widget? trailing, required WidgetBuilder body, double maxHeight = 0.82}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      final vk = ctx.vk;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * maxHeight),
        child: Container(
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.only(top: Sp.md, bottom: MediaQuery.of(ctx).viewPadding.bottom + Sp.md),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.md),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
              child: Row(children: [
                Expanded(child: Text(title, style: ctx.tt.titleMedium)),
                if (trailing != null) trailing,
              ]),
            ),
            const SizedBox(height: Sp.sm),
            Flexible(child: body(ctx)),
          ]),
        ),
      );
    },
  );
}
