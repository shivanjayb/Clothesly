import 'dart:math';

import '../theme/app_theme.dart' show formatTemp, isRainy;
import 'ai_service.dart' show RecommendationResult;
import 'catalog.dart';
import 'outfit_photos.dart';
import 'style_profile.dart';
import 'style_rules.dart';
import 'traditions.dart';
import 'wear_tips.dart' show kLikelyRain;
import 'weather_service.dart';

enum _Slot { top, bottom, dress, layer, shoes }

enum _Who { men, women, all }

class _Garment {
  final _Slot slot;
  final String type, name;
  final _Who who;
  final double from, to; // comfortable temperatures, Celsius
  final Set<Occasion> on;
  final String? colour; // when the piece only comes in its own colour
  final bool cut; // whether a fit word belongs in front
  const _Garment(this.slot, this.type, this.name, this.who, this.from, this.to, this.on, {this.colour, this.cut = true});
}

const _any = Occasion.everyday;
const _off = Occasion.office;
const _for = Occasion.formal;
const _wed = Occasion.wedding;
const _fes = Occasion.festival;
const _par = Occasion.party;
const _dat = Occasion.date;
const _wor = Occasion.workout;
const _tra = Occasion.travel;

const _garments = [
  // Tops
  _Garment(_Slot.top, 'T-shirt', 'cotton T-shirt', _Who.all, 18, 60, {_any, _tra}),
  _Garment(_Slot.top, 'Top', 'linen shirt', _Who.all, 24, 60, {_any, _off, _dat, _tra, _fes, _par}),
  _Garment(_Slot.top, 'Top', 'polo shirt', _Who.men, 18, 34, {_any, _off, _tra, _dat}),
  _Garment(_Slot.top, 'Top', 'Oxford shirt', _Who.men, 8, 28, {_any, _off, _dat}),
  _Garment(_Slot.top, 'Top', 'dress shirt', _Who.men, -40, 60, {_off, _for, _wed}),
  _Garment(_Slot.top, 'Top', 'silk blouse', _Who.women, 14, 60, {_off, _for, _dat, _par, _wed}),
  _Garment(_Slot.top, 'Top', 'cotton blouse', _Who.women, 20, 60, {_any, _off, _tra, _fes}),
  _Garment(_Slot.top, 'Top', 'fine-knit jumper', _Who.all, -40, 18, {_any, _off, _dat, _tra, _fes, _par}),
  _Garment(_Slot.top, 'Hoodie', 'hoodie', _Who.all, -40, 17, {_any, _tra}),
  _Garment(_Slot.top, 'T-shirt', 'sweat-wicking T-shirt', _Who.all, 14, 60, {_wor}, cut: false),
  _Garment(_Slot.top, 'Top', 'thermal running top', _Who.all, -40, 14, {_wor}, cut: false),
  _Garment(_Slot.top, 'Top', 'satin shirt', _Who.all, 16, 60, {_par}),
  // Bottoms
  _Garment(_Slot.bottom, 'Pants', 'chinos', _Who.all, 5, 30, {_any, _off, _dat, _tra, _fes}),
  _Garment(_Slot.bottom, 'Pants', 'blue jeans', _Who.all, -40, 27, {_any, _tra, _par, _dat}, colour: ''),
  _Garment(_Slot.bottom, 'Pants', 'linen trousers', _Who.all, 24, 60, {_any, _off, _dat, _tra, _fes, _par}),
  _Garment(_Slot.bottom, 'Pants', 'cotton shorts', _Who.all, 25, 60, {_any, _tra}),
  _Garment(_Slot.bottom, 'Pants', 'tailored trousers', _Who.all, -40, 60, {_off, _for, _wed, _par}),
  _Garment(_Slot.bottom, 'Pants', 'training shorts', _Who.all, 17, 60, {_wor}, cut: false),
  _Garment(_Slot.bottom, 'Pants', 'running tights', _Who.all, -40, 17, {_wor}, cut: false),
  // Dresses
  _Garment(_Slot.dress, 'Dress', 'cotton dress', _Who.women, 22, 60, {_any, _dat, _tra, _fes}),
  _Garment(_Slot.dress, 'Dress', 'knit dress', _Who.women, -40, 17, {_any, _off, _dat, _fes}),
  _Garment(_Slot.dress, 'Dress', 'midi dress', _Who.women, 14, 34, {_off, _dat, _par, _wed, _fes}),
  _Garment(_Slot.dress, 'Dress', 'evening gown', _Who.women, 10, 60, {_wed}),
  // Layers
  _Garment(_Slot.layer, 'Outerwear', 'wool coat', _Who.all, -40, 9, {_any, _off, _for, _wed, _fes, _dat, _par, _tra}, cut: false),
  _Garment(_Slot.layer, 'Outerwear', 'blazer', _Who.all, 9, 26, {_off, _dat, _par}, cut: false),
  _Garment(_Slot.layer, 'Outerwear', 'suit jacket', _Who.all, 9, 60, {_for, _wed}, cut: false),
  _Garment(_Slot.layer, 'Outerwear', 'denim jacket', _Who.all, 9, 18, {_any, _tra, _fes}, colour: '', cut: false),
  _Garment(_Slot.layer, 'Outerwear', 'bomber jacket', _Who.all, 9, 18, {_any, _par, _tra}, cut: false),
  _Garment(_Slot.layer, 'Outerwear', 'running jacket', _Who.all, -40, 11, {_wor}, cut: false),
  // Shoes
  _Garment(_Slot.shoes, 'Shoes', 'White sneakers', _Who.all, -5, 60, {_any, _tra, _dat, _par}, colour: '', cut: false),
  _Garment(_Slot.shoes, 'Shoes', 'Brown leather loafers', _Who.all, 8, 60, {_off, _dat, _fes}, colour: '', cut: false),
  _Garment(_Slot.shoes, 'Shoes', 'Black Oxford shoes', _Who.men, -40, 60, {_for, _wed, _off}, colour: '', cut: false),
  _Garment(_Slot.shoes, 'Shoes', 'Black heels', _Who.women, -40, 60, {_for, _wed, _par}, colour: '', cut: false),
  _Garment(_Slot.shoes, 'Shoes', 'Brown leather boots', _Who.all, -40, 10, {_any, _off, _dat, _tra, _fes, _par}, colour: '', cut: false),
  _Garment(_Slot.shoes, 'Shoes', 'Running shoes', _Who.all, -40, 60, {_wor}, colour: '', cut: false),
];

