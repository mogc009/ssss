import 'package:flutter/material.dart';
import 'vk_tokens.dart';

/// VKUI-like type scale on IBM Plex Sans Arabic (bundled, works offline).
TextTheme vkTextTheme(VkTokens vk) {
  TextStyle s(double size, FontWeight w, {double h = 1.35, Color? c}) => TextStyle(
        fontSize: size,
        fontWeight: w,
        height: h,
        color: c ?? vk.text,
        letterSpacing: 0,
      );
  return TextTheme(
    displaySmall: s(32, FontWeight.w700),
    headlineMedium: s(28, FontWeight.w700),
    headlineSmall: s(22, FontWeight.w700),
    titleLarge: s(19, FontWeight.w600),
    titleMedium: s(17, FontWeight.w600),
    titleSmall: s(15, FontWeight.w600),
    bodyLarge: s(16, FontWeight.w500, h: 1.4),
    bodyMedium: s(14, FontWeight.w400, h: 1.4),
    bodySmall: s(12, FontWeight.w400, c: vk.textSecondary),
    labelLarge: s(15, FontWeight.w600),
    labelMedium: s(13, FontWeight.w500),
    labelSmall: s(11, FontWeight.w500),
  );
}

ThemeData buildTheme(Brightness b) {
  final vk = b == Brightness.dark ? VkTokens.dark : VkTokens.light;
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    fontFamily: 'Plex',
    scaffoldBackgroundColor: vk.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: vk.primary, brightness: b).copyWith(
      primary: vk.primary,
      onPrimary: vk.onPrimary,
      surface: vk.surface,
      onSurface: vk.text,
      error: vk.danger,
    ),
    textTheme: vkTextTheme(vk),
    dividerColor: vk.separator,
    extensions: [vk],
    splashFactory: InkRipple.splashFactory,
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: vk.text,
      contentTextStyle: TextStyle(fontFamily: 'Plex', fontSize: 14, color: vk.surface),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg)),
    ),
  );
}
