import 'package:flutter/painting.dart';

import '../theme/app_theme.dart' show formatTemp, formatWind, isRainy, isSnowy;
import 'catalog.dart';
import 'color_harmony.dart';
import 'style_rules.dart';
import 'wear_tips.dart' show kLikelyRain;
import 'weather_service.dart';

/// Something not to wear, and why.
typedef AvoidLine = ({String what, String why});

/// Below this it is cold enough for a warm top, long legs and a layer.
const double kCold = 18;

/// Above this many km/h an umbrella turns inside out.
const double kTooWindy = 50;

const _upper = {'Top', 'T-shirt', 'Hoodie', 'Outerwear', 'Dress', 'Traditional'};

/// How the rest of today differs from now. [cooler] is an hour that asks for a
/// layer when now doesn't; [warmer] is one when a layer should come off.
({HourlyForecast? cooler, HourlyForecast? warmer}) laterToday(WeatherData weather, double feels) {
  final shift = feels - weather.wearTemp;
  final later = weather.laterToday;
  if (later == null) return (cooler: null, warmer: null);
  final cold = later.coldest.temp + shift, warm = later.warmest.temp + shift;
  return (
    cooler: feels >= kCold && cold < kCold && cold <= feels - 4 ? later.coldest : null,
    warmer: feels < kCold && warm >= feels + 6 && warm >= 16 ? later.warmest : null,
  );
}

/// One thing to leave at home today. [firm] ones also keep such a piece out of
/// an outfit whenever there is another choice.
class AvoidRule {
  final String what, why;
  final bool firm;
  final bool Function(String name, String type) _hits;
  final RegExp? like; // worn, these keep the line from being shown, though they are fine to wear
  const AvoidRule._(this.what, this.why, this._hits, {this.firm = true, this.like});

  factory AvoidRule._words(String what, String why, String words, {Set<String>? types, String? like}) {
    final find = RegExp(words);
    return AvoidRule._(what, why, (name, type) => (types == null || types.contains(type)) && find.hasMatch(name),
        like: like == null ? null : RegExp(like));
  }

  bool hits(Map<String, dynamic> item) => hitsPiece('${item['name']}', Catalog.typeOf(item));
  bool _silly(Map<String, dynamic> item) => hits(item) || (like?.hasMatch('${item['name']}'.toLowerCase()) ?? false);
  bool hitsPiece(String name, String type) => _hits(name.toLowerCase(), type);
}

/// Everything today's weather and plans speak against. The pickers choose with
/// these and [lines] shows them, so the advice and the outfit always agree.
class AvoidRules {
  final List<AvoidRule> weather, occasion;
  AvoidRules(this.weather, this.occasion);

  Iterable<AvoidRule> get all => weather.followedBy(occasion);
  bool firmly(String name, String type) => all.any((r) => r.firm && r.hitsPiece(name, type));

