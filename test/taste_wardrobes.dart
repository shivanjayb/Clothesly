/// Clothes people own, for `taste_test.dart`: the first few of each list are
/// what someone adds first, and the whole of it is a full wardrobe.
library;

List<Map<String, dynamic>> _pieces(String list) => [
      for (final line in list.trim().split('\n'))
        for (final name in line.substring(line.indexOf(':') + 1).split(','))
          {'name': name.trim(), 'category': line.substring(0, line.indexOf(':')).trim()},
    ];

List<Map<String, dynamic>> _wardrobe(List<String> first, String all, int size) {
  final every = _pieces(all);
  final order = [
    for (final n in first) every.firstWhere((p) => p['name'] == n),
    for (final p in every) if (!first.contains(p['name'])) p,
  ];
  // Beyond the first few, take evenly from every kind.
  final rest = order.skip(first.length).toList(), more = size - first.length;
  return [
    for (final (i, p) in [
      ...order.take(size.clamp(0, first.length)),
      if (more > 0) for (var i = 0; i < more; i++) rest[i * rest.length ~/ more],
    ].indexed)
      {...p, 'id': '$i'},
  ];
}

List<Map<String, dynamic>> menswear(int size) => _wardrobe(_firstMen, _men, size);
List<Map<String, dynamic>> womenswear(int size) => _wardrobe(_firstWomen, _women, size);

const _firstMen = ['White T-shirt', 'Blue jeans', 'White sneakers', 'Grey hoodie', 'Black shorts', 'Navy blazer', 'Light blue Oxford shirt', 'Beige chinos'];
const _firstWomen = ['Black T-shirt', 'Blue jeans', 'White sneakers', 'Beige trench coat', 'Black midi dress', 'Leather sandals', 'Cream sweater', 'White blouse'];

const _men = '''
T-shirt - Casual: White T-shirt, Black T-shirt, Navy striped T-shirt, Olive T-shirt, Grey henley, Red graphic tee, Mustard tee, Long-sleeve black tee
T-shirt - Sporty: Blue running T-shirt, Black gym tank top, Grey dri-fit tee, White training T-shirt
T-shirt - Streetwear: Oversized black tee, Washed band T-shirt
T-shirt - Minimalist: Plain white tee
Top - Casual: White linen shirt, Red flannel shirt, Denim shirt, Navy polo shirt, Green polo, Floral summer shirt, Checked shirt, Navy wool sweater, Oatmeal cable-knit sweater, Grey cotton jumper
Top - Formal: Light blue Oxford shirt, White dress shirt, Pink dress shirt, Striped business shirt, Charcoal merino turtleneck, Burgundy V-neck sweater
Top - Minimalist: Black fine-knit sweater, White band-collar shirt, Beige linen shirt
Top - Streetwear: Black bowling shirt
Hoodie - Casual: Grey hoodie, Navy zip hoodie, Green sweatshirt
Hoodie - Streetwear: Oversized cream hoodie
Hoodie - Sporty: Black training hoodie
Outerwear - Casual: Blue denim jacket, Black puffer jacket, Navy rain jacket, Olive parka, Green field jacket, Beige harrington jacket
Outerwear - Formal: Navy blazer, Charcoal wool coat, Grey suit jacket, Beige trench coat, Camel overcoat
Outerwear - Streetwear: Black leather jacket, Black bomber jacket
Outerwear - Sporty: Black windbreaker, Running jacket
Outerwear - Minimalist: Beige linen blazer
Pants - Casual: Blue jeans, Beige chinos, Navy chinos, Black shorts, Khaki shorts, Beige linen trousers, Olive cargo pants, Brown corduroy trousers, Light wash jeans, Denim shorts
Pants - Formal: Charcoal trousers, Grey suit trousers, Black dress pants, Navy wool trousers
Pants - Minimalist: Black jeans, Stone chinos
Pants - Streetwear: Ripped jeans, Black joggers
Pants - Sporty: Running shorts, Black track pants, Grey sweatpants
Shoes - Casual: White sneakers, Navy canvas sneakers, Brown leather sandals, Flip-flops, Brown desert boots, Boat shoes
Shoes - Formal: Black Oxford shoes, Brown loafers, Brown brogues, Black derby shoes
Shoes - Sporty: Running shoes, Black gym trainers
Shoes - Minimalist: Black Chelsea boots, White leather sneakers
Shoes - Streetwear: Black high-top sneakers, Black combat boots
Shoes - Outdoor: Brown hiking boots
Accessory - Casual: Black umbrella, Sunglasses, Navy beanie, Grey wool scarf, Brown belt, Black leather gloves
Traditional - Formal: White kurta, Navy silk kurta, Beige churidar
''';

const _women = '''
T-shirt - Casual: Black T-shirt, White T-shirt, Striped long-sleeve tee, Pink graphic tee, Grey V-neck tee, Yellow tee
T-shirt - Sporty: Purple running top, Black gym tank, White training T-shirt
T-shirt - Streetwear: Cropped white tee
T-shirt - Minimalist: Beige ribbed tank top
Top - Casual: White linen shirt, Floral blouse, Denim shirt, Cream sweater, Green cardigan, Navy striped knit top, Red flannel shirt, Lavender cotton blouse, Camel chunky knit jumper
Top - Formal: White blouse, Black silk blouse, Light blue shirt, Burgundy turtleneck, Pink satin blouse
Top - Minimalist: Black fine-knit sweater, Beige linen top, Grey cashmere sweater
Top - Streetwear: Black lace top, Sequin top
Hoodie - Casual: Grey hoodie, Pink sweatshirt
Hoodie - Sporty: Black zip hoodie
Outerwear - Casual: Blue denim jacket, Navy puffer coat, Green parka, Yellow raincoat, Cream teddy coat
Outerwear - Formal: Beige trench coat, Black blazer, Camel wool coat, Navy blazer
Outerwear - Streetwear: Black leather jacket, Green bomber jacket
Outerwear - Sporty: Black running jacket
Outerwear - Minimalist: Oversized beige blazer
Pants - Casual: Blue jeans, Black skinny jeans, White wide-leg jeans, Beige linen trousers, Denim shorts, White cotton shorts, Denim skirt, Floral midi skirt, Olive cargo pants
Pants - Formal: Black trousers, Navy wide-leg trousers, Grey pencil skirt, Beige tailored trousers
Pants - Minimalist: Cream trousers, Black midi skirt, Satin slip skirt
Pants - Streetwear: Black leather pants, Grey joggers
Pants - Sporty: Black leggings, Navy yoga pants, Running shorts
Dress - Casual: White summer dress, Floral wrap dress, Denim dress, Striped T-shirt dress, Red cotton dress, Yellow maxi dress
Dress - Formal: Navy sheath dress, Emerald cocktail dress, Burgundy velvet dress
Dress - Minimalist: Black midi dress, Grey sweater dress
Dress - Streetwear: Black sequin mini dress
Shoes - Casual: White sneakers, Leather sandals, Canvas espadrilles, Brown ankle boots, Flip-flops, Tan ballet flats
Shoes - Formal: Black heels, Nude pumps, Black pointed flats, Black loafers
Shoes - Sporty: Running shoes
Shoes - Minimalist: Black Chelsea boots, White leather sneakers
Shoes - Streetwear: Black combat boots, Gold strappy heels
Accessory - Casual: Black umbrella, Sunglasses, Cream beanie, Grey wool scarf, Straw hat, Brown belt, Black tights
Traditional - Formal: Red silk saree, Pink lehenga choli, Green cotton kurti, White salwar
''';
