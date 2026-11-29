import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'vk_tokens.dart';

ThemeData buildTheme(Brightness b) {
  final vk = b == Brightness.dark ? VkTokens.dark : VkTokens.light;
  final base = ThemeData(brightness: b, useMaterial3: true);
  final text = GoogleFonts.cairoTextTheme(base.textTheme)
      .apply(bodyColor: vk.text, displayColor: vk.text);

  return base.copyWith(
    scaffoldBackgroundColor: vk.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: vk.primary, brightness: b).copyWith(
      primary: vk.primary,
      onPrimary: vk.onPrimary,
      surface: vk.surface,
      error: vk.danger,
    ),
    textTheme: text,
    dividerColor: vk.separator,
    extensions: [vk],
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: vk.surface,
      indicatorColor: vk.primaryTint,
      height: 66,
      labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: vk.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: vk.surface),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.md)),
    ),
  );
}