  factory AvoidRules.of({
    required WeatherData weather,
    required double feels,
    required Occasion occasion,
    bool useCelsius = true,
  }) {
    final own = (feels - weather.wearTemp).abs() >= 0.5 ? ' for you' : '';
    final feel = 'It feels like ${formatTemp(feels, useCelsius: useCelsius)}$own';
    final sky = weather.condition.toLowerCase();
    final humidity = weather.humidity ?? 0, uv = weather.sun, wind = weather.windKmh ?? 0;
    final (name: falls, :chance) = weather.falling;
    final blows = 'Wind is ${formatWind(wind, metric: useCelsius)}.';
    const feet = {'Shoes'};
    return AvoidRules([
      if (feels < (occasion == Occasion.workout ? 8 : kCold)) // people train in shorts long before others wear them
        feels < 14
            ? AvoidRule._words('Shorts and sandals', '$feel.', r'\bshorts\b|sandal|flip-?flop|chappal|espadrille|huarache|\b(zori|geta)\b')
            : AvoidRule._words('Shorts', '$feel.', r'\bshorts\b'),
      if (feels < 5 && occasion != Occasion.workout)
        AvoidRule._words('Thin shoes', '$feel.',
            r'canvas|ballet|mary jane|\bflats\b|\bmules\b|boat shoe|driving shoe' '${feels < -3 ? r'|\bheels\b|\bpumps\b|loafer' : ''}${feels < -12 ? '|oxford|brogue|derby|monk|sneaker|trainer' : ''}', types: feet),
      if (sky.contains('freezing') || isSnowy(sky))
        AvoidRule._words('Shoes with smooth soles', 'The ground can be slippery in this weather.',
            r'\bheel|loafer|oxford|pump|ballet|\bflats\b|slipper', types: feet),
      if (isRainy(sky) || isSnowy(sky) || chance > kLikelyRain)
        AvoidRule._words(
            'Suede and canvas shoes',
            chance > kLikelyRain ? '$falls is likely, up to $chance%.' : 'There’s ${isRainy(sky) ? 'rain' : 'snow'} around right now.',
            'suede|canvas|espadrille|desert boot|driving shoe', // the last two are nearly always suede
            types: feet),
      if (feels >= 24)
        AvoidRule._words('Heavy knits', '$feel.',
            r'sweater|jumper|pullover|turtleneck|cashmere|\bknit|\bwool|fleece|flannel|hoodie|sweatshirt|cardigan|puffer|\bcoat|parka|'
            r'velvet|corduroy|tweed|leather (pants|trousers|skirt)',
            types: const {..._upper, 'Pants', 'Accessory'}),
      if (uv >= 6 && feels >= 22)
        AvoidRule._('Dark tops in strong sun', 'UV reaches ${uv.round()}, and dark cloth soaks up the heat.',
            (name, type) => _upper.contains(type) && isDark(swatchIn(name)?.color), firm: false),
      if (feels >= 27 && humidity >= 65 && occasion != Occasion.workout)
        AvoidRule._words('Polyester and nylon', 'They trap sweat, and humidity is ${humidity.round()}%.', 'polyester|nylon|leather jacket'),
      if (feels >= kCold && feels < 24 && (weather.laterToday?.coldest.temp ?? feels) >= 12)
        AvoidRule._words('A thick coat', '$feel, so you would be too warm.', r'(?<!trench |rain |mac )\b(over|top|pea)?coat|parka|puffer'),
      if (wind >= 35)
        wind >= kTooWindy
            ? AvoidRule._words('Umbrellas and wide-brimmed hats', blows, r'umbrella|\bhat\b|brim|sombrero|fedora')
            : AvoidRule._words('Wide-brimmed hats', blows, r'\bhat\b|brim|sombrero|fedora'),
    ], _forOccasion(occasion));
  }

