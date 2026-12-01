import '../../core/icons/vk_icons.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/engine/links.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

/// Slides open under the link box and shakes to explain why a link cannot be used.
class LinkProblemCard extends StatelessWidget {
  final LinkProblem? problem;
  final int attempt; // changes on every failed try, so the shake replays
  final VoidCallback onClose, onSearch, onBrowse;
  const LinkProblemCard({
    super.key,
    required this.problem,
    required this.attempt,
    required this.onClose,
    required this.onSearch,
    required this.onBrowse,
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final p = problem;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: p == null
          ? const SizedBox(width: double.infinity)
          : TweenAnimationBuilder<double>(
              key: ValueKey(attempt),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 520),
              builder: (_, v, child) =>
                  Transform.translate(offset: Offset(math.sin(v * math.pi * 6) * (1 - v) * 12, 0), child: child),
              child: Container(
                margin: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.lg),
                padding: const EdgeInsets.all(Sp.lg),
                decoration: BoxDecoration(
                  color: vk.danger.withAlpha(24),
                  borderRadius: BorderRadius.circular(Rd.dialog),
                  border: Border.all(color: vk.danger.withAlpha(110)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: vk.danger.withAlpha(40), shape: BoxShape.circle),
                      child: Ico(VI.link_off_rounded, color: vk.danger),
                    ),
                    const SizedBox(width: Sp.md),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.title, style: context.tt.titleSmall),
                        const SizedBox(height: 2),
                        Text(p.hint, style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
                      ]),
                    ),
                    IconButton(tooltip: 'إغلاق', icon: const Ico(VI.close_rounded, size: 20), onPressed: onClose),
                  ]),
                  if (p.canSearch || p.canBrowse)
                    Padding(
                      padding: const EdgeInsets.only(top: Sp.md),
                      child: p.canSearch
                          ? VkButton(label: 'ابحث عنه', icon: VI.search_rounded, onPressed: onSearch)
                          : VkButton(label: 'افتحه في المتصفح', icon: VI.public_rounded, onPressed: onBrowse),
                    ),
                ]),
              ),
            ),
    );
  }
}
