import 'style_profile.dart';

/// One traditional piece. [colour] is false when its colour is part of the
/// tradition, like the cream and gold of a kasavu saree.
typedef TraditionalPiece = ({String type, String name, bool colour});

/// Weaves named after a place keep their capital in the middle of a name.
const _placeNames = [
  'Kanjivaram', 'Paithani', 'Jodhpuri', 'Patiala', 'Baluchari', 'Banarasi', 'Pochampally', 'Mysore', 'Panjabi',
  'Kandyan', 'Moroccan', //
];

extension TraditionalName on TraditionalPiece {
  /// The name as it reads after a colour: "Rust silk kurta", "Rust Mysore silk saree".
  String get after => _placeNames.any(name.startsWith) ? name : name[0].toLowerCase() + name.substring(1);
}

class Tradition {
  final String place; // shown to people: "In Kerala, ..."
  final String country; // lower case, as weather and map services spell it
  final List<String> regions; // empty means the whole country
  final List<TraditionalPiece> men, women;
  const Tradition(this.place, this.country, this.regions, this.men, this.women);

  List<TraditionalPiece> forWears(Wears w, {required bool odd}) => switch (w) {
        Wears.menswear => men,
        Wears.womenswear => women,
        Wears.both => odd ? women : men,
      };

  /// The closest match for a place: its region first, then its country.
  static Tradition? near({String? country, String? region}) {
    final c = (country ?? '').toLowerCase().trim();
    final r = (region ?? '').toLowerCase();
    if (c.isEmpty) return null;
    final here = _all.where((t) => t.country == c);
    for (final t in here) {
      if (t.regions.any(r.contains)) return t;
    }
    for (final t in here) {
      if (t.regions.isEmpty) return t;
    }
    return null;
  }

  /// The tradition someone's own words for their background name, or null when
  /// they name none ("South Asian" could be many). [country] settles names that
  /// two places share, like Bengali.
  static Tradition? named(String? ethnicity, {String? country}) {
    final said = (ethnicity ?? '').toLowerCase();
    if (said.trim().isEmpty || RegExp(r'(native american|american indian|west indian)').hasMatch(said)) return null;
    final right = [
      for (final t in _all)
        if (RegExp('\\b(${_peoples[t.place]})\\b').hasMatch(said)) t,
    ];
    final here = (country ?? '').toLowerCase().trim();
    // A state says more than its country, and the place someone is in decides
    // between two that fit equally.
    int rank(Tradition t) => (t.country == here ? 2 : 0) + (t.regions.isNotEmpty ? 1 : 0);
    return right.isEmpty ? null : right.reduce((a, b) => rank(b) > rank(a) ? b : a);
  }

  /// What to offer at a wedding or festival, best first: the tradition someone
  /// names as their own, then the local one.
  static List<({Tradition tradition, bool theirs})> choices({String? ethnicity, String? country, String? region}) {
    final local = near(country: country, region: region);
    final own = named(ethnicity, country: country);
    // At home, the region is a closer match than the whole country.
    if (own == null || own.regions.isEmpty && own.country == local?.country) {
      return [if (local != null) (tradition: local, theirs: false)];
    }
    return [(tradition: own, theirs: true), if (local != null && local != own) (tradition: local, theirs: false)];
  }
}

/// What the people of a place call themselves, and the place itself.
const _peoples = {
  'Kerala': 'kerala|malayali|malayalee|keralite', 'Tamil Nadu': 'tamil nadu|tamil|tamilian',
  'Maharashtra': 'maharashtra|maharashtrian|marathi', 'Gujarat': 'gujarat|gujarati',
  'Rajasthan': 'rajasthan|rajasthani|marwari', 'Punjab': 'punjab|punjabi|haryanvi',
  'West Bengal': 'west bengal|bengal|bengali', 'Assam': 'assam|assamese', 'Uttar Pradesh': 'uttar pradesh|awadhi',
  'Kashmir': 'kashmir|kashmiri|ladakhi', 'Telangana and Andhra Pradesh': 'telangana|andhra|telugu',
  'Karnataka': 'karnataka|kannada|kannadiga', 'India': 'india|indian',
  'Pakistan': 'pakistan|pakistani|punjabi|sindhi|pashtun', 'Bangladesh': 'bangladesh|bangladeshi|bengali',
  'Nepal': 'nepal|nepali|nepalese', 'Sri Lanka': 'sri lanka|sri lankan|sinhalese|sinhala',
  'Japan': 'japan|japanese', 'Korea': 'korea|korean', 'Vietnam': 'vietnam|vietnamese', 'Thailand': 'thailand|thai',
  'Indonesia': 'indonesia|indonesian|javanese|balinese', 'Malaysia': 'malaysia|malaysian|malay',
  'the Philippines': 'philippines|filipino|filipina|pinoy', 'the UAE': 'uae|emirati|united arab emirates',
  'Saudi Arabia': 'saudi|saudi arabia', 'Morocco': 'morocco|moroccan', 'Nigeria': 'nigeria|nigerian|yoruba',
  'Ghana': 'ghana|ghanaian|ashanti|akan', 'Ethiopia': 'ethiopia|ethiopian|habesha|amhara',
  'Mexico': 'mexico|mexican', 'Scotland': 'scotland|scottish', 'Bavaria': 'bavaria|bavarian', //
};

