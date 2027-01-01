/// What a person with taste would object to in a suggested outfit.
///
/// Written apart from the rules the app picks with, so that a mistake there
/// shows up here. `taste_test.dart` holds a wide grid of days, plans and people
/// against it.
library;

import 'dart:math';

import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/color_harmony.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/services/wear_tips.dart';

typedef Item = Map<String, dynamic>;

/// The day as the person feels it.
class Air {
  final WeatherData weather;
  final double feels;
  Air(this.weather, [double? feels]) : feels = feels ?? weather.wearTemp;

  String get _sky => weather.condition.toLowerCase();
  bool get snow => RegExp('snow|sleet|ice|blizzard').hasMatch(_sky) || weather.snowChance > kLikelyRain;
  bool get rain => !RegExp('snow|sleet|ice|blizzard').hasMatch(_sky) && RegExp('rain|drizzle|shower|storm|thunder').hasMatch(_sky) ||
      weather.rainChance > kLikelyRain;
  bool get wet => rain || snow;

  /// What a jacket is for: the coldest hour still to come, or now.
  double get later {
    final by = weather.laterToday?.coldest.temp;
    return by == null || by >= weather.temp ? feels : feels - (weather.temp - by);
  }
}

String nameOf(Item i) => '${i['name']}'.toLowerCase();
bool _is(String name, String words) => RegExp(words).hasMatch(name);

/// The garment of the collection an idea shows, for its cloth and who wears it.
CatalogGarment? garmentOf(Item i) => _garments.putIfAbsent(nameOf(i), () {
      final name = nameOf(i), found = OutfitCatalog.current.garments.values.where((g) => name.endsWith(g.name.toLowerCase()));
      return found.isEmpty ? null : found.reduce((a, b) => b.name.length > a.name.length ? b : a);
    });
final _garments = <String, CatalogGarment?>{};
final _looks = {for (final l in OutfitCatalog.current.looks) l.id: l};

const _open = r'sandal|flip-?flop|slide|chappal|huarache|geta|zori|espadrille';
const _heavy = r'sweater|jumper|pullover|turtleneck|fisherman|cashmere|fleece|flannel|corduroy|velvet|tweed|hoodie|sweatshirt|cardigan|'
    r'chunky|mohair|puffer|parka|\bcoat|overcoat|shearling|sherpa|moleskin|beanie|wool|insulated|thermal|\btights';
const _realCoat = r'coat|parka|puffer|\bdown\b|shearling|insulated|sherpa|duffle|teddy';
const _lightCoat = 'raincoat|rain coat|trench|mac coat|evening coat';

