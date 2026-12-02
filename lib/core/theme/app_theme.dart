import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../widgets/effects.dart';
import 'vk_tokens.dart';

/// Type scale: Display 32 / Large title 26 / Screen title 22 / Section 18 / Card 16 / Body 14 / Caption 12.
/// Tabular numerals keep speeds, sizes and durations from jittering while they update.
TextTheme vkTextTheme(VkTokens vk) {
  TextStyle s(double size, FontWeight w, {double h = 1.35, Color? c}) => TextStyle(
        fontSize: size,
        fontWeight: w,
        height: h,
        color: c ?? vk.text,
        letterSpacing: 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  return TextTheme(
    displaySmall: s(32, FontWeight.w700),
    headlineMedium: s(26, FontWeight.w700),
    headlineSmall: s(22, FontWeight.w600),
    titleLarge: s(22, FontWeight.w600),
    titleMedium: s(18, FontWeight.w600),
    titleSmall: s(16, FontWeight.w500),
    bodyLarge: s(16, FontWeight.w400, h: 1.4),
    bodyMedium: s(14, FontWeight.w400, h: 1.4),
    bodySmall: s(13, FontWeight.w400, c: vk.textTertiary),
    labelLarge: s(14, FontWeight.w600),
    labelMedium: s(12, FontWeight.w500),
    labelSmall: s(11, FontWeight.w500),
  );
}

ThemeData buildTheme(Brightness b, [String palette = 'purple']) {
  final vk = VkTokens.forPalette(palette, b);
  final scheme = ColorScheme.fromSeed(seedColor: vk.primary, brightness: b).copyWith(
    primary: vk.primary,
    onPrimary: vk.onPrimary,
    primaryContainer: vk.primaryTint,
    onPrimaryContainer: vk.text,
    secondary: vk.accent,
    surface: vk.surface,
    onSurface: vk.text,
    onSurfaceVariant: vk.textSecondary,
    surfaceContainerHighest: vk.surfaceAlt,
    surfaceContainerHigh: vk.surfaceAlt,
    surfaceContainer: vk.surfaceElevated,
    outline: vk.borderStrong,
    outlineVariant: vk.separator,
    error: vk.danger,
    scrim: vk.scrim,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    fontFamily: 'IBMPlex',
    scaffoldBackgroundColor: vk.bg,
    colorScheme: scheme,
    textTheme: vkTextTheme(vk),
    dividerColor: vk.separator,
    extensions: [vk],
    iconTheme: IconThemeData(size: 20, color: vk.text),
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: SmoothPageTransitions()}),
    appBarTheme: AppBarTheme(backgroundColor: vk.bg, foregroundColor: vk.text, elevation: 0, scrolledUnderElevation: 0),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: vk.surface,
      modalBackgroundColor: vk.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: vk.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.dialog)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: vk.surfaceAlt,
      hintStyle: TextStyle(color: vk.textTertiary, fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.md),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide(color: vk.primary, width: 1.5)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: vk.primary,
        foregroundColor: vk.onPrimary,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: vk.accent)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44, 44), iconSize: 20)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.onPrimary : vk.textTertiary),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.primary : vk.surfaceAlt),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.primary : vk.borderStrong),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.primary : Colors.transparent),
      checkColor: WidgetStatePropertyAll(vk.onPrimary),
      side: BorderSide(color: vk.borderStrong, width: 1.5),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: vk.primary, linearTrackColor: vk.surfaceAlt, circularTrackColor: vk.surfaceAlt),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.primary : vk.surfaceAlt),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? vk.onPrimary : vk.textSecondary),
        side: WidgetStatePropertyAll(BorderSide(color: vk.separator)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg))),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: vk.surfaceAlt,
      actionTextColor: vk.accent,
      contentTextStyle: TextStyle(fontFamily: 'IBMPlex', fontSize: 14, color: vk.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.lg)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: vk.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.xl)),
    ),
  );
}
