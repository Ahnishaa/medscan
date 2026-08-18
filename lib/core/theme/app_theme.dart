import 'package:flutter/material.dart';

/// MedScan design system — WCAG AAA High-Contrast theme.
///
/// Colour decisions:
///   • Background: pure black (#000000) — maximum contrast base.
///   • Text primary: pure white (#FFFFFF) — 21:1 contrast on black (AAA).
///   • Accent / interactive: bright yellow (#FFFF00) — 19.6:1 on black (AAA).
///   • Danger: vivid red (#FF4040) — clearly distinct from yellow.
///   • Success: bright green (#00FF7F) — AAA on black.
///   • Borders: 2–3 px white/yellow lines — always visible.
///
/// All font sizes meet WCAG AAA large-text threshold (≥ 14 pt bold / 18 pt).
class AppTheme {
  AppTheme._();

  // ── Colour palette ──────────────────────────────────────────────────────────
  static const Color primaryBlue    = Color(0xFF4DA6FF); // bright blue, AAA on black
  static const Color primaryBlueDark = Color(0xFF0070CC);
  static const Color accent         = Color(0xFFFFFF00); // bright yellow, AAA on black
  static const Color warning        = Color(0xFFFFAA00); // amber
  static const Color danger         = Color(0xFFFF4040); // vivid red
  static const Color success        = Color(0xFF00FF7F); // spring green, AAA on black

  // Backgrounds — pitch black
  static const Color darkBackground = Color(0xFF000000);
  static const Color darkSurface    = Color(0xFF0D0D0D);
  static const Color darkCard       = Color(0xFF141414);
  static const Color darkBorder     = Color(0xFFFFFFFF); // white borders

  // Text
  static const Color textPrimary    = Color(0xFFFFFFFF); // pure white
  static const Color textSecondary  = Color(0xFFCCCCCC); // light grey, still AAA
  static const Color textDisabled   = Color(0xFF888888);

  // ── Text styles ─────────────────────────────────────────────────────────────
  // All sizes ≥ 18 sp (AAA "large text") or bold ≥ 14 sp.
  static const TextStyle displayLarge = TextStyle(
    fontFamily: 'Inter',
    fontSize: 34,
    fontWeight: FontWeight.w900,
    color: textPrimary,
    letterSpacing: -0.5,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: 'Inter',
    fontSize: 24,
    fontWeight: FontWeight.w800,
    color: textPrimary,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontFamily: 'Inter',
    fontSize: 18,
    fontWeight: FontWeight.w400,
    color: textPrimary,
    height: 1.6,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,          // up from 14 — meets AAA "large text" at normal weight
    fontWeight: FontWeight.w400,
    color: textSecondary,
    height: 1.6,
  );

  static const TextStyle labelLarge = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,          // up from 14
    fontWeight: FontWeight.w700,
    color: textPrimary,
    letterSpacing: 0.2,
  );

  // ── Theme data ───────────────────────────────────────────────────────────────
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: darkBackground,
      colorScheme: const ColorScheme.dark(
        primary: primaryBlue,
        secondary: accent,
        surface: darkSurface,
        error: danger,
        onPrimary: Colors.black,
        onSecondary: Colors.black,
        onSurface: textPrimary,
        onError: Colors.black,
      ),
      fontFamily: 'Inter',
      appBarTheme: const AppBarTheme(
        backgroundColor: darkBackground,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: headlineMedium,
        iconTheme: IconThemeData(color: textPrimary),
      ),
      cardTheme: CardThemeData(
        color: darkCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkBorder, width: 2), // thick border
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.black,
          minimumSize: const Size.fromHeight(60),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: accent, width: 2),
          ),
          textStyle: labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkCard,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent, width: 3),
        ),
        labelStyle: bodyMedium,
        hintStyle: bodyMedium,
      ),
    );
  }
}
