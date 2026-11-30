import 'package:flutter/material.dart';

/// Central semantic design tokens (Binance-inspired design system).
/// Never hardcode colors inside screens: read them from `context.vk`.
@immutable
class VkTokens extends ThemeExtension<VkTokens> {
  final Color bg, surface, surfaceAlt, surfaceElevated, primary, primaryPressed, primaryTint, onPrimary;
  final Color accent; // foreground tone of the brand color (readable on the current background)
  final Color text, textSecondary, textTertiary, textDisabled;
  final Color separator, borderStrong, success, danger, warning, info, scrim;

  const VkTokens({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceElevated,
    required this.primary,
    required this.primaryPressed,
    required this.primaryTint,
    required this.onPrimary,
    required this.accent,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.separator,
    required this.borderStrong,
    required this.success,
    required this.danger,
    required this.warning,
    required this.info,
    required this.scrim,
  });

  static const light = VkTokens(
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFAFAFA),
    surfaceAlt: Color(0xFFF0F1F2), // surface container
    surfaceElevated: Color(0xFFF5F5F5),
    primary: Color(0xFFFCD535),
    primaryPressed: Color(0xFFEACB32),
    primaryTint: Color(0xFFFEF6D8),
    onPrimary: Color(0xFF181A20),
    accent: Color(0xFF926B00),
    text: Color(0xFF181A20),
    textSecondary: Color(0xFF474D57),
    textTertiary: Color(0xFF707A8A),
    textDisabled: Color(0xFFAEB4BC),
    separator: Color(0xFFE6E8EA),
    borderStrong: Color(0xFFD8DCE1),
    success: Color(0xFF008A55),
    danger: Color(0xFFD93045),
    warning: Color(0xFF926B00),
    info: Color(0xFF2563EB),
    scrim: Color(0x99000000),
  );

  static const dark = VkTokens(
    bg: Color(0xFF181A20),
    surface: Color(0xFF1E2329),
    surfaceAlt: Color(0xFF2B3139), // surface container
    surfaceElevated: Color(0xFF242830),
    primary: Color(0xFFFCD535),
    primaryPressed: Color(0xFFEACB32),
    primaryTint: Color(0xFF39382A),
    onPrimary: Color(0xFF181A20),
    accent: Color(0xFFFCD535),
    text: Color(0xFFEAECEF),
    textSecondary: Color(0xFFB7BDC6),
    textTertiary: Color(0xFF848E9C),
    textDisabled: Color(0xFF5E6673),
    separator: Color(0xFF363C45),
    borderStrong: Color(0xFF474D57),
    success: Color(0xFF0ECB81),
    danger: Color(0xFFF6465D),
    warning: Color(0xFFF0B90B),
    info: Color(0xFF4C9AFF),
    scrim: Color(0x99000000),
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
      surfaceElevated: l(surfaceElevated, other.surfaceElevated),
      primary: l(primary, other.primary),
      primaryPressed: l(primaryPressed, other.primaryPressed),
      primaryTint: l(primaryTint, other.primaryTint),
      onPrimary: l(onPrimary, other.onPrimary),
      accent: l(accent, other.accent),
      text: l(text, other.text),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      textDisabled: l(textDisabled, other.textDisabled),
      separator: l(separator, other.separator),
      borderStrong: l(borderStrong, other.borderStrong),
      success: l(success, other.success),
      danger: l(danger, other.danger),
      warning: l(warning, other.warning),
      info: l(info, other.info),
      scrim: l(scrim, other.scrim),
    );
  }
}

/// 4dp spacing scale: xs 4, sm 8, md 12, lg 16, xl 24, xxl 32.
class Sp {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
}

/// Radii: badges 4, thumbnails 6, buttons/inputs 8, cards 12, dialogs 16, sheets 20.
class Rd {
  static const double sm = 4, md = 6, lg = 8, xl = 12, dialog = 16, sheet = 20, pill = 999;
}

/// Motion durations.
class Mo {
  static const press = Duration(milliseconds: 100);
  static const toggle = Duration(milliseconds: 150);
  static const tab = Duration(milliseconds: 200);
  static const screen = Duration(milliseconds: 250);
  static const sheet = Duration(milliseconds: 300);
}

extension VkContext on BuildContext {
  VkTokens get vk => Theme.of(this).extension<VkTokens>()!;
  TextTheme get tt => Theme.of(this).textTheme;
}
