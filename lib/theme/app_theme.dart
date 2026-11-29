import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Clothesly design tokens.
///
/// Direction: calm, iOS-native. A warm paper canvas, ink text, one clay
/// accent, and weather-tinted skies that the Liquid Glass chrome floats over.
/// Every value here is deliberate; screens must not hardcode colours.
class AppColors {
  // Canvas & surfaces
  static const Color canvas = Color(0xFFF3F1ED);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFECE9E3);
  static const Color hairline = Color(0xFFE2DED6);

  // Ink (text)
  static const Color ink = Color(0xFF15171C);
  static const Color inkSecondary = Color(0xFF5D6168);
  static const Color inkTertiary = Color(0xFF71757C); // 4.6:1 on surface: safe for small text

  // Accent (clay) — used sparingly: selection, links, one highlight per screen.
  static const Color accent = Color(0xFFA3461F); // 5.4:1 on canvas, 5.0:1 on accentSoft
  static const Color accentSoft = Color(0xFFF6E5DB);

  // Semantic
  static const Color success = Color(0xFF2F7D5B);
  static const Color danger = Color(0xFFC0362C);
  static const Color cold = Color(0xFF3A74BE);
  static const Color warm = Color(0xFFD27A22);
  static const Color rain = Color(0xFF3B6FB6);

  /// Photo legibility scrim and sheet barrier.
  static const Color scrim = Color(0x66000000);
}

/// Skies behind the weather heroes. One gradient per condition family.
class Sky {
  final List<Color> colors;
  final bool dark; // whether text on top should be light
  const Sky(this.colors, {this.dark = true});

  /// Text on this sky. Every stop keeps white text at >= 4.5:1 (snow uses ink).
  Color get fg => dark ? Colors.white : AppColors.ink;

  static const clear = Sky([Color(0xFF2B64A8), Color(0xFF3D74B6), Color(0xFF4A7FBF)]);
  static const cloudy = Sky([Color(0xFF4E5D72), Color(0xFF5A697E), Color(0xFF647387)]);
  static const rain = Sky([Color(0xFF2E3D55), Color(0xFF4A5F7D), Color(0xFF5B6F8C)]);
  static const snow = Sky([Color(0xFF8FA6C2), Color(0xFFBFCFE0), Color(0xFFEDF2F7)], dark: false);
  static const storm = Sky([Color(0xFF1E2433), Color(0xFF363F56), Color(0xFF4B5670)]);

  static Sky of(String condition) {
    final c = condition.toLowerCase();
    if (c.contains('thunder') || c.contains('storm')) return storm;
    if (c.contains('snow') || c.contains('sleet') || c.contains('ice')) return snow;
    if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) return rain;
    if (c.contains('cloud') || c.contains('overcast') || c.contains('mist') || c.contains('fog')) {
      return cloudy;
    }
    return clear;
  }

  Gradient get gradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      );
}

IconData weatherIcon(String condition, {bool filled = true}) {
  final c = condition.toLowerCase();
  if (c.contains('thunder') || c.contains('storm')) return CupertinoIcons.cloud_bolt_rain_fill;
  if (c.contains('snow') || c.contains('sleet')) return CupertinoIcons.cloud_snow_fill;
  if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) {
    return CupertinoIcons.cloud_rain_fill;
  }
  if (c.contains('fog') || c.contains('mist')) return CupertinoIcons.cloud_fog_fill;
  if (c.contains('partly')) return CupertinoIcons.cloud_sun_fill;
  if (c.contains('cloud') || c.contains('overcast')) return CupertinoIcons.cloud_fill;
  return CupertinoIcons.sun_max_fill;
}

Color weatherTint(String condition) {
  final c = condition.toLowerCase();
  if (c.contains('rain') || c.contains('drizzle') || c.contains('shower') || c.contains('storm')) {
    return AppColors.rain;
  }
  if (c.contains('cloud') || c.contains('overcast') || c.contains('fog') || c.contains('mist')) {
    return AppColors.inkSecondary;
  }
  if (c.contains('snow')) return AppColors.cold;
  return AppColors.warm;
}

bool isRainy(String condition) {
  final c = condition.toLowerCase();
  return c.contains('rain') || c.contains('drizzle') || c.contains('shower') || c.contains('storm');
}

/// Temperatures arrive in Celsius; honour the user's unit preference.
String formatTemp(num? celsius, {bool useCelsius = true, bool showUnit = false}) {
  if (celsius == null) return '–';
  final v = useCelsius ? celsius : celsius * 9 / 5 + 32;
  return '${v.round()}°${showUnit ? (useCelsius ? 'C' : 'F') : ''}';
}

