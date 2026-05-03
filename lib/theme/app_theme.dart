import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // Primary brand colors
  static const Color primary = Color(0xFF8A5100);
  static const Color primaryContainer = Color(0xFFFF9900);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onPrimaryContainer = Color(0xFF653A00);

  // Surface colors
  static const Color surface = Color(0xFFF7FAFA);
  static const Color surfaceContainer = Color(0xFFEBEEEE);
  static const Color surfaceContainerLow = Color(0xFFF1F4F4);
  static const Color surfaceContainerHigh = Color(0xFFE6E9E9);
  static const Color surfaceContainerHighest = Color(0xFFE0E3E3);
  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceDim = Color(0xFFD7DBDB);
  static const Color surfaceBright = Color(0xFFF7FAFA);
  static const Color surfaceVariant = Color(0xFFE0E3E3);

  // On-surface colors
  static const Color onSurface = Color(0xFF181C1D);
  static const Color onSurfaceVariant = Color(0xFF554434);
  static const Color onBackground = Color(0xFF181C1D);

  // Secondary
  static const Color secondary = Color(0xFF535F70);
  static const Color secondaryContainer = Color(0xFFD4E1F5);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color onSecondaryContainer = Color(0xFF576474);

  // Tertiary
  static const Color tertiary = Color(0xFF595F68);
  static const Color tertiaryContainer = Color(0xFFACB2BD);
  static const Color onTertiary = Color(0xFFFFFFFF);
  static const Color onTertiaryContainer = Color(0xFF3F454E);

  // Background / scaffold
  static const Color background = Color(0xFFF7FAFA);
  static const Color scaffoldBg = Color(0xFFEAEDED);

  // Outline
  static const Color outline = Color(0xFF887361);
  static const Color outlineVariant = Color(0xFFDBC2AD);

  // Error
  static const Color error = Color(0xFFBA1A1A);
  static const Color errorContainer = Color(0xFFFFDAD6);
  static const Color onError = Color(0xFFFFFFFF);
  static const Color onErrorContainer = Color(0xFF93000A);

  // App-specific
  static const Color appBarBg = Color(0xFF232F3E);
  static const Color orange = Color(0xFFFF9900);
  static const Color cardBorder = Color(0xFFD5D9D9);
  static const Color inputBorder = Color(0xFF888C8C);
  static const Color linkColor = Color(0xFF0066C0);
  static const Color divider = Color(0xFFE7E7E7);
  static const Color teal = Color(0xFF007185);
  static const Color alertBg = Color(0xFFFEF5F1);
  static const Color alertBorder = Color(0xFFF5C0B8);
}

class AppTheme {
  static ThemeData get theme {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: const ColorScheme(
        brightness: Brightness.light,
        primary: AppColors.primary,
        onPrimary: AppColors.onPrimary,
        primaryContainer: AppColors.primaryContainer,
        onPrimaryContainer: AppColors.onPrimaryContainer,
        secondary: AppColors.secondary,
        onSecondary: AppColors.onSecondary,
        secondaryContainer: AppColors.secondaryContainer,
        onSecondaryContainer: AppColors.onSecondaryContainer,
        tertiary: AppColors.tertiary,
        onTertiary: AppColors.onTertiary,
        tertiaryContainer: AppColors.tertiaryContainer,
        onTertiaryContainer: AppColors.onTertiaryContainer,
        error: AppColors.error,
        onError: AppColors.onError,
        errorContainer: AppColors.errorContainer,
        onErrorContainer: AppColors.onErrorContainer,
        surface: AppColors.surface,
        onSurface: AppColors.onSurface,
        surfaceContainerHighest: AppColors.surfaceContainerHighest,
        outline: AppColors.outline,
        outlineVariant: AppColors.outlineVariant,
      ),
      scaffoldBackgroundColor: AppColors.scaffoldBg,
      fontFamily: GoogleFonts.inter().fontFamily,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.appBarBg,
        foregroundColor: Colors.white,
        elevation: 0,
        titleTextStyle: GoogleFonts.inter(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.5,
        ),
      ),
    );
    return base;
  }
}

// Text style helpers
TextStyle headlineLg({Color color = AppColors.onSurface}) =>
    GoogleFonts.inter(fontSize: 24, fontWeight: FontWeight.w700, color: color, height: 1.33);

TextStyle headlineMd({Color color = AppColors.onSurface}) =>
    GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: color, height: 1.33);

TextStyle bodyMd({Color color = AppColors.onSurface, FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.inter(fontSize: 14, fontWeight: weight, color: color, height: 1.43);

TextStyle bodySm({Color color = AppColors.onSurface, FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.inter(fontSize: 12, fontWeight: weight, color: color, height: 1.33);

TextStyle labelBold({Color color = AppColors.onSurface, FontWeight weight = FontWeight.w700}) =>
    GoogleFonts.inter(fontSize: 12, fontWeight: weight, color: color, height: 1.33);

TextStyle labelCaps({Color color = AppColors.secondary}) =>
    GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color,
        letterSpacing: 0.55,
        height: 1.27);
