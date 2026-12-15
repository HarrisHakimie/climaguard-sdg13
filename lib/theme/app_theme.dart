import 'package:flutter/material.dart';

class ClimaColors {
  static const tealPrimary = Color(0xFF105C53);
  static const tealDarkPrimary = Color(0xFF1A7A6E);
  static const coralAlert = Color(0xFFD9383A);
  static const darkAlert = Color(0xFFFF5A5F);
  static const safeGreen = Color(0xFF1E8E5A);

  static const lightBg = Color(0xFFF6F8F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightText = Color(0xFF152220);
  static const lightMuted = Color(0xFF5A6B68);
  static const lightBorder = Color(0xFFDDE5E2);

  static const darkBg = Color(0xFF0F1817);
  static const darkSurface = Color(0xFF182523);
  static const darkText = Color(0xFFEAF1F0);
  static const darkMuted = Color(0xFF9FB0AD);
  static const darkBorder = Color(0xFF283B38);
}

class AppTheme {
  static ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: ClimaColors.lightBg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ClimaColors.tealPrimary,
      brightness: Brightness.light,
      primary: ClimaColors.tealPrimary,
      surface: ClimaColors.lightSurface,
      error: ClimaColors.coralAlert,
    ),
    cardTheme: CardThemeData(
      color: ClimaColors.lightSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: ClimaColors.lightBorder),
      ),
    ),
  );

  static ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: ClimaColors.darkBg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ClimaColors.tealDarkPrimary,
      brightness: Brightness.dark,
      primary: ClimaColors.tealDarkPrimary,
      surface: ClimaColors.darkSurface,
      error: ClimaColors.darkAlert,
    ),
    cardTheme: CardThemeData(
      color: ClimaColors.darkSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: ClimaColors.darkBorder),
      ),
    ),
  );
}
