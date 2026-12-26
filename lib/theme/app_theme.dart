import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Clothesly design tokens.
///
/// Direction: foggy glass. Every screen sits on a fogged window with the
/// weather behind it (see `FoggyWindow`): a dark dusk scene, white rounded
/// type set straight on the glass, and smoky glass panels with a light rim.
/// Every value here is deliberate; screens must not hardcode colours.
class AppColors {
  // Window & surfaces
  static const Color canvas = Color(0xFF141A2C); // behind the window while it loads
  static const Color surface = Color(0x66465264); // smoky glass panel
  static const Color surfaceDeep = Color(0x991F2839); // glass that bends content behind it; wells in a panel
  static const Color surfaceDense = Color(0xB31F2839); // the same where light can't be bent
  static const Color surfaceMuted = Color(0x33A9B7CE); // tracks, placeholders
  static const Color hairline = Color(0x38FFFFFF);

  /// Sheets, and the stand-in for glass when Increase Contrast is on.
  static const Color solid = Color(0xFF1B2336);

  // Ink (text and icons), all measured against the brightest the window gets
  static const Color ink = Color(0xFFF7F8FB);
  static const Color inkSecondary = Color(0xFFDCE1EA);
  static const Color inkTertiary = Color(0xFFC9D0DC);
  static const Color onInk = Color(0xFF141A2C); // text on a filled white button

  // Accent (evening blue): selection, links, focus.
  static const Color accent = Color(0xFFADC6FF);
  static const Color accentSoft = Color(0x3D8FB1F5);

  // Semantic
  static const Color success = Color(0xFF8FE0B4);
  static const Color successTrack = Color(0xFF3E9B6C);
  static const Color danger = Color(0xFFFFB9B2);
  static const Color dangerSoft = Color(0x994A1C22);
  static const Color cold = Color(0xFF9CC4FF);
  static const Color warm = Color(0xFFFFC772); // the lantern
  static const Color marker = Color(0xFFFF5A5F); // "you are here" on the timeline

  // The clothesline: rope, pegs, garment cards and care labels
  static const Color rope = Color(0xFFE9DFC9);
  static const Color ropeShade = Color(0xFF9C8C6C);
  static const Color peg = Color(0xFFE0B77E);
  static const Color pegShade = Color(0xFFA87B45);
  static const Color label = Color(0xFFF4EEE2);
  static const Color onLabel = Color(0xFF26222B);
  static const Color onLabelSecondary = Color(0xFF4C4752);
  static const Color tintCool = Color(0xFFC4D2E4); // cards for white and pale grey pieces
  static const Color tintWarm = Color(0xFFDDCDBB); // cards for black and grey pieces
  static const Color shadow = Color(0x66060A16);
  static const Color water = Color(0x4D5E8FE0); // rain filling a tile

  /// Photo legibility scrim and sheet barrier.
  static const Color scrim = Color(0x8C05080F);
}

/// The kinds of weather the window can show.
enum SceneKind { clear, cloudy, rain, snow, storm }

SceneKind sceneFor(String condition) {
  final c = condition.toLowerCase();
  if (c.contains('thunder') || c.contains('storm')) return SceneKind.storm;
  if (c.contains('snow') || c.contains('sleet') || c.contains('ice') || c.contains('blizzard')) return SceneKind.snow;
  if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) return SceneKind.rain;
  if (c.contains('cloud') || c.contains('overcast') || c.contains('mist') || c.contains('fog') || c.contains('haze')) {
    return SceneKind.cloudy;
  }
  return SceneKind.clear;
}

/// Palette and glass settings for one [SceneKind].
class Sky {
  final List<Color> colors; // top of the sky to the horizon
  final Color cloud, glow, mist, foliage, leafLight, stone, lamp, haze;
  final double drops; // share of columns with a sliding drop
  final double frost; // 0 none, 1 frozen edges

  const Sky({
    required this.colors,
    required this.cloud,
    required this.glow,
    required this.mist,
    this.foliage = const Color(0xFF10291C),
    this.leafLight = const Color(0xFF3C7A3E),
    this.stone = const Color(0xFF76718C),
    this.lamp = const Color(0xFFFFA63D),
    this.haze = const Color(0x178C9CC0),
    required this.drops,
    this.frost = 0,
  });