TraditionalPiece _p(String name, {bool colour = false}) => (type: 'Traditional', name: name, colour: colour);
TraditionalPiece _shoes(String name) => (type: 'Shoes', name: name, colour: false);
TraditionalPiece _extra(String name) => (type: 'Accessory', name: name, colour: false);

final _all = <Tradition>[
  // India, by state
  Tradition('Kerala', 'india', ['kerala'], [_p('Kasavu mundu'), _p('Cream cotton shirt'), _shoes('Leather sandals')],
      [_p('Kasavu saree'), _extra('Temple jewelry'), _shoes('Gold sandals')]),
  Tradition('Tamil Nadu', 'india', ['tamil nadu', 'puducherry'],
      [_p('White silk veshti'), _p('Silk shirt', colour: true), _shoes('Leather sandals')],
      [_p('Kanjivaram silk saree', colour: true), _extra('Temple jewelry'), _shoes('Gold sandals')]),
  Tradition('Maharashtra', 'india', ['maharashtra'],
      [_p('Silk kurta', colour: true), _p('Dhoti'), _shoes('Kolhapuri chappals')],
      [_p('Paithani silk saree', colour: true), _extra('Nath nose ring'), _shoes('Kolhapuri chappals')]),
  Tradition('Gujarat', 'india', ['gujarat'],
      [_p('Embroidered kediyu'), _p('Churidar'), _shoes('Mojari shoes')],
      [_p('Chaniya choli', colour: true), _extra('Oxidised silver jewelry'), _shoes('Mojari shoes')]),
  Tradition('Rajasthan', 'india', ['rajasthan'],
      [_p('Jodhpuri bandhgala', colour: true), _p('Churidar'), _shoes('Mojari shoes')],
      [_p('Bandhani saree', colour: true), _extra('Kundan jewelry'), _shoes('Mojari shoes')]),
  Tradition('Punjab', 'india', ['punjab', 'chandigarh', 'haryana'],
      [_p('Kurta', colour: true), _p('Punjabi salwar'), _shoes('Punjabi jutti')],
      [_p('Patiala salwar suit', colour: true), _extra('Phulkari dupatta'), _shoes('Punjabi jutti')]),
  Tradition('West Bengal', 'india', ['west bengal'],
      [_p('Tussar silk punjabi kurta'), _p('Dhoti'), _shoes('Leather sandals')],
      [_p('Baluchari silk saree', colour: true), _extra('Gold bangles'), _shoes('Gold sandals')]),
  Tradition('Assam', 'india', ['assam'],
      [_p('Muga silk kurta'), _p('Dhoti'), _extra('Gamosa')],
      [_p('Mekhela chador'), _extra('Assamese gold jewelry'), _shoes('Gold sandals')]),
  Tradition('Uttar Pradesh', 'india', ['uttar pradesh'],
      [_p('Chikankari kurta', colour: true), _p('Churidar'), _shoes('Mojari shoes')],
      [_p('Banarasi silk saree', colour: true), _extra('Kundan jewelry'), _shoes('Gold sandals')]),
  Tradition('Kashmir', 'india', ['kashmir', 'ladakh'],
      [_p('Wool pheran', colour: true), _p('Salwar'), _shoes('Leather boots')],
      [_p('Embroidered pheran', colour: true), _extra('Pashmina shawl'), _shoes('Leather boots')]),
  Tradition('Telangana and Andhra Pradesh', 'india', ['telangana', 'andhra'],
      [_p('Silk kurta', colour: true), _p('Pancha dhoti'), _shoes('Leather sandals')],
      [_p('Pochampally ikat saree', colour: true), _extra('Temple jewelry'), _shoes('Gold sandals')]),
  Tradition('Karnataka', 'india', ['karnataka'],
      [_p('Silk shirt', colour: true), _p('Panche dhoti'), _shoes('Leather sandals')],
      [_p('Mysore silk saree', colour: true), _extra('Temple jewelry'), _shoes('Gold sandals')]),
  Tradition('India', 'india', const [],
      [_p('Embroidered kurta', colour: true), _p('Churidar'), _extra('Nehru jacket'), _shoes('Mojari shoes')],
      [_p('Lehenga choli', colour: true), _extra('Kundan jewelry'), _shoes('Embroidered juttis')]),

  // Elsewhere
  Tradition('Pakistan', 'pakistan', const [],
      [_p('Shalwar kameez', colour: true), _extra('Waistcoat'), _shoes('Peshawari chappal')],
      [_p('Embroidered shalwar kameez', colour: true), _extra('Dupatta'), _shoes('Khussa shoes')]),
  Tradition('Bangladesh', 'bangladesh', const [],
      [_p('Panjabi kurta', colour: true), _p('Pajama trousers'), _shoes('Leather sandals')],
      [_p('Jamdani saree', colour: true), _extra('Gold bangles'), _shoes('Gold sandals')]),
  Tradition('Nepal', 'nepal', const [],
      [_p('Daura suruwal'), _extra('Dhaka topi'), _shoes('Leather shoes')],
      [_p('Gunyu cholo'), _extra('Pashmina shawl'), _shoes('Embroidered juttis')]),
  Tradition('Sri Lanka', 'sri lanka', const [],
      [_p('Sarong'), _p('Cotton shirt', colour: true), _shoes('Leather sandals')],
      [_p('Kandyan saree', colour: true), _extra('Gold jewelry'), _shoes('Gold sandals')]),
  Tradition('Japan', 'japan', const [],
      [_p('Kimono with hakama'), _extra('Haori jacket'), _shoes('Zori sandals')],
      [_p('Kimono', colour: true), _extra('Obi sash'), _shoes('Zori sandals')]),
  Tradition('Korea', 'south korea', const [],
      [_p('Hanbok jeogori and baji'), _extra('Durumagi overcoat')],
      [_p('Hanbok jeogori and chima'), _extra('Norigae pendant')]),
  Tradition('Vietnam', 'vietnam', const [],
      [_p('Ao dai tunic'), _extra('Khan dong turban')], [_p('Ao dai', colour: true), _extra('Non la hat')]),
  Tradition('Thailand', 'thailand', const [],
      [_p('Raj pattern jacket'), _p('Chong kraben')], [_p('Chut thai dress'), _extra('Sabai shawl')]),
  Tradition('Indonesia', 'indonesia', const [],
      [_p('Batik shirt'), _p('Dark trousers'), _shoes('Leather loafers')],
      [_p('Kebaya'), _p('Batik sarong skirt'), _shoes('Heeled sandals')]),
  Tradition('Malaysia', 'malaysia', const [],
      [_p('Baju melayu', colour: true), _extra('Songket samping'), _extra('Songkok')],
      [_p('Baju kurung', colour: true), _extra('Selendang shawl'), _shoes('Heeled sandals')]),
  Tradition('the Philippines', 'philippines', const [],
      [_p('Barong tagalog'), _p('Black trousers'), _shoes('Leather shoes')],
      [_p('Filipiniana dress'), _extra('Pearl earrings'), _shoes('Heeled sandals')]),
  Tradition('the UAE', 'united arab emirates', const [],
      [_p('White kandura'), _extra('Ghutra headscarf'), _shoes('Leather sandals')],
      [_p('Embroidered abaya'), _extra('Shayla scarf'), _shoes('Heeled sandals')]),
  Tradition('Saudi Arabia', 'saudi arabia', const [],
      [_p('White thobe'), _extra('Shemagh headscarf'), _shoes('Leather sandals')],
      [_p('Embroidered abaya'), _extra('Silk scarf'), _shoes('Heeled sandals')]),
  Tradition('Morocco', 'morocco', const [],
      [_p('Djellaba'), _shoes('Babouche slippers')], [_p('Moroccan kaftan', colour: true), _shoes('Babouche slippers')]),
  Tradition('Nigeria', 'nigeria', const [],
      [_p('Agbada', colour: true), _extra('Fila cap'), _shoes('Leather shoes')],
      [_p('Iro and buba in aso oke'), _extra('Gele headwrap'), _shoes('Heeled sandals')]),
  Tradition('Ghana', 'ghana', const [],
      [_p('Kente cloth wrap'), _shoes('Ahenema sandals')], [_p('Kente kaba and slit'), _extra('Gold beads')]),
  Tradition('Ethiopia', 'ethiopia', const [],
      [_p('Ethiopian kemis suit'), _extra('Gabi shawl')], [_p('Habesha kemis'), _extra('Netela shawl')]),
  Tradition('Mexico', 'mexico', const [],
      [_p('Guayabera shirt'), _p('Linen trousers'), _shoes('Leather huaraches')],
      [_p('Embroidered huipil'), _extra('Rebozo shawl'), _shoes('Leather huaraches')]),
  Tradition('Scotland', 'united kingdom', ['scotland'],
      [_p('Tartan kilt'), _p('Prince Charlie jacket'), _shoes('Ghillie brogues')],
      [_p('Tartan sash dress'), _shoes('Heeled shoes')]),
  Tradition('Bavaria', 'germany', ['bavaria', 'bayern'],
      [_p('Lederhosen'), _p('Checked shirt'), _shoes('Haferl shoes')], [_p('Dirndl', colour: true), _shoes('Heeled shoes')]),
];