/// Suggests a whole outfit to aim for, from the weather, the occasion, the
/// person's colours and shape, and what is worn locally. Nothing here comes
/// from the wardrobe: `AIService` does that.
class Stylist {
  RecommendationResult suggest({
    required WeatherData weather,
    required Occasion occasion,
    StyleProfile? style,
    double sensitivity = 0.5,
    bool useCelsius = true,
    int shuffle = 0,
    OutfitPhotos photos = PhotoLibrary.empty,
    DateTime? now,
  }) {
    final day = now ?? DateTime.now();
    final rng = Random(day.year * 10000 + day.month * 100 + day.day + occasion.index * 7919 + shuffle * 104729);
    T pick<T>(List<T> from) => from[rng.nextInt(from.length)];

    final feels = weather.wearTemp + (sensitivity - 0.5) * 10;
    final f = formatTemp(feels, useCelsius: useCelsius);
    final rainy = isRainy(weather.condition) || weather.rainChance > kLikelyRain;
    final palette = Palette.of(style);
    final fit = FitGuide.of(style?.body);
    final wears = style?.wears ?? Wears.both;
    final womens = wears == Wears.womenswear || (wears == Wears.both && shuffle.isOdd);

    final items = <Map<String, dynamic>>[];
    final reasons = <String>[];
    void add(String type, String name, String reason, [StyleColor? colour]) {
      final photo = photos.of(name, who: womens ? 'woman' : 'man', colour: colour?.name);
      items.add({
        'id': 'idea-${occasion.name}-$shuffle-$name',
        'name': name,
        'category': '$type - ${occasion.style}',
        'image_url': photo?.url,
        'image_credit': photo?.credit,
        'image_source': photo?.source,
      });
      reasons.add(reason);
    }

    String flatters(StyleColor c) => palette == null || !palette.wear.contains(c)
        ? ''
        : ' ${c.name} suits your ${style!.undertone!.label.toLowerCase()} undertone.';

    final colours = palette?.wear ?? styleColors.where((c) => c.base || c.dressy).toList();
    final near = colours.where((c) => !occasion.dressy || c.dressy).toList();
    final quiet = colours.where((c) => c.base && (!occasion.dressy || c.dressy)).toList();
    final mains = near.isEmpty ? colours : near.take(6).toList();
    final accent = pick(mains);
    final bases = [
      ...(quiet.isEmpty ? styleColors.where((c) => c.base && c.dressy) : quiet),
    ].where((c) => c != accent).toList();
    final base = pick(bases.isEmpty ? styleColors.take(2).toList() : bases);

    /// [first] unless the garment has photos and none is in that colour; then
    /// a colour from [from] that can be shown, or any other that suits them.
    StyleColor shown(String garment, StyleColor first, List<StyleColor> from) {
      final has = photos.coloursOf(garment, who: womens ? 'woman' : 'man');
      if (has.isEmpty || has.contains(first.name)) return first;
      for (final some in [from, colours.where((c) => !occasion.dressy || c.dressy)]) {
        final options = some.where((c) => has.contains(c.name)).toList();
        if (options.isNotEmpty) return pick(options);
      }
      return first;
    }

    // Weddings and festivals start with what's worn locally; "Another outfit"
    // then alternates with a modern one. `both` needs two turns of each.
    final tradition = Tradition.near(country: weather.country, region: weather.region);
    final turn = wears == Wears.both ? shuffle ~/ 2 : shuffle;
    final local = occasion.traditional && tradition != null && turn.isEven;

    if (local) {
      for (final (i, piece) in tradition.forWears(wears, odd: womens).indexed) {
        final c = piece.colour ? shown(piece.after, accent, colours) : null;
        final name = c != null ? '${c.name} ${piece.after}' : piece.name;
        add(
          piece.type,
          name,
          i == 0
              ? 'Traditional dress in ${tradition.place}, right for a ${occasion.label.toLowerCase()} here.'
                  '${c != null ? flatters(c) : ''}'
              : 'Goes with it in ${tradition.place}.',
          c,
        );
      }
      if (feels < 14) add('Outerwear', '${base.name} wool shawl', 'It feels like $f for you, so carry a warm layer.');
    } else {
      List<_Garment> fits(_Slot slot) {
        final right = _garments
            .where((g) =>
                g.slot == slot && g.on.contains(occasion) && (g.who == _Who.all || (g.who == _Who.women) == womens))
            .toList();
        final comfy = right.where((g) => feels >= g.from && feels < g.to).toList();
        final dry = comfy.where((g) => !rainy || !g.name.contains('shorts')).toList();
        if (dry.isNotEmpty) return dry;
        if (comfy.isNotEmpty) return comfy;
        return slot == _Slot.layer ? const [] : right;
      }

      String named(_Garment g, StyleColor c, String? cut) => _upper([
            if (g.cut && cut != null) cut,
            if (g.colour == null) c.name.toLowerCase(),
            g.name,
          ].join(' '));
      String cutWhy(_Garment g) => g.cut && fit != null ? ' ${_upper(fit.why)}.' : '';

      final dresses = fits(_Slot.dress);
      if (womens && dresses.isNotEmpty && rng.nextBool()) {
        final g = pick(dresses);
        final c = shown(g.name, accent, mains);
        add(g.type, named(g, c, fit?.dress), '${_fabric(g.name, feels, f, weather)}${flatters(c)}${cutWhy(g)}', c);
      } else {
        final top = pick(fits(_Slot.top));
        final c = shown(top.name, accent, mains);
        final neck = necklineFor(style?.face);
        add(
          top.type,
          named(top, c, fit?.top),
          '${_fabric(top.name, feels, f, weather)}${flatters(c)}${cutWhy(top)}'
              '${neck == null || occasion == Occasion.workout ? '' : ' $neck'}',
          c,
        );
        final bottom = pick(fits(_Slot.bottom));
        final b = shown(bottom.name, base, bases.where((x) => x != c).toList());
        add(
          bottom.type,
          named(bottom, b, fit?.bottom),
          '${bottom.name.contains('shorts') ? 'Warm enough for bare legs at $f.' : rainy ? 'Full length, because rain is likely.' : 'Full length, and comfortable at $f.'}'
              '${bottom.colour == null ? ' ${b.name} lets the top stand out.' : ''}',
          bottom.colour == null ? b : null,
        );
      }

      final layers = fits(_Slot.layer);
      if (layers.isNotEmpty) {
        final g = pick(layers);
        final c = shown(g.name, base, bases);
        add(g.type, named(g, c, null),
            occasion.dressy && feels >= 18 ? 'Finishes the look. Carry it if you get warm.' : 'It feels like $f for you, so add a layer.',
            g.colour == null ? c : null);
      }
      add('Shoes', pick(fits(_Slot.shoes)).name,
          rainy ? 'Closed shoes, because rain is likely.' : 'Right for ${_dressedFor(occasion)}.');
    }

    // Whatever else the air asks for.
    if (rainy) {
      final chance = weather.rainChance.round();
      add('Accessory', 'Black umbrella', chance > 0 ? 'The chance of rain reaches $chance% today.' : 'It’s raining right now.');
    }
    if ((weather.aqi ?? 0) > 100) {
      add('Accessory', 'N95 mask', 'Air quality is ${aqiLabel(weather.aqi!).toLowerCase()} (AQI ${weather.aqi}), so cover up outdoors.');
    }
    if ((weather.uv ?? 0) >= 6 && !rainy) {
      add('Accessory', 'Sunglasses', 'UV is ${weather.uv!.round()} today. Wear sunscreen too.');
    }
    if (feels < 8 && !local) {
      final c = shown('wool scarf', base, bases);
      add('Accessory', '${c.name} wool scarf', 'At $f you’ll want this too.', c);
    }

    return RecommendationResult(
      items: items,
      reasons: reasons,
      feels: feels,
      reasoning: [
        'Picked for ${_dressedFor(occasion)} at ${formatTemp(weather.wearTemp, useCelsius: useCelsius, showUnit: true)} in ${weather.cityName.split(',').first}.',
        if (local) 'It follows what people wear in ${tradition.place}. Ask for another outfit to see a modern one.',
        if (palette != null) palette.why,
        if (!local && fit != null) 'For your shape, ${fit.why}.',
        if (style == null) 'Add your style to get your own colors and fits.',
      ].join(' '),
    );
  }

