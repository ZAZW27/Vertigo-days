import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persisted light / dark theme controller (zero-reload dynamic switching).
class AppThemeController extends ValueNotifier<bool> {
  AppThemeController._() : super(false);

  static final AppThemeController instance = AppThemeController._();

  bool get isDark => value;

  Future<File> _prefFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'vertigo_theme.txt'));
  }

  Future<void> load() async {
    try {
      final f = await _prefFile();
      if (await f.exists()) {
        final saved = (await f.readAsString()).trim() == 'dark';
        if (saved != value) {
          value = saved;
        }
      }
      _applySystemUiOverlay(value);
    } catch (_) {
      // Safe fallback in headless tests
    }
  }

  Future<void> toggle() => setDark(!value);

  Future<void> setDark(bool dark) async {
    if (value == dark) return;
    value = dark;
    _applySystemUiOverlay(dark);
    try {
      final f = await _prefFile();
      await f.writeAsString(dark ? 'dark' : 'light');
    } catch (_) {}
  }

  static void _applySystemUiOverlay(bool dark) {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: dark ? RemahColors.darkBg : RemahColors.lightBg,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor:
            dark ? RemahColors.darkSurface : RemahColors.lightSurface,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }
}

/// Exact design tokens extracted from the approved Figma file (L3ADFWliUAk44N2GblPPVN),
/// with the "Dark D Charcoal + Sage" dark mode palette toggled via [AppThemeController].
abstract final class RemahColors {
  static const Color lightBg = Color(0xFFE9ECE1);
  static const Color darkBg = Color(0xFF171918);

  static const Color lightSurface = Color(0xFF4B5A47);
  static const Color darkSurface = Color(0xFF232725);

  static const Color lightText = Color(0xFF2E3A2D);
  static const Color darkText = Color(0xFFECEEE8);

  static bool get _dark => AppThemeController.instance.isDark;

  static Color get bg => _dark ? darkBg : lightBg;
  static Color get surface => _dark ? darkSurface : lightSurface;
  static Color get text => _dark ? darkText : lightText;
  static Color get text64 =>
      _dark ? const Color(0xB3ECEEE8) : const Color(0xB32E3A2D);
  static Color get text48 =>
      _dark ? const Color(0x7AECEEE8) : const Color(0x7A2E3A2D);

  /// Warm sage-cream pill fill (#DEE0D8) used for date circles and recent chips
  /// in both light and dark modes (matches "Dark D Charcoal + Sage").
  static const Color dayFill = Color(0xFFDEE0D8);
  static const Color onDayFill = Color(0xFF2E3A2D);
  static const Color onDayFill64 = Color(0xB32E3A2D);
  static const Color onDayFill48 = Color(0x7A2E3A2D);

  /// Sage green chat input bar (#4B5A47) matching both light and Dark D themes.
  static const Color inputBar = Color(0xFF4B5A47);

  /// Always dark olive for high-contrast text/icons on gold [accent] surfaces.
  static const Color onAccent = Color(0xFF2E3A2D);

  static const Color accent = Color(0xFFC7A74F);
  static const Color accent48 = Color(0x7AC7A74F);
  static const Color accent32 = Color(0x52C7A74F);
  static const Color onSurface = Color(0xFFF1EDD8);
  static const Color onSurface72 = Color(0xB8F1EDD8);
  static const Color onSurface40 = Color(0x66F1EDD8);
  static const Color onSurface14 = Color(0x24F1EDD8);
  static const Color onSurface10 = Color(0x1AF1EDD8);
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

  static TextStyle get title => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        fontSize: 18,
        height: 24 / 18,
        color: RemahColors.text,
      );

  static TextStyle get number => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        fontSize: 17,
        height: 22 / 17,
        color: RemahColors.text,
      );

  static TextStyle get body => TextStyle(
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

ThemeData buildRemahTheme({bool? dark}) {
  final isDark = dark ?? AppThemeController.instance.isDark;
  final bg = isDark ? RemahColors.darkBg : RemahColors.lightBg;
  final surface = isDark ? RemahColors.darkSurface : RemahColors.lightSurface;
  final text = isDark ? RemahColors.darkText : RemahColors.lightText;

  return ThemeData(
    useMaterial3: true,
    brightness: isDark ? Brightness.dark : Brightness.light,
    fontFamily: RemahTypography.fontFamily,
    scaffoldBackgroundColor: bg,
    colorScheme: isDark
        ? ColorScheme.dark(
            primary: RemahColors.accent,
            onPrimary: RemahColors.onAccent,
            surface: bg,
            onSurface: text,
            secondary: surface,
            onSecondary: RemahColors.onSurface,
          )
        : ColorScheme.light(
            primary: RemahColors.accent,
            onPrimary: RemahColors.onAccent,
            surface: bg,
            onSurface: text,
            secondary: surface,
            onSecondary: RemahColors.onSurface,
          ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: RemahTypography.title,
    ),
    dividerTheme: DividerThemeData(
      color: isDark ? const Color(0x24ECE9D6) : const Color(0x1F2E3A2D),
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}
