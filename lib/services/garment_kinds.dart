import 'dart:math';

/// What `GarmentReader` can tell apart.
///
/// `tool/garments/build.py` reads this list and [garmentColours] and builds the
/// words into the sorting model, in this order: rebuild the model after changing
/// [looksLike] or adding, removing or moving a line.
class GarmentKind {
  final String name; // what people call it
  final String type; // one of `Catalog.types`, or empty when it isn't something to wear
  final String style; // one of `Catalog.styles`
  final String looksLike; // the words the model compares the picture with
  const GarmentKind(this.name, this.type, this.style, this.looksLike);

  bool get isClothing => type.isNotEmpty;
}

const garmentKinds = [
  GarmentKind('t-shirt', 'T-shirt', 'Casual', 't-shirt'),
  GarmentKind('tank top', 'T-shirt', 'Sporty', 'sleeveless tank top'),
  GarmentKind('sports top', 'T-shirt', 'Sporty', 'sports jersey'),
  GarmentKind('shirt', 'Top', 'Casual', 'button-up shirt with a collar'),
  GarmentKind('shirt', 'Top', 'Casual', 'linen shirt'),
  GarmentKind('dress shirt', 'Top', 'Formal', 'formal dress shirt'),
  GarmentKind('polo shirt', 'Top', 'Casual', 'polo shirt'),
  GarmentKind('blouse', 'Top', 'Formal', 'blouse'),
  GarmentKind('sweater', 'Top', 'Casual', 'knitted sweater'),
  GarmentKind('turtleneck', 'Top', 'Minimalist', 'turtleneck sweater'),
  GarmentKind('cardigan', 'Top', 'Casual', 'cardigan'),
  GarmentKind('waistcoat', 'Top', 'Formal', 'waistcoat'),
  GarmentKind('hoodie', 'Hoodie', 'Casual', 'hoodie'),
  GarmentKind('sweatshirt', 'Hoodie', 'Casual', 'sweatshirt'),
  GarmentKind('jacket', 'Outerwear', 'Casual', 'jacket with a zipper'),
  GarmentKind('denim jacket', 'Outerwear', 'Casual', 'denim jacket'),
  GarmentKind('bomber jacket', 'Outerwear', 'Streetwear', 'bomber jacket'),
  GarmentKind('puffer jacket', 'Outerwear', 'Casual', 'puffer jacket'),
  GarmentKind('leather jacket', 'Outerwear', 'Streetwear', 'leather jacket'),
  GarmentKind('running jacket', 'Outerwear', 'Sporty', 'windbreaker'),
  GarmentKind('blazer', 'Outerwear', 'Formal', 'blazer'),
  GarmentKind('suit jacket', 'Outerwear', 'Formal', 'suit jacket'),
  GarmentKind('coat', 'Outerwear', 'Formal', 'wool coat'),
  GarmentKind('trench coat', 'Outerwear', 'Formal', 'trench coat'),
  GarmentKind('jeans', 'Pants', 'Casual', 'pair of blue jeans'),
  GarmentKind('trousers', 'Pants', 'Formal', 'pair of trousers'),
  GarmentKind('chinos', 'Pants', 'Casual', 'pair of chino pants'),
  GarmentKind('joggers', 'Pants', 'Sporty', 'pair of sweatpants'),
  GarmentKind('leggings', 'Pants', 'Sporty', 'pair of leggings'),
  GarmentKind('shorts', 'Pants', 'Casual', 'pair of shorts'),
  GarmentKind('skirt', 'Pants', 'Casual', 'skirt'),
  GarmentKind('dress', 'Dress', 'Casual', 'dress'),
  GarmentKind('gown', 'Dress', 'Formal', 'evening gown'),
  GarmentKind('jumpsuit', 'Dress', 'Casual', 'jumpsuit'),
  GarmentKind('saree', 'Traditional', 'Formal', 'silk saree'),
  GarmentKind('lehenga choli', 'Traditional', 'Formal', 'lehenga choli'),
  GarmentKind('kurta', 'Traditional', 'Casual', 'long kurta'),
  GarmentKind('salwar suit', 'Traditional', 'Casual', 'salwar kameez'),
  GarmentKind('sherwani', 'Traditional', 'Formal', 'embroidered sherwani'),
  GarmentKind('dhoti', 'Traditional', 'Formal', 'folded white dhoti with a border'),
  GarmentKind('kimono', 'Traditional', 'Formal', 'kimono'),
  GarmentKind('ao dai', 'Traditional', 'Formal', 'ao dai'),
  GarmentKind('hanbok', 'Traditional', 'Formal', 'hanbok'),
  GarmentKind('agbada', 'Traditional', 'Formal', 'agbada robe'),
  GarmentKind('sneakers', 'Shoes', 'Casual', 'pair of sneakers'),
  GarmentKind('running shoes', 'Shoes', 'Sporty', 'pair of running shoes'),
  GarmentKind('loafers', 'Shoes', 'Formal', 'pair of loafers'),
  GarmentKind('oxford shoes', 'Shoes', 'Formal', 'pair of black leather oxford shoes'),
  GarmentKind('heels', 'Shoes', 'Formal', 'pair of high heels'),
  GarmentKind('boots', 'Shoes', 'Casual', 'pair of boots'),
  GarmentKind('sandals', 'Shoes', 'Casual', 'pair of sandals'),
  GarmentKind('juttis', 'Shoes', 'Formal', 'pair of embroidered punjabi jutti shoes'),
  GarmentKind('scarf', 'Accessory', 'Casual', 'scarf'),
  GarmentKind('sunglasses', 'Accessory', 'Casual', 'pair of sunglasses'),
  GarmentKind('umbrella', 'Accessory', 'Casual', 'umbrella'),
  GarmentKind('cap', 'Accessory', 'Casual', 'baseball cap'),
  GarmentKind('beanie', 'Accessory', 'Casual', 'beanie'),
  GarmentKind('hat', 'Accessory', 'Casual', 'hat with a brim'),
  GarmentKind('necklace', 'Accessory', 'Formal', 'gold necklace'),
  GarmentKind('bangles', 'Accessory', 'Formal', 'gold bangles'),
  GarmentKind('earrings', 'Accessory', 'Formal', 'pair of earrings'),
  GarmentKind('belt', 'Accessory', 'Formal', 'leather belt'),
  GarmentKind('bag', 'Accessory', 'Casual', 'handbag'),
  GarmentKind('backpack', 'Accessory', 'Casual', 'backpack'),
  GarmentKind('tie', 'Accessory', 'Formal', 'necktie'),
  GarmentKind('bow tie', 'Accessory', 'Formal', 'bow tie'),
  GarmentKind('watch', 'Accessory', 'Formal', 'wrist watch'),
  GarmentKind('gloves', 'Accessory', 'Casual', 'pair of gloves'),
  GarmentKind('socks', 'Accessory', 'Casual', 'pair of socks'),
  GarmentKind('face mask', 'Accessory', 'Casual', 'white n95 face mask'),

  // Two pieces worn together, so the picture should be split.
  GarmentKind('outfit', '', '', 'person wearing a t-shirt and jeans'),
  GarmentKind('outfit', '', '', 'person wearing a shirt and trousers'),
  GarmentKind('outfit', '', '', 'person wearing a top and shorts'),
  GarmentKind('outfit', '', '', 'person wearing a top and a skirt'),
  GarmentKind('outfit', '', '', 'man in a suit'),
  GarmentKind('outfit', '', '', 'person wearing a jacket and pants'),

  // Things that lie around clothes.
  GarmentKind('something else', '', '', 'piece of furniture'),
  GarmentKind('something else', '', '', 'blank wall'),
  GarmentKind('something else', '', '', 'floor'),
  GarmentKind('something else', '', '', 'plant'),
  GarmentKind('something else', '', '', 'hand'),
  GarmentKind('something else', '', '', 'face'),
  GarmentKind('something else', '', '', 'bottle'),
  GarmentKind('something else', '', '', 'phone'),
  GarmentKind('something else', '', '', 'book'),
  GarmentKind('something else', '', '', 'pillow on a bed'),
  GarmentKind('something else', '', '', 'curtain'),
  GarmentKind('something else', '', '', 'empty clothes hanger'),
  GarmentKind('something else', '', '', 'car'),
  GarmentKind('something else', '', '', 'building'),
  GarmentKind('something else', '', '', 'cardboard box'),
  GarmentKind('something else', '', '', 'cup of coffee'),
  GarmentKind('something else', '', '', 'dog'),
];