/// What is wrong with one piece by itself, on this day and for this plan.
List<String> wrongWith(Item item, Occasion o, Air air, {bool traditional = false, bool onTheWay = false}) {
  final n = nameOf(item), type = Catalog.typeOf(item), g = garmentOf(item), t = air.feels;
  final cloth = '$n ${g?.material ?? ''}'.toLowerCase(), later = air.later;
  final shoes = type == 'Shoes', outer = type == 'Outerwear', gym = o == Occasion.workout;
  if (type == 'Accessory') {
    return [
      if (!traditional && _is(n, 'scarf|glove|beanie|wool tights') && !n.contains('silk') && t >= 16) 'too warm: $n',
      if (_is(n, r'sun hat|sunglass|baseball cap') && air.wet) 'sun things in the rain: $n',
      if (_is(n, 'umbrella') && !air.wet && !_is(air.weather.condition.toLowerCase(), 'rain|thunder|snow|sleet|ice')) 'umbrella on a dry day',
      if (gym && _is(n, 'umbrella|watch|necklace|earring|leather|clutch')) 'at the gym: $n',
    ];
  }
  if (traditional) {
    return [
      if (shoes && _is(n, _open) && t < 8 && !onTheWay) 'open shoes in the cold: $n',
      if (shoes && _is(cloth, 'straw|suede|velvet') && air.rain && !onTheWay) 'shoes the rain spoils: $n',
    ];
  }
  return [
    // Too warm.
    if (!shoes && (outer ? later : t) >= 24 && _is(cloth, _heavy) && !_is(n, 'raincoat|suit|blazer|trousers|tights|skirt|merino t-shirt')) 'too warm: $n',
    if (!shoes && (outer ? later : t) >= 27 && _is(cloth, 'velvet|corduroy|flannel|tweed|moleskin|sherpa|fleece')) 'too warm: $n',
    if (!shoes && (outer ? later : t) >= 24 && _is(n, 'leather|biker')) 'too warm: $n',
    if (shoes && t >= 27 && _is(n, r'\bboots?\b') && !_is(n, 'rain boots')) 'too warm: $n',
    if (outer && t >= 31 && !(air.rain && _is(cloth, 'rain|waterproof')) && !(t < 40 && _is(cloth, 'linen|seersucker|cotton'))) 'too warm: $n',
    if (outer && later >= 27 && !air.rain && !_is(n, 'blazer|suit')) 'too warm: $n',
    // Too cold.
    if (_is(n, r'\bshorts\b|tennis skirt') && t < (gym ? 8 : 18)) 'too cold: $n',
    if (shoes && _is(n, _open) && t < 14) 'too cold: $n',
    if (_is(cloth, 'linen|seersucker') && !n.contains('knit') && t < 13) 'too cold: $n',
    if (shoes && t < 5 && _is(cloth, 'canvas')) 'too cold: $n',
    if (shoes && t < -3 && !gym && _is(n, 'flat|loafer|heel|pump|ballet|mary jane') && !n.contains('boot')) 'too cold: $n',
    if (shoes && t < -12 && !gym && !_is(n, 'boot')) 'too cold: $n',
    if ({'T-shirt', 'Top'}.contains(type) && t < 12 && !gym && _is(n, 'tank|singlet|camisole|crop|cap-sleeve') && !(n.contains('cardigan') && t >= 2)) 'too cold: $n',
    // Rain and snow.
    if (shoes && air.wet && _is(n, _open)) 'open shoes in the wet: $n',
    if (shoes && air.wet && _is(cloth, 'suede|canvas|satin|velvet|straw')) 'shoes the wet spoils: $n',
    if (shoes && air.snow && t < 3 && _is(n, 'heel|loafer|pump|ballet|flats|oxford')) 'smooth soles in the snow: $n',
    if (outer && air.wet && _is(n, 'suede')) 'jacket the wet spoils: $n',
    // The plan.
    ...switch (o) {
      Occasion.office || Occasion.formal => [
          if (_is(n, r'\bshorts\b|ripped|hoodie|sweatshirt|graphic|\btank\b|flip|jogger|sweatpant|track|leggings|sequin|cocktail|gown|'
              r'velvet|dinner|lace top|cropped (white )?(t-?shirt|tee|top)|band t|strappy|biker|leather pants|leather-look|combat|ski |gym|training|running|raglan'))
            'wrong for the office: $n',
          if (o == Occasion.formal && (type == 'T-shirt' || _is(n, 'jean|denim|sneaker|trainer'))) 'wrong for business: $n',
        ],
      Occasion.wedding => [
          if (_is(n, r'\bshorts\b|jean|denim|hoodie|sweatshirt|graphic|\btank\b|flip|jogger|sweatpant|track|leggings|sneaker|trainer|gym|running|'
                  r'combat|hiking|cargo|training|ski ') ||
              type == 'T-shirt')
            'wrong for a wedding: $n',
        ],
      Occasion.date || Occasion.party || Occasion.festival => [
          if (_is(n, r'training|running|\bgym|track pants|sweatpant|legging|hiking|ski |lounge|pajama|dri-fit|yoga|performance|trail|cycling'))
            'sportswear: $n',
        ],
      Occasion.workout => [
          if (type == 'Dress' && !n.contains('tennis') || _is(n, 'jean|denim|blazer|blouse|leather|dress shirt|silk|satin|sequin|lace|suit|leather pants|'
              'heel|loafer|sandal|boot|chino|trousers|corduroy|skirt|flannel|cable|cardigan') && !_is(n, 'tennis') || _is(n, 'coat') && t > 0)
            'not for training: $n',
        ],
      _ => [
          if (_is(n, r'gown|cocktail|sequin|dinner|tuxedo|\btie\b|evening|patent|pajama|lounge|insulated training|cycling')) 'too much for the day: $n',
        ],
    },
  ];
}

