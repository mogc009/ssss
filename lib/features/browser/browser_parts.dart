import 'package:flutter/material.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'gecko/gecko_engine.dart';
import 'gecko/gecko_prefs.dart';

/// Shown while the Firefox engine starts, and when it could not start.
class GeckoSplash extends StatelessWidget {
  final GeckoStatus status;
  final String? error;
  final VoidCallback onRetry;
  const GeckoSplash({super.key, required this.status, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    if (status == GeckoStatus.failed) {
      return ColoredBox(
        color: vk.bg,
        child: EmptyState(
          icon: VI.error_outline_rounded,
          title: 'المتصفح مش راضي يشتغل',
          subtitle: error ?? 'تعذر تشغيل محرك المتصفح',
          action: VkButton(label: 'حاول تاني', icon: VI.refresh_rounded, expand: false, onPressed: onRetry),
        ),
      );
    }
    return ColoredBox(
      color: vk.bg,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6)),
          const SizedBox(height: Sp.md),
          Text('جارٍ تجهيز المتصفح…', style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}

/// A small shield with the number of trackers and ads blocked on this page.
class AdblockChip extends StatelessWidget {
  final GeckoTab tab;
  const AdblockChip({super.key, required this.tab});

  static Color _tone(VkTokens vk, String state, bool on) {
    final s = state.toLowerCase();
    if (!on || s == 'off') return vk.textSecondary;
    if (s == 'failed') return vk.danger;
    if (s == 'installing' || s == 'checking') return vk.warning;
    return vk.success;
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return ValueListenableBuilder<bool>(
      valueListenable: GeckoPrefs.trackingProtection,
      builder: (_, on, __) => ValueListenableBuilder<String>(
        valueListenable: GeckoEngine.I.adblockState,
        builder: (_, state, __) => ValueListenableBuilder<int>(
          valueListenable: tab.trackingBlocked,
          builder: (_, n, __) {
            final tone = _tone(vk, state, on);
            return Semantics(
              button: true,
              label: 'حالة الحماية',
              child: GestureDetector(
                onTap: () => showAdblockSheet(context, tab),
                child: Container(
                  height: 26,
                  padding: const EdgeInsetsDirectional.fromSTEB(7, 0, 8, 0),
                  decoration: BoxDecoration(
                    color: vk.surface.withOpacity(0.92),
                    borderRadius: BorderRadius.circular(Rd.pill),
                    border: Border.all(color: vk.separator, width: 0.6),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Ico(VI.shield_outlined, size: 14, color: tone),
                    if (on && n > 0) ...[
                      const SizedBox(width: 4),
                      Text('$n', style: context.tt.labelSmall?.copyWith(color: vk.text, fontWeight: FontWeight.w700, height: 1.0)),
                    ],
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

String adblockStateLabel(String state, bool on) {
  final s = state.toLowerCase();
  if (!on || s == 'off') return 'الحماية متوقفة';
  if (s == 'failed') return 'إضافة الحجب مش شغالة';
  if (s == 'installing' || s == 'checking') return 'بنجهّز إضافة الحجب…';
  return 'الحجب شغال';
}

Future<void> showAdblockSheet(BuildContext context, GeckoTab tab) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final vk = ctx.vk;
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg),
        child: SafeArea(
          top: false,
          child: ValueListenableBuilder<bool>(
            valueListenable: GeckoPrefs.trackingProtection,
            builder: (_, on, __) => ValueListenableBuilder<String>(
              valueListenable: GeckoEngine.I.adblockState,
              builder: (_, state, __) => ValueListenableBuilder<int>(
                valueListenable: tab.trackingBlocked,
                builder: (_, n, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: Sp.md),
                  Row(children: [
                    Ico(VI.shield_outlined, size: 22, color: vk.accent),
                    const SizedBox(width: Sp.sm),
                    Expanded(child: Text(adblockStateLabel(state, on), style: context.tt.titleMedium)),
                  ]),
                  const SizedBox(height: Sp.xs),
                  Text(on ? 'تم حظر $n عنصر في الصفحة دي' : 'شغّل الحماية عشان تتحظر الإعلانات والتتبع', style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                  const SizedBox(height: Sp.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('حظر الإعلانات والتتبع'),
                    value: on,
                    onChanged: (v) async {
                      await GeckoPrefs.setTracking(v);
                      await tab.reload();
                    },
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Find-in-page bar at the bottom of the page.
class FindBar extends StatefulWidget {
  final GeckoTab tab;
  final VoidCallback onClose;
  const FindBar({super.key, required this.tab, required this.onClose});
  @override
  State<FindBar> createState() => _FindBarState();
}

class _FindBarState extends State<FindBar> {
  final _c = TextEditingController();

  @override
  void dispose() {
    widget.tab.find('');
    _c.dispose();
    super.dispose();
  }

  void _go(bool forward) {
    final q = _c.text.trim();
    if (q.isEmpty) return;
    widget.tab.find(q, backwards: !forward);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Material(
      color: vk.surface,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, Sp.xs),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _c,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _go(true),
              onChanged: (v) => widget.tab.find(v.trim()),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'ابحث في الصفحة',
                filled: true,
                fillColor: vk.surfaceAlt,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 10),
              ),
            ),
          ),
          IconButton(tooltip: 'السابق', icon: const Ico(VI.expand_less_rounded, size: 20), onPressed: () => _go(false)),
          IconButton(tooltip: 'التالي', icon: const Ico(VI.keyboard_arrow_down_rounded, size: 20), onPressed: () => _go(true)),
          IconButton(tooltip: 'إغلاق', icon: const Ico(VI.close_rounded, size: 20), onPressed: widget.onClose),
        ]),
      ),
    );
  }
}

/// What a long-press on a link or picture offers.
enum LinkAction { openNewTab, copyLink, saveImage, share }

Future<LinkAction?> showLinkSheet(BuildContext context, {required String? link, required String? image}) {
  return showModalBottomSheet<LinkAction>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final vk = ctx.vk;
      Widget row(VIcon icon, String label, LinkAction a) => ListTile(
            dense: true,
            leading: Ico(icon, size: 20, color: vk.accent),
            title: Text(label),
            onTap: () => Navigator.pop(ctx, a),
          );
      final target = link ?? image ?? '';
      return Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: const EdgeInsets.only(top: Sp.md),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(target, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
              ),
            ),
            if (link != null) row(VI.open_in_new_rounded, 'فتح في تبويب جديد', LinkAction.openNewTab),
            if (link != null) row(VI.copy_rounded, 'نسخ الرابط', LinkAction.copyLink),
            if (image != null) row(VI.download_rounded, 'حفظ الصورة', LinkAction.saveImage),
            row(VI.share_rounded, 'مشاركة', LinkAction.share),
            const SizedBox(height: Sp.sm),
          ]),
        ),
      );
    },
  );
}
