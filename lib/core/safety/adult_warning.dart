import 'package:flutter/material.dart';
import '../icons/vk_icons.dart';
import '../player/play.dart';
import '../theme/vk_tokens.dart';
import '../widgets/components.dart';
import 'adult_guard.dart';

/// Connects the guard to the app: the warning sheet opens on the root navigator.
void installAdultGuard() {
  AdultGuard.onBlock = showAdultWarning;
}

bool _showing = false;

/// A firm but caring warning, shown whenever adult content is searched for, opened or downloaded.
Future<void> showAdultWarning() async {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted || _showing) return;
  _showing = true;
  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final vk = ctx.vk;
        return Container(
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
          padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(ctx).viewPadding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
            Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: Sp.lg),
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: vk.danger.withOpacity(0.12), shape: BoxShape.circle),
              child: Ico(VI.shield_outlined, color: vk.danger, size: 28),
            ),
            const SizedBox(height: Sp.md),
            Text('ممنوع', style: ctx.tt.titleLarge?.copyWith(color: vk.danger)),
            const SizedBox(height: Sp.md),
            Flexible(
              child: SingleChildScrollView(
                child: Column(children: [
                  Text(
                    'المحتوى ده حرام، ومحظور في التطبيق بشكل نهائي ومش هتقدر تفتحه أو تدوّر عليه أو تحمّله.',
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.7),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    'اللي بيشوفه أو بيساعد في نشره بيشيل ذنوبه، وكل نظرة محرّمة بتتحاسب عليها يوم القيامة. إحنا حاجزينه عنك حماية ليك ولقلبك ولأهل بيتك.',
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.textSecondary, height: 1.8),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    'غضّ بصرك، وسارع بالتوبة واستغفر ربك، فإن الله يحب التوابين ويحب المتطهرين. وأي وقت رجعت فيه له، فرحمته أوسع من ذنبك.',
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.textSecondary, height: 1.8),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    'اللهم طهّر قلوبنا، واحفظ أبصارنا وفروجنا، واغفر لنا وارحمنا، وباعد بيننا وبين الفواحش ما ظهر منها وما بطن.',
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.accent, height: 1.8, fontWeight: FontWeight.w600),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: Sp.lg),
            VkButton(label: 'تمام، أستغفر الله', onPressed: () => Navigator.pop(ctx)),
          ]),
        );
      },
    );
  } finally {
    _showing = false;
  }
}