/// Everything wrong with an outfit. [wardrobe] is what it was picked from, when
/// it was picked from their own clothes: then only what a better piece they own
/// would have solved counts.
List<String> objections(
  RecommendationResult r,
  Occasion o,
  Air air, {
  bool? womens, // null for someone who wants both
  List<Item>? wardrobe,
}) {
  final look = _looks[r.look];
  final own = wardrobe != null, t = air.feels, items = r.items;
  final traditional = look?.place != null || items.any((i) => Catalog.typeOf(i) == 'Traditional');
  final wrong = <String>[];

  String slot(Item i) => switch (Catalog.typeOf(i)) { 'T-shirt' || 'Hoodie' => 'Top', final type => type };
  bool fine(Item i) => wrongWith(i, o, air).isEmpty;
  bool has(String kind, [String words = '']) => (wardrobe ?? const []).any((i) => slot(i) == kind && _is(nameOf(i), words) && fine(i));

  if (items.isEmpty) return ['nothing at all'];
  for (final (n, i) in items.indexed) {
    final slotOf = slot(i);
    if (own && slotOf == 'Traditional') continue;
    final better = !own ||
        switch (slotOf) {
          'Outerwear' => t >= 18 || has('Outerwear'),
          'Accessory' => true,
          'Dress' => has('Top') && has('Pants'),
          _ => has(slotOf),
        };
    if (better) wrong.addAll(wrongWith(i, o, air, traditional: traditional && !own,
        // The dress stays as it is worn there, when closed shoes are advised for the way.
        onTheWay: n < r.reasons.length && r.reasons[n].contains('closed shoes on the way')));
  }

  final names = [for (final i in items) nameOf(i)];
  List<Item> of(Set<String> types) => [for (final i in items) if (types.contains(Catalog.typeOf(i))) i];
  final layers = of(const {'Outerwear'}), shoes = of(const {'Shoes'}).firstOrNull;
  final upper = of(const {'Top', 'T-shirt', 'Hoodie', 'Dress'}), body = of(const {'Top', 'T-shirt', 'Hoodie', 'Dress', 'Pants'});
  final whole = traditional || upper.any((i) => Catalog.typeOf(i) == 'Dress') || upper.isNotEmpty && of(const {'Pants'}).isNotEmpty;
  if (!whole && (!own || has('Dress') || has('Top') && has('Pants'))) wrong.add('not a whole outfit');
  if (shoes == null && (!own || has('Shoes'))) wrong.add('no shoes');

  // Warm enough?
  final gym = o == Occasion.workout;
  final coat = layers.any((i) => _is(nameOf(i), _realCoat) && !(_is(nameOf(i), _lightCoat) && !nameOf(i).contains('insulated')));
  if (!traditional) {
    if (t < (gym ? 3 : 10) && layers.isEmpty && (!own || has('Outerwear'))) wrong.add('no layer');
    if (t < (gym ? -8 : 0) && layers.isNotEmpty && !coat && !(gym && _is(names.join(), 'running jacket')) && (!own || wardrobe.any((i) => slot(i) == 'Outerwear' && _is(nameOf(i), _realCoat) && !_is(nameOf(i), _lightCoat) && fine(i)))) {
      wrong.add('no real coat');
    }
    final bare = body.any((i) => Catalog.typeOf(i) == 'Dress' || nameOf(i).contains('skirt')) && !names.any((n) => n.contains('tights'));
    final long = _is(names.join(), 'maxi|gown') || _is(names.join(), 'knee-high') && names.join().contains('midi');
    if (t < (own ? 6 : 10) && bare && !long && (!own || has('Pants', r'jean|trouser|chino|pants'))) wrong.add('bare legs in the cold');
  }

  // Prints and colors.
  bool print_(Item i) =>
      garmentOf(i)?.id != null && !own && const {'gingham', 'striped', 'flannel shirt', 'flannel pajama', 'tartan', 'graphic', 'printed', 'breton', 'pinstripe'}.any(nameOf(i).contains) ||
      _is(nameOf(i), r'striped?\b|check|floral|print|plaid|tartan|flannel shirt|leopard|polka');
  if (!traditional && [for (final i in [...body, ...layers]) if (print_(i)) nameOf(i).split(' ').last == 'trousers' ? 'suit' : nameOf(i)].length > 1 &&
      !_is(names.join(), 'pinstripe suit') && !_is(names.join(), 'pajama')) {
    wrong.add('two prints');
  }
  final mix = Harmony.of([for (final i in [...body, ...layers]) swatchIn('${i['name']}')], shoes: shoes == null ? null : swatchIn('${shoes['name']}'));
  if (!traditional && mix.score < 0.45) wrong.add('colors that fight');
  final belt = names.where((n) => n.contains('belt')).firstOrNull, foot = shoes == null ? '' : nameOf(shoes);
  if (!own && belt != null && belt.contains('leather') && (belt.contains('black') && _is(foot, 'brown|camel|chocolate') ||
      _is(belt, 'chocolate|camel') && foot.contains('black'))) {
    wrong.add('belt and shoes don’t match');
  }

  // Who wears it.
  if (womens != null && !own) {
    final not = womens ? 'men' : 'women';
    for (final i in items) {
      if (garmentOf(i)?.who == not && !(look?.place != null)) wrong.add('made for $not: ${nameOf(i)}');
    }
    if (look != null && look.womens != womens) wrong.add('a look for the others');
  }
  if (o == Occasion.wedding && womens != false && !traditional) {
    final lead = upper.firstOrNull;
    final white = lead != null && _is(nameOf(lead), 'white|cream|ivory');
    final dressed = lead != null && (Catalog.typeOf(lead) == 'Dress' || of(const {'Pants'}).any((i) => _is(nameOf(i), 'white|cream|ivory|stone')));
    if (white && dressed && (womens ?? look?.womens ?? false)) wrong.add('a guest in white');
  }

  return [...wrong, ..._untrue(r, air, own: own, layered: layers.isNotEmpty), ..._contradicted(r, air, training: gym)];
}

