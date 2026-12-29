import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Moksha visual system — dark maroon background, warm cream text,
/// gold accents, red for Lagna / active indicators. Matches the
/// artboards in the Moksha v2 Canva artifact (Real* screens).
///
/// The legacy purple/gold names are kept so existing screens don't
/// explode on recompile; the VALUES behind them are new. A screen
/// that writes `AppColors.purpleAccent` now paints in gold, which
/// is the right call site-by-site because every CTA in the artifact
/// is gold. Where a screen needs the maroon or red specifically,
/// use the explicit names (`maroon`, `maroonDeep`, `red`).
class AppColors {
  // Background
  static const Color background = Color(0xFF180C16); // deep maroon
  static const Color maroon = Color(0xFF180C16);
  static const Color maroonDeep = Color(0xFF180C16);
  static const Color maroonLift = Color(0xFF2C1522); // radial centre

  // Cards / panels
  static const Color surface = Color(0xFF25141F);
  static const Color surfaceLight = Color(0xFF321D2A);
  static const Color card = Color(0xFF25141F);
  static const Color cardLift = Color(0xFF321D2A);

  // Accent gold scale
  static const Color gold = Color(0xFFD4A574);
  static const Color goldLight = Color(0xFFF0D3A4);
  static const Color goldSoft = Color(0xFF8A6E4F);

  // Alias legacy "purple*" to gold so existing screens read as gold
  // without a sweeping rename. They aren't purple any more.
  static const Color purpleAccent = gold;
  static const Color purpleGlow = goldLight;
  static const Color purpleLight = goldLight;
  static const Color purpleSoft = goldSoft;

  // Red (Lagna cell, active indicator, strong CTA)
  static const Color red = Color(0xFFD9472B);
  static const Color redSoft = Color(0xFFF2937A);

  // Text
  static const Color textPrimary = Color(0xFFF7ECDD);
  static const Color textSecondary = Color(0xFFC4AFAA);
  static const Color textMuted = Color(0xFF8A7A72);

  // Divider — matches the artifact's rgba(212,165,116,0.22)
  static const Color divider = Color(0x38D4A574);

  // Chat / state
  static const Color userBubble = Color(0xFFD4A574);
  static const Color aiBubble = Color(0xFF25141F);
  static const Color error = Color(0xFFD9472B);
  static const Color success = Color(0xFF8FB07A);

  // Text sitting on top of a gold button — the artifact uses this
  // dark maroon rather than white for contrast.
  static const Color onGold = Color(0xFF2A1018);
}

/// Typography helpers.
///
/// - `AppTypography.hindi(base)` applies Tiro Devanagari Hindi (as
///   before) for Devanagari conjuncts.
/// - `AppTypography.serif(base)` applies Instrument Serif — the
///   heading face in the Moksha v2 artifact. Use it anywhere the
///   HTML mockups write `font-family: 'Instrument Serif'`.
///   The italic variant is available via `TextStyle(fontStyle: italic)`
///   — Google Fonts handles the variant pick.
class AppTypography {
  static TextStyle hindi(TextStyle base) =>
      GoogleFonts.tiroDevanagariHindi(textStyle: base);

  static TextStyle serif(TextStyle base) =>
      GoogleFonts.instrumentSerif(textStyle: base);
}

/// The maroon background used across every "real" screen. A radial
/// lift near the top of the page over a flat maroon. Wrap a
/// Scaffold body in it instead of a bare colour.
class MokshaBackground extends StatelessWidget {
  const MokshaBackground({
    super.key,
    required this.child,
    this.highlightTop = 210,
  });

  final Widget child;

  /// y-position of the radial lift's centre, from the top. The
  /// artifact varies this (170 on Home, 210 on Welcome, 270 on
  /// Kundli) to put the warm patch roughly where the eye lands.
  final double highlightTop;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.maroon,
        gradient: RadialGradient(
          center: Alignment(0, -1 + (highlightTop / 422)),
          radius: 0.8,
          colors: const [AppColors.maroonLift, AppColors.maroon],
        ),
      ),
      child: child,
    );
  }
}

class AppTheme {
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.gold,
        secondary: AppColors.goldLight,
        surface: AppColors.surface,
        error: AppColors.error,
      ),
      textTheme: GoogleFonts.interTextTheme(
        const TextTheme(
          displayLarge: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.5,
          ),
          displayMedium: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
            letterSpacing: -0.3,
          ),
          titleLarge: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: AppColors.textPrimary,
          ),
          bodyLarge: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w400,
            color: AppColors.textPrimary,
            height: 1.5,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w400,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: AppColors.textMuted,
          ),
          labelLarge: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.onGold,
            letterSpacing: 0.3,
          ),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        iconTheme: IconThemeData(color: AppColors.goldLight),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 15),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.onGold,
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.symmetric(vertical: 6),
      ),
    );
  }
}
