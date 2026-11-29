import 'package:flutter/material.dart';

/// Design tokens inspired by VK's VKUI language: clean blue accent, soft grey
/// canvas, white content cards, 12px radii, generous spacing.
@immutable
class VkTokens extends ThemeExtension<VkTokens> {
  final Color bg, surface, surfaceAlt, primary, primaryTint, onPrimary;
  final Color text, textSecondary, separator, success, danger, warning;

  const VkTokens({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.primaryTint,
    required this.onPrimary,
    required this.text,
    required this.textSecondary,
    required this.separator,
    required this.success,
    required this.danger,
    required this.warning,
  });

  static const light = VkTokens(
    bg: Color(0xFFEBEDF0),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF2F3F5),
    primary: Color(0xFF0077FF),
    primaryTint: Color(0xFFE5F1FF),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF111418),
    textSecondary: Color(0xFF818C99),
    separator: Color(0xFFE1E3E6),
    success: Color(0xFF4BB34B),
    danger: Color(0xFFE64646),
    warning: Color(0xFFFFA000),
  );

  static const dark = VkTokens(
    bg: Color(0xFF19191A),
    surface: Color(0xFF222223),
    surfaceAlt: Color(0xFF2C2D2E),
    primary: Color(0xFF3F8AE0),
    primaryTint: Color(0xFF1F2F44),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFE1E3E6),
    textSecondary: Color(0xFF909499),
    separator: Color(0xFF3A3B3C),
    success: Color(0xFF5BC25B),
    danger: Color(0xFFFF5C5C),
    warning: Color(0xFFFFB02E),
  );

  @override
  VkTokens copyWith() => this;

  @override
  VkTokens lerp(ThemeExtension<VkTokens>? other, double t) {
    if (other is! VkTokens) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return VkTokens(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceAlt: l(surfaceAlt, other.surfaceAlt),
      primary: l(primary, other.primary),
      primaryTint: l(primaryTint, other.primaryTint),
      onPrimary: l(onPrimary, other.onPrimary),
      text: l(text, other.text),
      textSecondary: l(textSecondary, other.textSecondary),
      separator: l(separator, other.separator),
      success: l(success, other.success),
      danger: l(danger, other.danger),
      warning: l(warning, other.warning),
    );
  }
}

class Sp {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
}

class Rd {
  static const double sm = 8, md = 12, lg = 16, pill = 999;
}

extension VkContext on BuildContext {
  VkTokens get vk => Theme.of(this).extension<VkTokens>()!;
  TextTheme get tt => Theme.of(this).textTheme;
}