/// Spacing scale (4pt grid).
class Space {
  static const double xxs = 2, xs = 4, sm = 8, md = 12, lg = 16, xl = 20, xxl = 24, xxxl = 32;
  static const double gutter = 20; // screen side margin
}

/// Corner radii. Concentric: inner radius = outer radius − padding.
class Radii {
  static const double xs = 6, tile = 8, sm = 10, md = 14, lg = 20, xl = 28;
  static const double pill = 999;
}

/// Motion. Critically damped, fast, interruptible.
class Motion {
  static const Duration press = Duration(milliseconds: 110);
  static const Duration quick = Duration(milliseconds: 180);
  static const Duration base = Duration(milliseconds: 260);
  static const Duration entrance = Duration(milliseconds: 520);
  static const Duration slow = Duration(milliseconds: 600);
  static const Curve out = Cubic(0.23, 1, 0.32, 1); // strong ease-out
  static const Curve inOut = Cubic(0.77, 0, 0.175, 1);
  static const Curve drawer = Cubic(0.32, 0.72, 0, 1); // iOS sheet curve

  /// Respect Reduce Motion: collapse movement to an instant change.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}

/// Type ramp — system font (SF Pro on iOS) with size-specific tracking:
/// tighter as it grows, neutral for body.
class AppText {
  static TextStyle _s(double size, FontWeight w, double tracking, double height, Color c) =>
      TextStyle(
        fontSize: size,
        fontWeight: w,
        letterSpacing: tracking,
        height: height,
        color: c,
      );

  static TextStyle hero({Color color = AppColors.ink, double size = 88}) =>
      _s(size, FontWeight.w200, -size * 0.045, 1.0, color);
  static TextStyle largeTitle({Color color = AppColors.ink}) =>
      _s(34, FontWeight.w700, -0.9, 1.12, color);
  static TextStyle title1({Color color = AppColors.ink}) => _s(28, FontWeight.w700, -0.6, 1.15, color);
  static TextStyle title2({Color color = AppColors.ink}) => _s(22, FontWeight.w600, -0.4, 1.2, color);
  static TextStyle title3({Color color = AppColors.ink}) => _s(19, FontWeight.w600, -0.3, 1.25, color);
  static TextStyle headline({Color color = AppColors.ink}) =>
      _s(17, FontWeight.w600, -0.2, 1.3, color);
  static TextStyle body({Color color = AppColors.ink, FontWeight weight = FontWeight.w400}) =>
      _s(16, weight, -0.15, 1.4, color);
  static TextStyle callout({Color color = AppColors.ink, FontWeight weight = FontWeight.w400}) =>
      _s(15, weight, -0.1, 1.35, color);
  static TextStyle subhead({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w400}) =>
      _s(14, weight, -0.05, 1.35, color);
  static TextStyle footnote({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w400}) =>
      _s(13, weight, 0, 1.35, color);
  static TextStyle caption({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w500}) =>
      _s(12, weight, 0.1, 1.3, color);
  static TextStyle overline({Color color = AppColors.inkSecondary, double size = 12}) =>
      _s(size, FontWeight.w600, 0.6, 1.3, color);
  static TextStyle tabLabel({Color color = AppColors.inkSecondary, bool selected = false}) =>
      _s(11, selected ? FontWeight.w600 : FontWeight.w500, 0.1, 1.2, color);
  static TextStyle numeric({Color color = AppColors.ink, double size = 17, FontWeight weight = FontWeight.w600}) =>
      _s(size, weight, -0.2, 1.2, color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

class AppTheme {
  static ThemeData get theme {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.ink,
      onPrimary: Colors.white,
      secondary: AppColors.accent,
      onSecondary: Colors.white,
      error: AppColors.danger,
      onError: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      surfaceContainerHighest: AppColors.surfaceMuted,
      outline: AppColors.hairline,
      outlineVariant: AppColors.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      splashFactory: NoSplash.splashFactory, // feedback comes from press-scale, not ink ripples
      highlightColor: Colors.transparent,
      platform: TargetPlatform.iOS,
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppColors.accent,
        selectionColor: AppColors.accentSoft,
        selectionHandleColor: AppColors.accent,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.ink),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: AppText.callout(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.hairline, thickness: 0.5, space: 0.5),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      }),
      appBarTheme: const AppBarTheme(
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }
}
