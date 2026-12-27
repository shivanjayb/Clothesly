import 'package:flutter/painting.dart';

import 'style_profile.dart';

/// A clothing colour, described the way colour theory uses it.
class StyleColor {
  final String name;
  final Color color;
  final double warmth; // -1 cool, 0 neutral, 1 warm
  final bool dressy; // at home in an office or at a wedding
  final bool base; // quiet enough for trousers
  const StyleColor(this.name, this.color, this.warmth, {this.dressy = false, this.base = false});
}

const styleColors = [
  StyleColor('Navy', Color(0xFF2C3E6B), -0.3, dressy: true, base: true),
  StyleColor('Charcoal', Color(0xFF43464F), -0.2, dressy: true, base: true),
  StyleColor('Black', Color(0xFF2B2D38), -0.4, dressy: true, base: true),
  StyleColor('White', Color(0xFFF1F0EC), -0.4, dressy: true),
  StyleColor('Powder blue', Color(0xFFA9C4E4), -0.8, dressy: true),
  StyleColor('Cobalt', Color(0xFF2F56B8), -0.8),
  StyleColor('Emerald', Color(0xFF1F8A63), -0.4, dressy: true),
  StyleColor('Lavender', Color(0xFFB9A7DA), -0.8),
  StyleColor('Plum', Color(0xFF6B3A63), -0.6, dressy: true),
  StyleColor('Rose', Color(0xFFCF7F97), -0.5),
  StyleColor('Burgundy', Color(0xFF7A2E3C), 0.0, dressy: true),
  StyleColor('Teal', Color(0xFF26737A), 0.1, dressy: true),
  StyleColor('Sage', Color(0xFF93A588), 0.2),
  StyleColor('Stone', Color(0xFFCFC6B6), 0.1, dressy: true, base: true),
  StyleColor('Cream', Color(0xFFEBDFC6), 0.7, dressy: true, base: true),
  StyleColor('Camel', Color(0xFFBF9566), 0.8, dressy: true, base: true),
  StyleColor('Olive', Color(0xFF7A7D45), 0.8, base: true),
  StyleColor('Chocolate', Color(0xFF5F4030), 0.7, dressy: true, base: true),
  StyleColor('Mustard', Color(0xFFD0A02F), 1.0),
  StyleColor('Rust', Color(0xFFB2542F), 1.0),
  StyleColor('Coral', Color(0xFFE9836B), 0.7),
];

StyleColor? styleColorIn(String words) {
  final w = words.toLowerCase();
  for (final c in styleColors) {
    if (w.contains(c.name.toLowerCase())) return c;
  }
  return null;
}

/// The colours that suit someone, best first, and a few to keep off the face.
class Palette {
  final List<StyleColor> wear, avoid;
  final String why;
  const Palette(this.wear, this.avoid, this.why);

  bool has(String garmentName) {
    final c = styleColorIn(garmentName);
    return c != null && wear.contains(c);
  }

  static const _skinLightness = {
    SkinDepth.light: 0.80, SkinDepth.medium: 0.62, SkinDepth.brown: 0.42, SkinDepth.deep: 0.24, //
  };

  /// Undertone decides warm or cool; the difference in lightness from the skin
  /// decides which of those stand out instead of washing the face out.
  static Palette? of(StyleProfile? p) {
    if (p == null || !p.knowsColour) return null;
    final want = switch (p.undertone!) { Undertone.cool => -0.65, Undertone.neutral => 0.0, Undertone.warm => 0.8 };
    // The skin itself when it is known, else what its word stands for.
    final skin = p.skin == null ? _skinLightness[p.depth]! : HSLColor.fromColor(p.skin!).lightness;
    double score(StyleColor c) {
      final light = HSLColor.fromColor(c.color).lightness;
      return -(c.warmth - want).abs() + 0.9 * (light - skin).abs();
    }

    final ranked = [...styleColors]..sort((a, b) => score(b).compareTo(score(a)));
    final contrast = switch (p.depth!) {
      SkinDepth.light => 'Deeper shades keep light skin from looking washed out.',
      SkinDepth.medium => 'Clearly lighter or deeper shades stand out best on medium skin.',
      SkinDepth.brown => 'Rich and light shades both stand out on brown skin.',
      SkinDepth.deep => 'Light and vivid shades glow against deep skin.',
    };
    final tone = switch (p.undertone!) {
      Undertone.cool => 'Cool undertones suit blues, jewel tones and crisp white.',
      Undertone.neutral => 'Neutral undertones can wear both sides, so balanced shades lead.',
      Undertone.warm => 'Warm undertones suit earthy and golden shades.',
    };
    return Palette(ranked.take(8).toList(), ranked.reversed.take(3).toList(), '$tone $contrast');
  }
}

/// The cuts that suit a body shape.
class FitGuide {
  final String top, bottom, dress, why;
  const FitGuide({required this.top, required this.bottom, required this.dress, required this.why});

  static FitGuide? of(BodyShape? shape) => switch (shape) {
        null => null,
        BodyShape.rectangle => const FitGuide(
            top: 'Relaxed', bottom: 'Straight-leg', dress: 'Belted',
            why: 'a looser cut and layers add shape to an even frame'),
        BodyShape.oval => const FitGuide(
            top: 'Relaxed', bottom: 'Straight-leg', dress: 'A-line',
            why: 'a relaxed cut skims the middle without clinging'),
        BodyShape.triangle => const FitGuide(
            top: 'Structured', bottom: 'Straight-leg', dress: 'A-line',
            why: 'structure on top balances the hips'),
        BodyShape.invertedTriangle => const FitGuide(
            top: 'Regular-fit', bottom: 'Wide-leg', dress: 'A-line',
            why: 'a clean top and a fuller leg balance broad shoulders'),
        BodyShape.hourglass => const FitGuide(
            top: 'Tailored', bottom: 'High-waisted', dress: 'Wrap',
            why: 'a cut that follows the waist keeps your proportions'),
      };
}

/// Neckline advice for a face shape.
String? necklineFor(FaceShape? face) => switch (face) {
      null => null,
      FaceShape.oval => 'Most necklines and collars work for you, so pick by occasion.',
      FaceShape.round => 'V-necks and open collars lengthen a round face.',
      FaceShape.square => 'Round and scoop necks soften a strong jaw.',
      FaceShape.oblong => 'Crew necks, high collars and spread collars balance a long face.',
      FaceShape.heart => 'V-necks and scoop necks draw the eye down from a wider forehead.',
      FaceShape.diamond => 'Crew necks and wider collars balance strong cheekbones.',
    };
