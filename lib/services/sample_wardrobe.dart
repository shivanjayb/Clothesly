import 'outfit_photos.dart';
import 'style_profile.dart';

/// The pieces "Load a sample wardrobe" adds: name, category, then the photo to
/// look up in the library. A test checks that every one of them has its photo.
typedef SamplePiece = ({String name, String category, String garment, String? colour, String who});

SamplePiece _p(String name, String category, String garment, [String? colour, String who = 'any']) =>
    (name: name, category: category, garment: garment, colour: colour, who: who);

final samplePieces = <SamplePiece>[
  _p('Classic White T-shirt', 'T-shirt - Minimalist', 'cotton t-shirt', 'White'),
  _p('Teal T-shirt', 'T-shirt - Casual', 'cotton t-shirt', 'Teal'),
  _p('Navy Knit Sweater', 'Top - Minimalist', 'fine-knit sweater', 'Navy'),
  _p('Cream Hoodie', 'Hoodie - Casual', 'hoodie', 'Cream'),
  _p('Blue Jeans', 'Pants - Casual', 'blue jeans'),
  _p('White Sneakers', 'Shoes - Casual', 'white sneakers'),
  _p('Running Shoes', 'Shoes - Sporty', 'running shoes'),
  _p('Leather Boots', 'Shoes - Streetwear', 'leather boots'),
  _p('Black Umbrella', 'Accessory', 'black umbrella'),
  _p('Sunglasses', 'Accessory', 'sunglasses'),
  _p('Camel Wool Scarf', 'Accessory', 'wool scarf', 'Camel'),

  _p('White Linen Shirt', 'Top - Casual', 'linen shirt', 'White', 'man'),
  _p('Navy Polo Shirt', 'Top - Casual', 'polo shirt', 'Navy', 'man'),
  _p('Powder Blue Oxford Shirt', 'Top - Formal', 'oxford shirt', 'Powder blue', 'man'),
  _p('Black Training T-shirt', 'T-shirt - Sporty', 'sweat-wicking t-shirt', 'Black', 'man'),
  _p('Denim Jacket', 'Outerwear - Casual', 'denim jacket', null, 'man'),
  _p('Black Bomber Jacket', 'Outerwear - Streetwear', 'bomber jacket', 'Black', 'man'),
  _p('Navy Blazer', 'Outerwear - Formal', 'blazer', 'Navy', 'man'),
  _p('Stone Chinos', 'Pants - Minimalist', 'chinos', 'Stone', 'man'),
  _p('Charcoal Tailored Trousers', 'Pants - Formal', 'tailored trousers', 'Charcoal', 'man'),
  _p('Stone Cotton Shorts', 'Pants - Casual', 'cotton shorts', 'Stone', 'man'),
  _p('Black Training Shorts', 'Pants - Sporty', 'training shorts', 'Black', 'man'),
  _p('Black Oxford Shoes', 'Shoes - Formal', 'black oxford shoes', null, 'man'),
  _p('Leather Sandals', 'Shoes - Casual', 'leather sandals', null, 'man'),

  _p('Cream Silk Blouse', 'Top - Formal', 'silk blouse', 'Cream', 'woman'),
  _p('White Linen Shirt', 'Top - Casual', 'linen shirt', 'White', 'woman'),
  _p('Black Running Jacket', 'Outerwear - Sporty', 'running jacket', 'Black', 'woman'),
  _p('Denim Jacket', 'Outerwear - Casual', 'denim jacket', null, 'woman'),
  _p('Camel Wool Coat', 'Outerwear - Formal', 'wool coat', 'Camel', 'woman'),
  _p('Black Tailored Trousers', 'Pants - Formal', 'tailored trousers', 'Black', 'woman'),
  _p('Sage Linen Trousers', 'Pants - Minimalist', 'linen trousers', 'Sage', 'woman'),
  _p('Black Running Tights', 'Pants - Sporty', 'running tights', 'Black', 'woman'),
  _p('White Cotton Shorts', 'Pants - Casual', 'cotton shorts', 'White', 'woman'),
  _p('Navy Midi Dress', 'Dress - Minimalist', 'midi dress', 'Navy', 'woman'),
  _p('Coral Cotton Dress', 'Dress - Casual', 'cotton dress', 'Coral', 'woman'),
  _p('Black Heels', 'Shoes - Formal', 'black heels', null, 'woman'),
  _p('Leather Sandals', 'Shoes - Casual', 'leather sandals', null, 'woman'),
];

/// Sample pieces for what someone likes to wear, each named only once.
List<({SamplePiece piece, OutfitPhoto? photo})> sampleWardrobe(OutfitPhotos photos, Wears wears) {
  final names = <String>{};
  return [
    for (final p in samplePieces)
      if (p.who == 'any' || wears == Wears.both || (p.who == 'man') == (wears == Wears.menswear))
        if (names.add(p.name)) (piece: p, photo: photos.of(p.garment, who: p.who, colour: p.colour)),
  ];
}
