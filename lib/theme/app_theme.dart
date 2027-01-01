import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Clothesly design tokens.
///
/// Direction: a daylit showroom. Off-white walls, a dark rail with clothes in
/// their real colours, white cards and pills that float with a soft shadow,
/// near-black for what matters and one warm orange for what's live.
/// Every value here is deliberate; screens must not hardcode colours.
class AppColors {
  // Walls & surfaces
  static const Color canvas = Color(0xFFF5F2ED); // the wall in daylight
  static const Color surface = Color(0xFFFFFFFF); // cards, pills, sheets
  static const Color surfaceDense = Color(0xE6FFFFFF); // frosted white floating over content
  static const Color surfaceMuted = Color(0xFFEFEBE4); // tracks, wells, picture backs
  static const Color hairline = Color(0x1416150F);
  static const Color solid = Color(0xFFFFFFFF);

  // Ink (text and icons), all measured on the wall and on white
  static const Color ink = Color(0xFF16150F);
  static const Color inkSecondary = Color(0xFF57534C);
  static const Color inkTertiary = Color(0xFF68645C);
  static const Color onInk = Color(0xFFFFFFFF); // text on black

  // Orange: small capitals, links, the live dot, a job done.
  static const Color accent = Color(0xFFB0410A); // dark enough for small text
  static const Color accentSoft = Color(0x1FF26B1D);
  static const Color glow = Color(0xFFF26B1D); // shapes only, never text on white

  // Semantic
  static const Color success = Color(0xFF1C7044);
  static const Color successTrack = Color(0xFF2F9A62);
  static const Color danger = Color(0xFFB3271E);
  static const Color dangerSoft = Color(0x14B3271E);
  static const Color cold = Color(0xFF2C6BA8);
  static const Color warm = Color(0xFFA85A0B);
  static const Color coldGlow = Color(0xFF7FB2E5); // charts
  static const Color warmGlow = Color(0xFFF59A4A);
  static const Color water = Color(0x3D6FA8DC); // rain filling a tile

  // The rail and what it is made of
  static const Color rail = Color(0xFF26221E);
  static const Color railLight = Color(0xFF6E655C);
  static const Color railShade = Color(0xFF0F0D0B);
  static const Color shadow = Color(0x1F3A2C22);
  static const Color shadowDeep = Color(0x333A2C22);

  /// Sheet barrier.
  static const Color scrim = Color(0x59201A14);
}

/// Soft shadows for things that float off the wall.
class Shadows {
  static const card = [
    BoxShadow(color: AppColors.shadow, blurRadius: 28, offset: Offset(0, 12)),
    BoxShadow(color: Color(0x0F3A2C22), blurRadius: 4, offset: Offset(0, 1)),
  ];
  static const float = [
    BoxShadow(color: AppColors.shadowDeep, blurRadius: 36, offset: Offset(0, 16)),
    BoxShadow(color: Color(0x143A2C22), blurRadius: 6, offset: Offset(0, 2)),
  ];
}

/// The kinds of weather the daylight can follow.
enum SceneKind { clear, cloudy, rain, snow, storm }

SceneKind sceneFor(String condition) {
  final c = condition.toLowerCase();
  if (_thunders(c)) return SceneKind.storm;
  if (_snows(c)) return SceneKind.snow;
  if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) return SceneKind.rain;
  if (c.contains('cloud') || c.contains('overcast') || _hazy.hasMatch(c)) return SceneKind.cloudy;
  return SceneKind.clear;
}

/// The daylight on the showroom wall for one kind of weather.
class Daylight {
  final bool sun; // falls through a window onto the wall
  final Color tint; // multiplied over the room
  const Daylight({this.sun = false, this.tint = const Color(0xFFFFFFFF)});