  static String _fabric(String name, double feels, String f, WeatherData w) {
    final humid = (w.humidity ?? 0) >= 65;
    if (feels >= 24) {
      final breathes = ['linen', 'cotton', 'wicking'].any(name.contains);
      if (breathes) {
        return humid
            ? 'It breathes, which helps at $f with ${w.humidity!.round()}% humidity.'
            : 'It breathes, which helps at $f.';
      }
      return 'Light enough for $f.';
    }
    if (feels < 16) return 'Warm enough to wear under a layer at $f.';
    return 'Comfortable at $f.';
  }

  static String _dressedFor(Occasion o) => switch (o) {
        Occasion.everyday => 'an everyday look',
        Occasion.office => 'the office',
        Occasion.formal => 'a business formal day',
        Occasion.wedding => 'a wedding',
        Occasion.festival => 'a festival',
        Occasion.party => 'a party',
        Occasion.date => 'a date',
        Occasion.workout => 'a workout',
        Occasion.travel => 'a travel day',
      };

  static String _upper(String s) => s[0].toUpperCase() + s.substring(1);
}

/// US air quality index, in the EPA's own words.
String aqiLabel(int aqi) => switch (aqi) {
      <= 50 => 'Good',
      <= 100 => 'Moderate',
      <= 150 => 'Unhealthy for sensitive groups',
      <= 200 => 'Unhealthy',
      <= 300 => 'Very unhealthy',
      _ => 'Hazardous',
    };
