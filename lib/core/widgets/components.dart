import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../theme/vk_tokens.dart';

class VkCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const VkCard({super.key, required this.child, this.padding = const EdgeInsets.all(Sp.lg), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Rd.lg);
    return Material(
      color: color ?? context.vk.surface,
      borderRadius: r,
      child: InkWell(borderRadius: r, onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

class VkButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool tonal;
  const VkButton({super.key, required this.label, this.icon, this.onPressed, this.tonal = false});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.md));
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      shape: shape,
      backgroundColor: tonal ? vk.primaryTint : vk.primary,
      foregroundColor: tonal ? vk.primary : vk.onPrimary,
      textStyle: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    );
    final text = Text(label);
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 20), label: text);
  }
}

class VkChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  const VkChip({super.key, required this.label, this.icon, this.selected = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final fg = selected ? vk.onPrimary : vk.text;
    return Material(
      color: selected ? vk.primary : vk.surfaceAlt,
      borderRadius: BorderRadius.circular(Rd.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rd.pill),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
            Text(label, style: context.tt.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class VkSkeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;
  const VkSkeleton({super.key, this.width, required this.height, this.radius = Rd.sm});
  @override
  State<VkSkeleton> createState() => _VkSkeletonState();
}

class _VkSkeletonState extends State<VkSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: Color.lerp(vk.surfaceAlt, vk.separator, _c.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

class MediaThumb extends StatelessWidget {
  final String? url;
  final double width, height;
  final String? badge;
  const MediaThumb({super.key, this.url, this.width = 120, this.height = 68, this.badge});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final placeholder = Container(color: vk.surfaceAlt, child: Icon(Icons.movie_outlined, color: vk.textSecondary));
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.md),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          if (url == null || url!.isEmpty)
            placeholder
          else
            CachedNetworkImage(
              imageUrl: url!,
              fit: BoxFit.cover,
              placeholder: (_, __) => placeholder,
              errorWidget: (_, __, ___) => placeholder,
            ),
          if (badge != null)
            Positioned(
              bottom: 4,
              left: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: Colors.black.withAlpha(190), borderRadius: BorderRadius.circular(6)),
                child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.xl, Sp.xs, Sp.sm),
        child: Row(children: [
          Expanded(child: Text(text, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  const EmptyState({super.key, required this.icon, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: vk.primaryTint, shape: BoxShape.circle),
            child: Icon(icon, size: 34, color: vk.primary),
          ),
          const SizedBox(height: Sp.lg),
          Text(title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: Sp.xs),
          Text(subtitle, textAlign: TextAlign.center, style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
        ]),
      ),
    );
  }
}
