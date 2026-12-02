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

class _Msg {
  final String lead, body, advice, dua, button;
  const _Msg(this.lead, this.body, this.advice, this.dua, this.button);
}

const _adultMsg = _Msg(
  'المحتوى ده حرام، ومحظور في التطبيق بشكل نهائي ومش هتقدر تفتحه أو تدوّر عليه أو تحمّله.',
  'اللي بيشوفه أو بيساعد في نشره بيشيل ذنوبه، وكل نظرة محرّمة بتتحاسب عليها يوم القيامة. إحنا حاجزينه عنك حماية ليك ولقلبك ولأهل بيتك.',
  'غضّ بصرك، وسارع بالتوبة واستغفر ربك، فإن الله يحب التوابين ويحب المتطهرين. وأي وقت رجعت فيه له، فرحمته أوسع من ذنبك.',
  'اللهم طهّر قلوبنا، واحفظ أبصارنا وفروجنا، واغفر لنا وارحمنا، وباعد بيننا وبين الفواحش ما ظهر منها وما بطن.',
  'تمام، أستغفر الله',
);

const _gamblingMsg = _Msg(
  'القمار والمراهنات حرام، والتطبيق بيحجبها نهائيًا ومش هتقدر تفتح مواقعها أو تدوّر عليها.',
  'قال الله تعالى: ﴿إِنَّمَا الْخَمْرُ وَالْمَيْسِرُ وَالْأَنصَابُ وَالْأَزْلَامُ رِجْسٌ مِّنْ عَمَلِ الشَّيْطَانِ فَاجْتَنِبُوهُ لَعَلَّكُمْ تُفْلِحُونَ﴾. وهي تاخد المال وتهدم البيوت وتبدأ بربح وهمي وتنتهي بخسارة حقيقية.',
  'ابعد عنها من أول خطوة، وتب إلى الله واستغفره، واطلب الرزق الحلال ولو كان قليلًا، فالبركة فيه أكبر من كنوز الحرام.',
  'اللهم اكفنا بحلالك عن حرامك، وأغننا بفضلك عمّن سواك، وارزقنا رزقًا حلالًا طيبًا مباركًا.',
  'تمام، أستغفر الله',
);

/// A firm but caring warning, shown whenever adult content is searched for, opened or downloaded.
Future<void> showAdultWarning() async {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted || _showing) return;
  _showing = true;
  final m = AdultGuard.lastKind == BlockKind.gambling ? _gamblingMsg : _adultMsg;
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
                    m.lead,
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.7),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    m.body,
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.textSecondary, height: 1.8),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    m.advice,
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.textSecondary, height: 1.8),
                  ),
                  const SizedBox(height: Sp.md),
                  Text(
                    m.dua,
                    textAlign: TextAlign.center,
                    style: ctx.tt.bodyMedium?.copyWith(color: vk.accent, height: 1.8, fontWeight: FontWeight.w600),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: Sp.lg),
            VkButton(label: m.button, onPressed: () => Navigator.pop(ctx)),
          ]),
        );
      },
    );
  } finally {
    _showing = false;
  }
}
