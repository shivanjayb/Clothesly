import 'package:flutter/painting.dart';

import 'style_rules.dart';

/// A color as a garment's name gives it. Quiet ones go with nearly anything.
typedef Swatch = ({String name, Color color, bool quiet});

const _everyday = <String, (Color, bool)>{
  'denim': (Color(0xFF4A6694), true), 'jeans': (Color(0xFF4A6694), true),
  'grey': (Color(0xFF8C929C), true), 'gray': (Color(0xFF8C929C), true),
  'beige': (Color(0xFFCDB892), true), 'khaki': (Color(0xFFB59E70), true), 'tan': (Color(0xFFBF9566), true),
  'brown': (Color(0xFF7C543A), true), 'leather': (Color(0xFF6B4632), true), 'ivory': (Color(0xFFF3EBD8), true), 'indigo': (Color(0xFF3F4F86), true),
  'turquoise': (Color(0xFF3FA9A5), false), 'blue': (Color(0xFF4774B8), false), 'green': (Color(0xFF4E8A5C), false),
  'maroon': (Color(0xFF6E2A33), false), 'red': (Color(0xFFBF4540), false), 'pink': (Color(0xFFD98AA0), false),
  'orange': (Color(0xFFD9813F), false), 'yellow': (Color(0xFFDDB341), false), 'purple': (Color(0xFF7E5FA8), false), //
};

const _denim = {'denim', 'jeans'}, _cloth = {..._denim, 'leather'};

/// Everyday colors that fill the gaps between the palette's, by the names
/// [swatchIn] reads back.
final everydayColours = <Swatch>[
  for (final n in const ['gray', 'beige', 'brown', 'turquoise', 'blue', 'green', 'red', 'pink', 'orange', 'yellow', 'purple'])
    (name: n[0].toUpperCase() + n.substring(1), color: _everyday[n]!.$1, quiet: _everyday[n]!.$2),
];

/// The color in a garment's name, or null when it doesn't say.
Swatch? swatchIn(String garment) {
  if (styleColorIn(garment) case final c?) return swatchOf(c);
  final words = garment.toLowerCase().split(RegExp('[^a-z]+')).toSet();
  // Gray jeans are gray: what it is made of only counts when no color is named.
  final found = _everyday.keys.where(words.contains);
  final key = found.where((k) => !_cloth.contains(k) && !(k == 'blue' && found.any(_denim.contains))).firstOrNull ?? found.firstOrNull;
  if (key == null) return null;
  final (color, quiet) = _everyday[key]!;
  return (name: switch (key) { 'jeans' => 'denim', 'leather' => 'brown', _ => key }, color: color, quiet: quiet);
}

Swatch swatchOf(StyleColor c) => (name: c.name.toLowerCase(), color: c.color, quiet: c.base || c.name == 'White');

double _hueGap(HSLColor a, HSLColor b) {
  final d = (a.hue - b.hue).abs();
  return d > 180 ? 360 - d : d;
}

/// Close enough to read as one color: a similar hue (or hardly any) and a
/// similar lightness.
bool closeInTone(Color a, Color b) {
  final x = HSLColor.fromColor(a), y = HSLColor.fromColor(b);
  final gray = x.saturation < 0.12 && y.saturation < 0.12;
  return (gray || _hueGap(x, y) <= 25) && (x.lightness - y.lightness).abs() <= 0.35;
}

/// How well the colors of an outfit sit together.
class Harmony {
  final double score; // 0 clashes, 1 is as good as it gets
  final bool tonal; // one color family from top to bottom
  final List<Swatch> _colors;
  final _Mix _mix;
  const Harmony._(this.score, this._mix, this._colors, {this.tonal = false});

  /// [clothes] from top to bottom. [shoes] only count for a little, unless
  /// there is nothing else to compare. Null means the color isn't known.
  factory Harmony.of(Iterable<Swatch?> clothes, {Swatch? shoes}) {
    final seen = <String, Swatch>{for (final c in clothes.nonNulls) c.name: c};
    final known = clothes.nonNulls.length;
    if (known < 2 && shoes != null) seen[shoes.name] = shoes;
    final all = seen.values.toList();
    if (all.length < 2) {
      return known < 2 ? Harmony._(0.6, _Mix.unknown, all) : Harmony._(0.85, _Mix.one, all, tonal: true);
    }

    final loud = all.where((c) => !c.quiet).toList();
    final offShoes = known >= 2 &&
        shoes != null &&
        !shoes.quiet &&
        !all.any((c) => c.name == shoes.name || closeInTone(c.color, shoes.color));
    final less = offShoes ? 0.15 : 0.0;
    final tonal = [
      for (var i = 0; i < all.length; i++)
        for (var j = i + 1; j < all.length; j++) closeInTone(all[i].color, all[j].color),
    ].every((close) => close);
    if (tonal) return Harmony._(0.95 - less, _Mix.tonal, all, tonal: true);
    if (loud.isEmpty) return Harmony._(0.85 - less, _Mix.quiet, all);
    if (loud.length == 1) {
      return Harmony._(1 - less, _Mix.accent, [...loud, ...all.where((c) => c.quiet)]);
    }

    var worst = (0.8, _Mix.neighbors);
    var pair = loud.take(2).toList();
    for (var i = 0; i < loud.length; i++) {
      for (var j = i + 1; j < loud.length; j++) {
        final next = _pair(loud[i], loud[j]);
        if (next.$1 < worst.$1) (worst, pair) = (next, [loud[i], loud[j]]);
      }
    }
    return Harmony._((worst.$1 - less - (loud.length > 2 ? 0.2 : 0)).clamp(0, 1), worst.$2, pair);
  }

  static (double, _Mix) _pair(Swatch a, Swatch b) {
    final x = HSLColor.fromColor(a.color), y = HSLColor.fromColor(b.color);
    final gap = _hueGap(x, y);
    if (gap <= 45) return (0.8, _Mix.neighbors);
    if (gap >= 150) return (0.7, _Mix.opposites);
    bool strong(HSLColor c) => c.saturation >= 0.4 && c.lightness > 0.2 && c.lightness < 0.75;
    return strong(x) && strong(y) ? (0.1, _Mix.clash) : (0.5, _Mix.soft);
  }

  /// Why the colors work, in a sentence; null when they aren't known.
  String? get why {
    if (_mix == _Mix.unknown) return null;
    final names = [for (final c in _colors) c.name];
    final all = _list(names);
    return switch (_mix) {
      _Mix.unknown => null,
      _Mix.one => '${_upper(all)} all the way down makes one clean line.',
      _Mix.tonal => '${_upper(all)} are close in tone, so they read as one look.',
      _Mix.quiet => '${_upper(all)} are quiet colors, so they go together easily.',
      _Mix.accent => '${_upper(names.first)} leads, and ${_list(names.sublist(1))} ${names.length > 2 ? 'keep' : 'keeps'} it calm.',
      _Mix.neighbors => '${_upper(all)} sit side by side on the color wheel, so they blend.',
      _Mix.opposites => '${_upper(all)} are opposites on the color wheel, so each lifts the other.',
      _Mix.soft => '${_upper(all)} differ, but one is soft enough to let the other lead.',
      _Mix.clash => '${_upper(all)} are both strong colors, so this is a bolder mix.',
    };
  }

  static String _list(List<String> names) =>
      names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  static String _upper(String s) => s[0].toUpperCase() + s.substring(1);
}

enum _Mix { unknown, one, tonal, quiet, accent, neighbors, opposites, soft, clash }
