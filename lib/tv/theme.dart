import 'package:flutter/material.dart';

class TvTheme {
  static const Color background = Color(0xFF0F0F0F);
  static const Color surface = Color(0xFF1C1C1E);
  static const Color focus = Color(0xFFF1F1F1);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFAAAAAA);
  static const Color accent = Color(0xFF0A84FF);
  static const Color searchBg = Color(0xFF222222);
  static const Color cardBg = Color(0xFF1C1C1E);
  static const Color sidebarBg = Color(0xFF000000);
  static const Color overlayBg = Color(0xB3000000);

  static ThemeData get dark {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: focus,
        secondary: accent,
        surface: surface,
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: textPrimary, fontSize: 16),
        bodyMedium: TextStyle(color: textSecondary, fontSize: 14),
        titleLarge: TextStyle(color: textPrimary, fontSize: 22, fontWeight: FontWeight.bold),
        titleMedium: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
        labelSmall: TextStyle(color: textSecondary, fontSize: 12),
      ),
      focusColor: focus.withValues(alpha: 0.15),
    );
  }
}