  static Daylight of(SceneKind kind) => switch (kind) {
        SceneKind.clear => const Daylight(sun: true),
        SceneKind.cloudy => const Daylight(),
        SceneKind.rain => const Daylight(tint: Color(0xFFEEEEEB)),
        SceneKind.snow => const Daylight(tint: Color(0xFFF3F8FD)),
        SceneKind.storm => const Daylight(tint: Color(0xFFDFDFDE)),
      };
}

IconData weatherIcon(String condition, {bool filled = true}) {
  final c = condition.toLowerCase();
  if (_thunders(c)) return CupertinoIcons.cloud_bolt_rain_fill;
  if (_snows(c)) return CupertinoIcons.cloud_snow_fill;
  if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) {
    return CupertinoIcons.cloud_rain_fill;
  }
  if (_hazy.hasMatch(c)) return CupertinoIcons.cloud_fog_fill;
  if (c.contains('partly')) return CupertinoIcons.cloud_sun_fill;
  if (c.contains('cloud') || c.contains('overcast')) return CupertinoIcons.cloud_fill;
  if (c == 'clear') return CupertinoIcons.moon_stars_fill; // by day the service says Sunny
  return CupertinoIcons.sun_max_fill;
}

/// Whether it gets you wet: showers of snow or ice pellets don't.
bool isRainy(String condition) {
  final c = condition.toLowerCase();
  return c.contains('rain') || c.contains('drizzle') || c.contains('sleet') || _thunders(c) || (c.contains('shower') && !_snows(c));
}

/// Whether rain or snow comes down while the sky is called this.
bool isWet(String condition) => isRainy(condition) || isSnowy(condition);
bool isSnowy(String condition) => _snows(condition.toLowerCase());

final _hazy = RegExp('fog|mist|haze|smoke|dust|sand|ash');
bool _thunders(String c) => c.contains('thunder') || (c.contains('storm') && !RegExp('snow|sand|dust').hasMatch(c));
bool _snows(String c) => c.contains('snow') || c.contains('sleet') || c.contains('ice') || c.contains('blizzard');

/// Temperatures arrive in Celsius; honour the user's unit preference.
String formatTemp(num? celsius, {bool useCelsius = true, bool showUnit = false}) {
  if (celsius == null) return '–';
  final v = useCelsius ? celsius : celsius * 9 / 5 + 32;
  return '${v.round()}°${showUnit ? (useCelsius ? 'C' : 'F') : ''}';
}

/// Wind arrives in km/h; people who read Fahrenheit read miles.
String formatWind(double kmh, {bool metric = true}) => metric ? '${kmh.round()} km/h' : '${(kmh / 1.609).round()} mph';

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

/// Motion. Interface moves are fast and interruptible; clothes on the rail are
/// physical: they turn and swing (see `Swing`).
class Motion {
  static const Duration press = Duration(milliseconds: 110);
  static const Duration quick = Duration(milliseconds: 180);
  static const Duration base = Duration(milliseconds: 260);
  static const Duration entrance = Duration(milliseconds: 520);
  static const Duration slow = Duration(milliseconds: 600);
  static const Duration stagger = Duration(milliseconds: 55); // between items arriving together
  static const Duration flip = Duration(milliseconds: 560);

  /// Things you let go of: quick, with a hint of overshoot.
  static const SpringDescription spring = SpringDescription(mass: 1, stiffness: 240, damping: 25);

  /// Something soft settling after it was moved: wobbles once or twice.
  static const SpringDescription jelly = SpringDescription(mass: 1, stiffness: 420, damping: 15);
  static const Curve pop = Cubic(0.34, 1.5, 0.64, 1);
  static const Curve out = Cubic(0.23, 1, 0.32, 1); // strong ease-out
  static const Curve inOut = Cubic(0.77, 0, 0.175, 1);
  static const Curve drawer = Cubic(0.32, 0.72, 0, 1); // iOS sheet curve