  static List<AvoidRule> _forOccasion(Occasion o) {
    const feet = {'Shoes'}, cloth = {'Top', 'T-shirt', 'Hoodie', 'Pants', 'Outerwear'};
    AvoidRule gym(String why) => AvoidRule._words('Gym clothes', why, r'training|running|\bgym|track|wicking|leggings');
    AvoidRule ripped(String why) => AvoidRule._words('Ripped jeans', why, 'ripped|distressed');
    AvoidRule suit(String why) => AvoidRule._words('A full suit', why, r'\bsuit\b|tuxedo', types: cloth);
    AvoidRule stiff(String why) => AvoidRule._words('Stiff dress shoes', why, 'oxford|heel|derby|pump|brogue', types: feet);
    AvoidRule sneakers(String why) => AvoidRule._words('Sneakers', why, 'sneaker|trainer|running', types: feet);
    // Nobody's wardrobe says which shoes are new, so this one is only advice.
    AvoidRule fresh(String why) => AvoidRule._('Shoes you haven’t broken in', why, (_, _) => false);
    return switch (o) {
      Occasion.everyday => [
          stiff('Softer shoes are easier for a whole day.'),
          suit('It’s more formal than an everyday look needs.'),
        ],
      Occasion.office => [
          ripped('Too casual for most offices.'),
          AvoidRule._words('Gym clothes', 'Too casual for most offices.', r'training|\bgym|track|wicking|leggings|running (top|tee|t-shirt|shirt|shorts|jacket)'),
          _dayOff('Too casual for most offices.'),
          _nightOut,
        ],
      Occasion.formal => [
          ripped('Business calls for a clean, sharp look.'),
          sneakers('Leather shoes look sharper for business.'),
          AvoidRule._('T-shirts and hoodies', 'Too casual for business.', (_, type) => type == 'T-shirt' || type == 'Hoodie'),
          AvoidRule._words('Jeans', 'Too casual for business.', 'jean|denim'),
          gym('Too casual for business.'),
          _dayOff('Too casual for business.'),
          _nightOut,
        ],
      Occasion.college => [
          stiff('You’ll be walking between classes.'),
          suit('It’s more formal than a day of classes needs.'),
        ],
      Occasion.date => [gym('A date deserves a little more care.'), fresh('Sore feet can spoil a good date.')],
      Occasion.party => [fresh('You may be on your feet for hours.'), gym('Too plain for a party.')],
      Occasion.wedding => [
          AvoidRule._('Jeans and T-shirts', 'Too casual for a wedding.',
              (name, type) => type == 'T-shirt' || type == 'Hoodie' || RegExp(r'jean|denim|\bshorts\b|sweatshirt|sweatpants|jogger|cargo|flip-?flop').hasMatch(name)),
          AvoidRule._('An all-white outfit', 'At many weddings, white is left to the couple.',
              (name, type) => _upper.contains(type) && RegExp('white|cream|ivory|kasavu').hasMatch(name), firm: false),
          sneakers('Too casual for a wedding.'),
        ],
      Occasion.festival => [
          gym('Festivals are a time to dress up.'),
          fresh('Festival days mean hours on your feet.'),
        ],
      Occasion.workout => [
          AvoidRule._words('Jeans', 'Denim doesn’t stretch, and it dries slowly.', 'jean|denim'),
          AvoidRule._words('Thick cotton', 'It stays wet once you sweat.', 'cotton', like: 'hoodie|sweat(shirt|pants| shorts)|jogger|cargo'),
          AvoidRule._words('Boots and dress shoes', 'They give little cushioning when you train.',
              'boot|sandal|flip-?flop|heel|slipper|oxford|loafer|brogue|derby|ballet|\\bflats\\b|pump|espadrille|boat shoe', types: feet),
          AvoidRule._('Dressy clothes', 'They don’t stretch or dry fast.', (name, type) =>
              type == 'Traditional' || type == 'Dress' && !name.contains('tennis') ||
              !feet.contains(type) && _dressy.hasMatch(name) && !name.contains('tennis')),
        ],
      Occasion.travel => [
          stiff('Travel days mean a lot of walking.'),
          AvoidRule._words('Tight waistbands', 'You may be sitting for hours.', 'skinny|corset'),
        ],
    };
  }

  static final _dressy = RegExp(r'blazer|blouse|flannel|linen|silk|satin|sequin|\blace|velvet|leather|cardigan|sweater|jumper|'
      r'(dress|oxford|button.*) shirt|chino|trousers|dress pants|corduroy|skirt|\bsuit\b');
  static AvoidRule _dayOff(String why) => AvoidRule._('Shorts and hoodies', why, (name, type) =>
      type == 'Hoodie' || name.contains('flip') || type != 'Shoes' && RegExp(r'\bshorts\b|hoodie|sweatshirt|graphic|jogger|sweatpants|\btank\b').hasMatch(name));
  static final _nightOut = AvoidRule._words('Party clothes', 'They stand out by day.', 'sequin|cocktail|velvet|lace top|evening|strappy heel|leather (pants|trousers)|leather-look');

  /// Two to four lines, leaving out anything [items] would contradict.
  List<AvoidLine> lines(List<Map<String, dynamic>> items, {Palette? palette}) {
    List<AvoidLine> open(List<AvoidRule> rules) => [
          for (final r in rules)
            if (!items.any(r._silly)) (what: r.what, why: r.why),
        ];
    final sky = open(weather).take(2).toList();
    final colors = [
      for (final c in palette?.avoid ?? const <StyleColor>[])
        if (!items.any((i) => '${i['name']}'.toLowerCase().contains(c.name.toLowerCase()))) c.name,
    ].take(2).toList();
    final color = [
      if (colors.isNotEmpty)
        (
          what: '${[colors.first, ...colors.skip(1).map((c) => c.toLowerCase())].join(' and ')} near your face',
          why: 'Other shades suit your coloring better.',
        ),
    ];
    final plans = open(occasion).take(sky.length + color.length < 2 ? 2 : 1);
    return [...sky, ...plans, ...color];
  }
}

bool isDark(Color? c) => c != null && HSLColor.fromColor(c).lightness < 0.3;
