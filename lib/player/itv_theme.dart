import 'package:flutter/material.dart';

/// Design tokens copied from the web player (open-itvt/web-player, src/styles.css).
/// Default accent is iTVT blue; pass the iVOD red (0xFFA81414) for the red variant.
class ItvTheme {
  final Color accentStrong; // fills, LIVE badge, seek fill
  final Color accent; // lighter accent (selection borders)
  final Color accentSoft; // selected row background (alpha .12–.2)
  final Color accentText; // accent used for text on dark
  const ItvTheme({
    required this.accentStrong,
    required this.accent,
    required this.accentSoft,
    required this.accentText,
  });

  static const blue = ItvTheme(
    accentStrong: Color(0xFF2563EB),
    accent: Color(0xFF3B82F6),
    accentSoft: Color(0x1F3B82F6),
    accentText: Color(0xFF93C5FD),
  );

  /// Same derivation as the web player's `accentVars()`: mix with white for the light shades.
  factory ItvTheme.fromAccent(Color base) {
    Color mix(double t) => Color.fromARGB(
          255,
          ((base.r + (1 - base.r) * t) * 255).round(),
          ((base.g + (1 - base.g) * t) * 255).round(),
          ((base.b + (1 - base.b) * t) * 255).round(),
        );
    return ItvTheme(
      accentStrong: base,
      accent: mix(0.2),
      accentSoft: base.withValues(alpha: 0.2),
      accentText: mix(0.5),
    );
  }

  static const panel = Color(0xFF15161A);
  static const panelBg = Color(0xF2111216);
  static const line = Color(0x1AFFFFFF);
  static const muted = Color(0xFF9CA3AF);
  static const dim = Color(0xFF7C8492); // latency / "za live" text
  static const trackInactive = Color(0x29FFFFFF);
}