/// A color a piece can have, by the name the app gives it.
class GarmentColour {
  final String name; // as in `styleColors` or `everydayColours`
  final String looksLike; // words the model compares the picture with, one or more
  final (double, double, double) seen; // Lab of such cloth in photos, darker and duller than its swatch
  final double common; // 0 for the color most clothes have, less for rarer ones
  const GarmentColour(this.name, this.looksLike, this.seen, this.common);

  /// Two photos of a bright color differ more than two of a quiet one.
  double get spread => 3 + 0.15 * sqrt(seen.$2 * seen.$2 + seen.$3 * seen.$3);

  /// How unlike cloth of this color [lab] is: 1 is an ordinary difference
  /// between two photos.
  double far((double, double, double) lab) => sqrt(
      pow((lab.$1 - seen.$1) / 11, 2) + pow((lab.$2 - seen.$2) / spread, 2) + pow((lab.$3 - seen.$3) / spread, 2));
}

/// The two columns of numbers were measured, not chosen: tool/garments/README.md
/// says how.
const garmentColours = [
  GarmentColour('Navy', 'navy blue|dark blue', (28, 4, -13), -0.2),
  GarmentColour('Charcoal', 'charcoal gray|dark gray', (29, 1, -3), -0.5),
  GarmentColour('Black', 'black', (15, 0, -1), 0.0),
  GarmentColour('White', 'white', (79, 1, 1), -0.1),
  GarmentColour('Powder blue', 'light blue|powder blue|pale blue', (69, -1, -12), -1.2),
  GarmentColour('Cobalt', 'cobalt blue|royal blue', (33, 15, -37), -1.2),
  GarmentColour('Emerald', 'emerald green|dark green', (43, -26, 8), -1.4),
  GarmentColour('Lavender', 'lavender|light purple', (64, 12, -14), -1.6),
  GarmentColour('Plum', 'plum|dark purple', (30, 21, -9), -1.6),
  GarmentColour('Rose', 'dusty rose|rose pink', (55, 24, 1), -1.3),
  GarmentColour('Burgundy', 'burgundy|dark red', (27, 27, 8), -1.2),
  GarmentColour('Teal', 'teal|dark turquoise', (41, -14, -7), -1.4),
  GarmentColour('Sage', 'sage green|pale green', (59, -7, 8), -1.3),
  GarmentColour('Stone', 'stone colored|light taupe|light greige', (68, 1, 6), -0.6),
  GarmentColour('Cream', 'cream colored|off-white|ivory', (77, 1, 9), -0.5),
  GarmentColour('Camel', 'camel|tan', (58, 7, 20), -1.4),
  GarmentColour('Olive', 'olive green|dark khaki green', (41, -5, 17), -1.0),
  GarmentColour('Chocolate', 'dark brown|chocolate brown', (26, 8, 10), -1.4),
  GarmentColour('Mustard', 'mustard yellow', (62, 5, 44), -1.6),
  GarmentColour('Rust', 'rust colored|burnt orange', (43, 26, 26), -2.2),
  GarmentColour('Coral', 'coral|salmon pink', (57, 31, 20), -1.3),
  GarmentColour('Gray', 'gray|light gray', (54, 0, -2), -0.3),
  GarmentColour('Beige', 'beige|khaki', (66, 2, 14), -0.6),
  GarmentColour('Brown', 'brown', (35, 10, 14), -0.9),
  GarmentColour('Turquoise', 'turquoise', (56, -21, -5), -1.7),
  GarmentColour('Blue', 'blue', (42, 4, -23), -0.5),
  GarmentColour('Green', 'green', (45, -21, 12), -1.2),
  GarmentColour('Red', 'red', (40, 40, 20), -0.7),
  GarmentColour('Pink', 'pink', (60, 22, 1), -0.8),
  GarmentColour('Orange', 'orange', (55, 23, 34), -1.6),
  GarmentColour('Yellow', 'yellow', (68, 2, 44), -1.2),
  GarmentColour('Purple', 'purple', (40, 22, -24), -1.6),
];
