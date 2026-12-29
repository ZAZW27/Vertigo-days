import 'package:flutter/material.dart';

/// Exact design tokens extracted from the approved Figma file (L3ADFWliUAk44N2GblPPVN).
abstract final class RemahColors {
  static const Color bg = Color(0xFFE9ECE1);
  static const Color surface = Color(0xFF4B5A47);
  static const Color text = Color(0xFF2E3A2D);
  static const Color text64 = Color(0xB32E3A2D); // ~70% (#2e3a2db2 in Figma)
  static const Color text48 = Color(0x7A2E3A2D);
  static const Color accent = Color(0xFFC7A74F);
  static const Color accent48 = Color(0x7AC7A74F);
  static const Color accent32 = Color(0x52C7A74F);
  static const Color onSurface = Color(0xFFF1EDD8);
  static const Color onSurface72 = Color(0xB8F1EDD8);
  static const Color onSurface40 = Color(0x66F1EDD8);
  static const Color onSurface14 = Color(0x24F1EDD8);
  static const Color onSurface10 = Color(0x1AF1EDD8);
  static const Color dayFill = Color(0xFFDEE0D8);
}

abstract final class RemahSpacing {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double cardRadius = 20;
  static const double chipRadius = 8;
  static const double pillRadius = 16;
  static const double inputRadius = 28;
  static const double buttonRadius = 24;
}

abstract final class RemahTypography {
  static const String fontFamily = 'Plus Jakarta Sans';

  static const TextStyle display = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 28,
    height: 34 / 28,
    color: RemahColors.onSurface,
  );

  static const TextStyle title = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 18,
    height: 24 / 18,
    color: RemahColors.text,
  );

  static const TextStyle number = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 17,
    height: 22 / 17,
    color: RemahColors.text,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 15,
    height: 22 / 15,
    color: RemahColors.text,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 14,
    height: 20 / 14,
    color: RemahColors.onSurface,
  );

  static const TextStyle label = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 12,
    height: 16 / 12,
    color: RemahColors.onSurface72,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 11,
    height: 14 / 11,
    color: RemahColors.onSurface72,
  );
}

ThemeData buildRemahTheme() {
  return ThemeData(
    useMaterial3: true,
    fontFamily: RemahTypography.fontFamily,
    scaffoldBackgroundColor: RemahColors.bg,
    colorScheme: const ColorScheme.light(
      primary: RemahColors.accent,
      onPrimary: RemahColors.text,
      surface: RemahColors.bg,
      onSurface: RemahColors.text,
      secondary: RemahColors.surface,
      onSecondary: RemahColors.onSurface,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: RemahColors.bg,
      foregroundColor: RemahColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: RemahTypography.title,
    ),
    dividerTheme: const DividerThemeData(
      color: Color(0x1F2E3A2D),
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: RemahColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}
