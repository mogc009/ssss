import '../../core/icons/vk_icons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../theme/vk_tokens.dart';
import 'brand_icons.dart';

/// VK-style panel header: centered title, hairline separator, handles the status-bar inset.
class PanelHeader extends StatelessWidget {
  final String title;
  final Widget? leading;
  final Widget? trailing;
  const PanelHeader({super.key, required this.title, this.leading, this.trailing});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final top = MediaQuery.of(context).padding.top;
    return Container(
      height: 48 + top,
      padding: EdgeInsets.only(top: top, left: Sp.xs, right: Sp.xs),
      decoration: BoxDecoration(
        color: vk.surface,
        border: Border(bottom: BorderSide(color: vk.separator, width: 0.5)),
      ),
      child: Row(children: [
        SizedBox(width: 48, child: leading),
        Expanded(child: Center(child: Text(title, style: context.tt.titleMedium?.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis))),
        SizedBox(width: 48, child: trailing),
      ]),
    );
  }
}

/// VKUI "Group": rounded white card with hairline-separated rows and an optional header.
class VkGroup extends StatelessWidget {
  final String? header;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  const VkGroup({
    super.key,
    this.header,
    required this.children,
    this.margin = const EdgeInsets.fromLTRB(Sp.md, 0, Sp.md, Sp.md),
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(Divider(height: 0.5, thickness: 0.5, indent: Sp.lg, endIndent: 0, color: vk.separator));
      }
      items.add(children[i]);
    }
    return Padding(
      padding: margin,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.lg, Sp.xs, Sp.sm),
            child: Text(header!, style: context.tt.titleMedium),
          ),
        Material(
          color: vk.surface,
          borderRadius: BorderRadius.circular(Rd.xl),
          clipBehavior: Clip.antiAlias,
          child: Column(children: items),
        ),
      ]),
    );
  }
}

class VkCell extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Color? titleColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int titleLines;
  const VkCell({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.titleColor,
    this.trailing,
    this.onTap,
    this.titleLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.md),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: Sp.md)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title,
                  maxLines: titleLines,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodyLarge?.copyWith(color: titleColor)),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodyMedium?.copyWith(color: subtitleColor ?? vk.textSecondary)),
                ),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: Sp.sm), trailing!],
        ]),
      ),
    );
  }
}

enum VkButtonMode { primary, secondary, outline, onBrand }

class VkButton extends StatelessWidget {
  final String label;
  final VIcon? icon;
  final VoidCallback? onPressed;
  final VkButtonMode mode;
  final bool expand;
  final double height;
  const VkButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.mode = VkButtonMode.primary,
    this.expand = true,
    this.height = 48,
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    Color bg, fg;
    BorderSide? side;
    switch (mode) {
      case VkButtonMode.primary:
        bg = vk.primary;
        fg = vk.onPrimary;
        break;
      case VkButtonMode.secondary:
        bg = vk.surfaceAlt;
        fg = vk.text;
        break;
      case VkButtonMode.outline:
        bg = Colors.transparent;
        fg = vk.text;
        side = BorderSide(color: vk.borderStrong, width: 1);
        break;
      case VkButtonMode.onBrand:
        bg = vk.onPrimary;
        fg = vk.primary;
        break;
    }
    final style = FilledButton.styleFrom(
      minimumSize: Size(expand ? double.infinity : 0, height),
      padding: const EdgeInsets.symmetric(horizontal: Sp.xl),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg)),
      backgroundColor: bg,
      foregroundColor: fg,
      side: side,
      elevation: 0,
      textStyle: context.tt.labelLarge,
    );
    final text = Text(label);
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Ico(icon!, size: 20), label: text);
  }
}

class VkChip extends StatelessWidget {
  final String label;
  final VIcon? icon;
  final bool selected;
  final VoidCallback? onTap;
  const VkChip({super.key, required this.label, this.icon, this.selected = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final fg = selected ? vk.onPrimary : vk.text;
    return Material(
      color: selected ? vk.primary : vk.surfaceAlt,
      borderRadius: BorderRadius.circular(Rd.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rd.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Ico(icon!, size: 16, color: fg), const SizedBox(width: 6)],
            Text(label, style: context.tt.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// VKUI underline tabs.
class VkTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const VkTabs({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      color: vk.surface,
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: InkWell(
              onTap: () => onChanged(i),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: i == index ? vk.accent : Colors.transparent, width: 2.5)),
                ),
                child: Text(
                  labels[i],
                  style: context.tt.labelLarge?.copyWith(color: i == index ? vk.text : vk.textTertiary),
                ),
              ),
            ),
          ),
      ]),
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
  final bool audio;
  const MediaThumb({super.key, this.url, this.width = 112, this.height = 64, this.badge, this.audio = false});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final placeholder = Container(
      color: vk.surfaceAlt,
      child: Center(child: Ico(audio ? VI.music_note_rounded : VI.movie_outlined, color: vk.textTertiary, size: 22)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rd.lg),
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
              // decode at display size only (less RAM, faster scrolling) and skip the cross-fade
              memCacheWidth: ((width.isFinite ? width : MediaQuery.sizeOf(context).width / 2) * MediaQuery.devicePixelRatioOf(context)).round(),
              fadeInDuration: const Duration(milliseconds: 90),
              fadeOutDuration: Duration.zero,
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

class EmptyState extends StatelessWidget {
  final VIcon icon;
  final String title, subtitle;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.subtitle, this.action});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: vk.primaryTint, shape: BoxShape.circle),
            child: Ico(icon, size: 28, color: vk.accent),
          ),
          const SizedBox(height: Sp.lg),
          Text(title, textAlign: TextAlign.center, style: context.tt.titleMedium),
          const SizedBox(height: Sp.xs),
          Text(subtitle, textAlign: TextAlign.center, style: context.tt.bodyMedium?.copyWith(color: vk.textSecondary)),
          if (action != null) ...[const SizedBox(height: Sp.lg), action!],
        ]),
      ),
    );
  }
}


/// Brand tile with a staggered entrance and a press-down animation.
class SiteTile extends StatefulWidget {
  final String id, name;
  final VoidCallback onTap;
  final int index;
  final double logo;
  const SiteTile({super.key, required this.id, required this.name, required this.onTap, this.index = 0, this.logo = 46});
  @override
  State<SiteTile> createState() => _SiteTileState();
}

class _SiteTileState extends State<SiteTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 260 + widget.index * 40),
      curve: Curves.easeOutCubic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.9 : 1,
          duration: Mo.press,
          curve: Curves.easeOut,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SiteLogo(widget.id, size: widget.logo),
            const SizedBox(height: 6),
            Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelSmall?.copyWith(color: vk.textSecondary)),
          ]),
        ),
      ),
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.scale(scale: 0.8 + 0.2 * v, child: child),
      ),
    );
  }
}