  /// Respect Reduce Motion: collapse movement to an instant change.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}

/// Type ramp: Hanken Grotesk, plain and even, so the clothes do the talking.
/// Tracking tightens as the size grows; [eyebrow] and [wordmark] open it up.
class AppText {
  static const String family = 'Hanken Grotesk';

  static TextStyle _s(double size, FontWeight w, double tracking, double height, Color c) =>
      TextStyle(fontFamily: family, fontSize: size, fontWeight: w, letterSpacing: tracking, height: height, color: c);

  static TextStyle hero({Color color = AppColors.ink, double size = 92}) =>
      _s(size, FontWeight.w600, -size * 0.045, 1.0, color);
  static TextStyle largeTitle({Color color = AppColors.ink}) => _s(34, FontWeight.w800, -1.1, 1.08, color);
  static TextStyle wordmark({Color color = AppColors.ink, double size = 17}) => _s(size, FontWeight.w700, size * 0.34, 1.1, color);
  static TextStyle figure({Color color = AppColors.ink}) =>
      _s(34, FontWeight.w700, -1.2, 1.1, color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  static TextStyle display({Color color = AppColors.ink}) => _s(32, FontWeight.w800, -1.1, 1.1, color);
  static TextStyle title1({Color color = AppColors.ink}) => _s(27, FontWeight.w800, -0.8, 1.16, color);
  static TextStyle title2({Color color = AppColors.ink}) => _s(22, FontWeight.w700, -0.55, 1.2, color);
  static TextStyle title3({Color color = AppColors.ink}) => _s(19, FontWeight.w700, -0.35, 1.25, color);
  static TextStyle headline({Color color = AppColors.ink}) => _s(17, FontWeight.w700, -0.25, 1.3, color);
  static TextStyle body({Color color = AppColors.ink, FontWeight weight = FontWeight.w400}) =>
      _s(16, weight, -0.1, 1.42, color);
  static TextStyle callout({Color color = AppColors.ink, FontWeight weight = FontWeight.w400}) =>
      _s(15, weight, -0.1, 1.35, color);
  static TextStyle subhead({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w400}) =>
      _s(14, weight, 0, 1.38, color);
  static TextStyle footnote({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w400}) =>
      _s(13, weight, 0, 1.38, color);
  static TextStyle caption({Color color = AppColors.inkSecondary, FontWeight weight = FontWeight.w500}) =>
      _s(12, weight, 0.1, 1.3, color);

  /// Small orange capitals above a heading. Pass the words in capitals.
  static TextStyle eyebrow({Color color = AppColors.accent}) => _s(12, FontWeight.w700, 1.7, 1.3, color);
  static TextStyle tabLabel({Color color = AppColors.inkSecondary, bool selected = false}) =>
      _s(11, selected ? FontWeight.w700 : FontWeight.w600, 0, 1.2, color);
  static TextStyle numeric({Color color = AppColors.ink, double size = 17, FontWeight weight = FontWeight.w700}) =>
      _s(size, weight, -0.3, 1.2, color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

class AppTheme {
  /// Dark icons on see-through system bars, so the wall reaches every edge.
  /// `SystemUiOverlayStyle.dark` alone paints Android's navigation bar black.
  static const systemBars = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  static ThemeData get theme {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.accent,
      onPrimary: AppColors.onInk,
      secondary: AppColors.accent,
      onSecondary: AppColors.onInk,
      error: AppColors.danger,
      onError: AppColors.onInk,
      surface: AppColors.solid,
      onSurface: AppColors.ink,
      surfaceContainerHighest: AppColors.surfaceMuted,
      outline: AppColors.hairline,
      outlineVariant: AppColors.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppText.family,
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
        contentTextStyle: AppText.callout(color: AppColors.onInk, weight: FontWeight.w600),
        actionTextColor: AppColors.warmGlow,
        shape: const StadiumBorder(),
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.hairline, thickness: 0.5, space: 0.5),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      }),
      appBarTheme: const AppBarTheme(
        systemOverlayStyle: systemBars,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }
}