/// Reasons that aren't so.
List<String> _untrue(RecommendationResult r, Air air, {required bool own, required bool layered}) {
  final out = <String>[], t = air.feels;
  final sky = air.weather.condition.toLowerCase();
  for (final (at, why) in r.reasons.indexed) {
    final n = nameOf(r.items[at]), type = Catalog.typeOf(r.items[at]);
    void no(String what) => out.add('untrue: $what');
    if (why.contains('Warm enough') && !why.contains('bare legs') && (garmentOf(r.items[at])?.low ?? (_is(n, 'linen|t-shirt|tank|tee|silk|satin|lace') ? 16 : -40)) > max(t, 11)) {
      no('thin, but called warm');
    }
    if (why.contains('Warm enough for bare legs') && (t < 18 || t >= 32)) no('warm enough for bare legs');
    if (why.contains('comfortable at') && t < 6) no('comfortable in the cold');
    if (why.contains('Light enough') && !why.contains(' by ') && _is(n, _heavy) && !_is(n, 'suit|blazer|trousers')) no('heavy, but called light');
    if (why.contains('It breathes') && _is(n, 'polyester|nylon|satin|silk')) no('breathes');
    if (_is(why, 'rain(ing)? (is|right|around)|rain around|raining') && !air.rain && !sky.contains('rain')) no('rain');
    if (_is(why, 'raining right now') && _is(sky, 'possible|nearby|snow|sleet|ice|outbreak')) no('raining right now');
    if (why.contains('Closed shoes') && _is(n, _open)) no('closed shoes');
    if (type == 'Outerwear' && why.contains('Keeps the rain off') && !_is('$n ${garmentOf(r.items[at])?.material}', 'rain|waterproof|trench|parka|anorak|wax|mac|coach')) no('keeps the rain off');
    if (why.contains('matches the shoes') && !_is(n, 'belt|bag|glove|tote|backpack')) no('matches');
  }
  if (!layered && r.reasoning.contains('the layer can come off')) out.add('untrue: a layer that isn’t there');
  if (own) {
    final calls = RegExp(r'calls for [^:]*: ([^.]+)\.').firstMatch(r.reasoning)?.group(1);
    if (calls != null && !r.items.any((i) => i['name'] == calls)) out.add('untrue: calls for what isn’t worn');
  }
  return out;
}

