import 'package:flutter/material.dart';
import '../icons/vk_icons.dart';
import '../theme/icon_sizes.dart';
import '../theme/vk_tokens.dart';

/// Icon on a soft tinted square: used by home cards, account rows and settings rows.
class IconBadge extends StatelessWidget {
  final VIcon icon;
  final double box;
  final double size;
  final Color? tint;
  final Color? color;
  const IconBadge(this.icon, {super.key, this.box = IconSz.badge, this.size = IconSz.settings, this.tint, this.color});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint ?? vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Ico(icon, size: size, color: color ?? vk.accent),
    );
  }
}

/// Compact icon button: [size] is the drawn glyph, [box] the tap area.
class VkIconButton extends StatelessWidget {
  final VIcon icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double box;
  final Color? color;
  final Color? background;
  const VkIconButton(this.icon, {super.key, this.onPressed, this.tooltip, this.size = IconSz.secondary + 2, this.box = IconSz.touch, this.color, this.background});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final btn = SizedBox(
      width: box,
      height: box,
      child: InkResponse(
        onTap: onPressed,
        radius: box / 2,
        child: Center(
          child: background == null
              ? Ico(icon, size: size, color: color ?? vk.text)
              : Container(
                  width: box - 8,
                  height: box - 8,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: background, shape: BoxShape.circle),
                  child: Ico(icon, size: size, color: color ?? vk.text),
                ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Rounded text field with a 20dp leading icon, centred vertically, RTL safe.
/// Used for search boxes and the link box so every screen looks the same.
class VkField extends StatelessWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hint;
  final VIcon leading;
  final Widget? trailing;
  final TextInputType? keyboardType;
  final TextInputAction? action;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool filled;
  const VkField({
    super.key,
    this.controller,
    this.focusNode,
    required this.hint,
    required this.leading,
    this.trailing,
    this.keyboardType,
    this.action,
    this.onChanged,
    this.onSubmitted,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    const none = InputBorder.none;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      textInputAction: action,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: context.tt.bodyLarge,
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: context.tt.bodyMedium?.copyWith(color: vk.textTertiary),
        filled: filled,
        fillColor: filled ? vk.surfaceAlt : null,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: filled ? OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.xl), borderSide: BorderSide.none) : none,
        enabledBorder: filled ? OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.xl), borderSide: BorderSide.none) : none,
        focusedBorder: filled ? OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.xl), borderSide: BorderSide.none) : none,
        prefixIcon: SizedBox(width: 44, child: Center(child: Ico(leading, size: IconSz.field, color: vk.textTertiary))),
        prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        suffixIcon: trailing == null ? null : SizedBox(width: 44, child: Center(child: trailing)),
        suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      ),
    );
  }
}

/// Search field (20dp magnifier).
class VkSearchField extends VkField {
  const VkSearchField({
    super.key,
    super.controller,
    super.focusNode,
    super.hint = 'ابحث',
    super.trailing,
    super.onChanged,
    super.onSubmitted,
  }) : super(leading: VI.search_rounded, action: TextInputAction.search);
}

/// Link field (20dp link icon + 20dp paste button).
class VkUrlField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback onPaste;
  const VkUrlField({super.key, required this.controller, this.hint = 'الصق الرابط هنا', this.onChanged, this.onSubmitted, required this.onPaste});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return VkField(
      controller: controller,
      hint: hint,
      leading: VI.link_rounded,
      filled: false,
      keyboardType: TextInputType.url,
      action: TextInputAction.go,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      trailing: InkResponse(
        onTap: onPaste,
        radius: 22,
        child: Tooltip(message: 'لصق', child: Ico(VI.content_paste_rounded, size: IconSz.field, color: vk.accent)),
      ),
    );
  }
}

/// Settings / account row: 40dp tinted badge with a 22dp icon, title, optional subtitle, 18dp chevron.
class SettingsRow extends StatelessWidget {
  final VIcon icon;
  final String title;
  final String? subtitle;
  final Widget? trailing; // replaces the chevron (switches, counters ...)
  final VoidCallback? onTap;
  final bool chevron;
  const SettingsRow({super.key, required this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.chevron = true});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.md),
        child: Row(children: [
          IconBadge(icon),
          const SizedBox(width: Sp.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyLarge),
              if (subtitle != null)
                Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary))),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: Sp.sm), trailing!]
          else if (chevron && onTap != null) Ico(VI.chevron_left_rounded, size: IconSz.chevron, color: vk.textTertiary),
        ]),
      ),
    );
  }
}