  static const _skies = {
    SceneKind.clear: Sky(
      colors: [Color(0xFF14295A), Color(0xFF2B4A86), Color(0xFF8A6C8C)],
      cloud: Color(0xFF6F7FB0),
      glow: Color(0xE6F29A6B),
      mist: Color(0xFF7D8DB8),
      leafLight: Color(0xFF57924A),
      drops: 0.16,
    ),
    SceneKind.cloudy: Sky(
      colors: [Color(0xFF1B2344), Color(0xFF303963), Color(0xFF55557C)],
      cloud: Color(0xFF5D6590),
      glow: Color(0xCCD98A8C),
      mist: Color(0xFF6D7BA6),
      drops: 0.36,
    ),
    SceneKind.rain: Sky(
      colors: [Color(0xFF172236), Color(0xFF293A54), Color(0xFF46586F)],
      cloud: Color(0xFF4F6078),
      glow: Color(0x668BA0B8),
      mist: Color(0xFF66798F),
      leafLight: Color(0xFF2F6B45),
      drops: 0.78,
    ),
    SceneKind.snow: Sky(
      colors: [Color(0xFF2A3A5C), Color(0xFF4B6085), Color(0xFF7D90AE)],
      cloud: Color(0xFF8396B4),
      glow: Color(0x99D9C3CF),
      mist: Color(0xFF93A5C2),
      foliage: Color(0xFF2B3B52),
      leafLight: Color(0xFFB9C9DD),
      stone: Color(0xFFA9B6CA),
      drops: 0.10,
      frost: 1,
    ),
    SceneKind.storm: Sky(
      colors: [Color(0xFF10141F), Color(0xFF232A3D), Color(0xFF3D4560)],
      cloud: Color(0xFF39415A),
      glow: Color(0x80708AC0),
      mist: Color(0xFF4C5772),
      leafLight: Color(0xFF28563A),
      drops: 0.95,
    ),
  };

  static Sky of(SceneKind kind) => _skies[kind]!;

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

/// Motion. Interface moves are fast and interruptible; things on the
/// clothesline are physical and swing (see `Swing`).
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

  /// Glass settling after it was pressed: wobbles once or twice.
  static const SpringDescription jelly = SpringDescription(mass: 1, stiffness: 420, damping: 15);
  static const Curve pop = Cubic(0.34, 1.5, 0.64, 1);
  static const Curve out = Cubic(0.23, 1, 0.32, 1); // strong ease-out
  static const Curve inOut = Cubic(0.77, 0, 0.175, 1);
  static const Curve drawer = Cubic(0.32, 0.72, 0, 1); // iOS sheet curve

  /// Respect Reduce Motion: collapse movement to an instant change.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}

/// Type ramp: Rubik, whose rounded corners suit letters set on wet glass.
/// Tracking tightens as the size grows and is neutral for body text.
class AppText {
  static const String family = 'Rubik';

  static TextStyle _s(double size, FontWeight w, double tracking, double height, Color c) =>
      TextStyle(
        fontFamily: family,
        fontVariations: [FontVariation.weight(w.value.toDouble())], // one variable font file
        fontSize: size,
        fontWeight: w,
        letterSpacing: tracking,
        height: height,
        color: c,
      );

  static TextStyle hero({Color color = AppColors.ink, double size = 92}) =>
      _s(size, FontWeight.w400, -size * 0.03, 1.0, color);
  static TextStyle largeTitle({Color color = AppColors.ink}) =>
      _s(34, FontWeight.w600, -0.6, 1.12, color);
  static TextStyle wordmark({Color color = AppColors.ink}) => _s(60, FontWeight.w700, 0, 1.1, color);
  static TextStyle figure({Color color = AppColors.ink}) => _s(34, FontWeight.w500, -1, 1.1, color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  static TextStyle display({Color color = AppColors.ink}) => _s(32, FontWeight.w600, -0.7, 1.14, color);
  static TextStyle title1({Color color = AppColors.ink}) => _s(28, FontWeight.w500, -0.3, 1.24, color);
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
  /// Light icons on see-through system bars, so the window reaches every edge.
  /// `SystemUiOverlayStyle.light` alone paints Android's navigation bar black.
  static const systemBars = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );

  static ThemeData get theme {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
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
        backgroundColor: AppColors.solid,
        contentTextStyle: AppText.callout(),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: const BorderSide(color: AppColors.hairline),
        ),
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