/// "What to skip" and the headline against what is worn.
List<String> _contradicted(RecommendationResult r, Air air, {required bool training}) {
  final out = <String>[];
  Iterable<Item> of(Set<String> types) => r.items.where((i) => types.contains(Catalog.typeOf(i)));
  final shoes = of(const {'Shoes'}), upper = of(const {'Top', 'T-shirt', 'Hoodie', 'Outerwear', 'Dress', 'Traditional'});
  String cloth(Item i) => '${nameOf(i)} ${garmentOf(i)?.material ?? ''}'.toLowerCase();
  bool any(Iterable<Item> of, String words) => of.any((i) => _is(cloth(i), words));
  for (final a in r.avoid) {
    final against = switch (a.what) {
      'Shorts and sandals' => any(shoes, _open) || any(r.items, r'\bshorts\b'),
      'Shorts' => any(r.items, r'\bshorts\b'),
      'Shoes with smooth soles' => any(shoes, 'heel|loafer|oxford|pump|ballet|slipper|pointed flat|mary jane'),
      'Suede and canvas shoes' => any(shoes, 'suede|canvas|espadrille|desert boot|driving'),
      'Heavy knits' => any(upper, r'sweater|jumper|\bknit|fleece|flannel|hoodie|sweatshirt|cardigan|puffer|\bcoat|parka|turtleneck|pullover'),
      'Dark tops in strong sun' => upper.any((i) => _is(nameOf(i), r'\bblack|\bnavy|charcoal|chocolate')),
      'Polyester and nylon' => any(of(const {'Top', 'T-shirt', 'Dress', 'Pants', 'Outerwear'}), 'polyester|nylon'),
      'A thick coat' => any(of(const {'Outerwear'}), 'wool coat|overcoat|parka|puffer|teddy|down '),
      'Wide-brimmed hats' => any(r.items, r'sun hat|straw hat|brim|sombrero|fedora'),
      'Gym clothes' => any(r.items, r'training|\bgym|track|leggings|yoga|sweatpants'),
      'A full suit' => any(r.items, 'suit jacket|suit trousers|tuxedo'),
      'Stiff dress shoes' => any(shoes, 'oxford|heel|derby|pump|brogue|monk|patent'),
      'Sneakers' => any(shoes, 'sneaker|trainer|running'),
      'Ripped jeans' => any(r.items, 'ripped'),
      'T-shirts and hoodies' => of(const {'T-shirt', 'Hoodie'}).isNotEmpty,
      'Jeans and T-shirts' => of(const {'T-shirt', 'Hoodie'}).isNotEmpty || any(r.items, 'jean|denim'),
      'An all-white outfit' => upper.isNotEmpty && upper.every((i) => _is(nameOf(i), 'white|cream|ivory')) && r.items.any((i) => Catalog.typeOf(i) == 'Pants' && _is(nameOf(i), 'white|cream|ivory')),
      'Thick cotton' => any(of(const {'Top', 'T-shirt', 'Hoodie', 'Pants'}), 'cotton|sweatshirt|hoodie') && !any(r.items, 'training hoodie'),
      'Boots and dress shoes' => any(shoes, 'boot|sandal|heel|oxford|loafer'),
      'Tight waistbands' => any(r.items, 'skinny'),
      final w when w.endsWith('near your face') =>
        upper.any((i) => w.toLowerCase().replaceAll(' near your face', '').split(' and ').any(nameOf(i).startsWith)),
      _ => false,
    };
    if (against) out.add('skips what is worn: ${a.what}');
  }
  final advised = r.reasons.any((w) => w.contains('closed shoes on the way'));
  if (air.weather.daily.isNotEmpty && r.look != null) {
    final tip = todayHeadline(air.weather);
    if (_is(tip.toLowerCase(), 'closed shoes') && any(shoes, _open) && !advised) out.add('against the headline: open shoes');
    if (_is(tip.toLowerCase(), 'waterproof layer') && air.feels < 24 &&
        !r.items.any((i) => Catalog.typeOf(i) == 'Outerwear' && garmentOf(i)?.rain == 2) && !training && // a rainy day's training is indoors, or in a light shell
        !any(of(const {'Outerwear', 'Accessory'}), 'rain|waterproof|trench|wax|mac coat|parka|umbrella')) {
      out.add('against the headline: nothing for the rain');
    }
    if (_is(tip, 'Waterproof layer') && air.feels >= 27 && of(const {'Outerwear'}).isEmpty) out.add('against the headline: no waterproof layer');
  }
  return out;
}
