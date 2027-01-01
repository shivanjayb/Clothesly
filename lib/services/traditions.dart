/// The places whose traditional dress the outfit collection knows. The clothes
/// themselves are in the collection (`tool/catalog/traditions.txt`), by [place].
class Tradition {
  final String place; // shown to people: "In Kerala, ..."
  final Set<String> countries; // lower case, as weather and map services spell it
  final List<String> regions; // empty means the whole country
  final RegExp _people; // what the people of the place call themselves, and the place itself
  Tradition._(this.place, String country, this.regions, String people)
      : countries = country.split('|').toSet(),
        _people = RegExp('\\b($people)\\b');

  /// Where this is dress for folk days and stages, and guests at a wedding wear
  /// a suit or a dress.
  bool get forFolkDays => _folkDays.contains(place);
  static const _folkDays = {
    'Austria', 'Ukraine', 'Romania', 'Greece', 'Andalusia', 'Russia', 'Georgia', 'Turkey', 'Kazakhstan', 'Peru', //
    'Ecuador', 'Colombia', 'Venezuela', 'Panama', 'Cuba', 'Chile', 'Argentina',
  };

  static Iterable<Tradition> get all => _all;
  static Iterable<String> get places => _all.map((t) => t.place);

  /// The closest match for a place: its region first, then its country.
  static Tradition? near({String? country, String? region}) {
    final c = (country ?? '').toLowerCase().trim();
    final r = (region ?? '').toLowerCase();
    if (c.isEmpty) return null;
    final here = _all.where((t) => t.countries.contains(c));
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
    if (said.trim().isEmpty || RegExp(r'(native american|american indian|west indian|south sudan)').hasMatch(said)) return null;
    final right = [for (final t in _all) if (t._people.hasMatch(said)) t];
    final here = (country ?? '').toLowerCase().trim();
    // A state says more than its country, and the place someone is in decides
    // between two that fit equally.
    int rank(Tradition t) => (t.countries.contains(here) ? 2 : 0) + (t.regions.isNotEmpty ? 1 : 0);
    return right.isEmpty ? null : right.reduce((a, b) => rank(b) > rank(a) ? b : a);
  }

  /// What to offer at a wedding or festival, best first: the tradition someone
  /// names as their own, then the local one.
  static List<({Tradition tradition, bool theirs})> choices({String? ethnicity, String? country, String? region}) {
    final local = near(country: country, region: region);
    final own = named(ethnicity, country: country);
    // At home, the region is a closer match than the whole country.
    if (own == null || own.regions.isEmpty && local != null && local.countries.containsAll(own.countries)) {
      return [if (local != null) (tradition: local, theirs: false)];
    }
    return [(tradition: own, theirs: true), if (local != null && local != own) (tradition: local, theirs: false)];
  }
}

final _all = [
  // India, by state
  Tradition._('Kerala', 'india', const ['kerala'], 'kerala|malayali|malayalee|keralite'),
  Tradition._('Tamil Nadu', 'india', const ['tamil nadu', 'puducherry'], 'tamil nadu|tamil|tamilian'),
  Tradition._('Maharashtra', 'india', const ['maharashtra'], 'maharashtra|maharashtrian|marathi'),
  Tradition._('Gujarat', 'india', const ['gujarat'], 'gujarat|gujarati'),
  Tradition._('Rajasthan', 'india', const ['rajasthan'], 'rajasthan|rajasthani|marwari'),
  Tradition._('Punjab', 'india', const ['punjab', 'chandigarh', 'haryana'], 'punjab|punjabi|haryanvi'),
  Tradition._('West Bengal', 'india', const ['west bengal'], 'west bengal|bengal|bengali'),
  Tradition._('Assam', 'india', const ['assam'], 'assam|assamese'),
  Tradition._('Uttar Pradesh', 'india', const ['uttar pradesh'], 'uttar pradesh|awadhi'),
  Tradition._('Kashmir', 'india', const ['kashmir', 'ladakh'], 'kashmir|kashmiri|ladakhi'),
  Tradition._('Telangana and Andhra Pradesh', 'india', const ['telangana', 'andhra'], 'telangana|andhra|telugu'),
  Tradition._('Karnataka', 'india', const ['karnataka'], 'karnataka|kannada|kannadiga'),
  Tradition._('Odisha', 'india', const ['odisha', 'orissa'], 'odisha|odia|oriya'),
  Tradition._('Madhya Pradesh', 'india', const ['madhya pradesh'], 'madhya pradesh'),
  Tradition._('Bihar', 'india', const ['bihar'], 'bihar|bihari|maithil'),
  Tradition._('Manipur', 'india', const ['manipur'], 'manipur|manipuri|meitei'),
  Tradition._('Himachal Pradesh', 'india', const ['himachal'], 'himachal pradesh|himachal|himachali'),
  Tradition._('India', 'india', const [], 'india|indian'),
  // Elsewhere in Asia
  Tradition._('Pakistan', 'pakistan', const [], 'pakistan|pakistani|punjabi|sindhi|pashtun'),
  Tradition._('Bangladesh', 'bangladesh', const [], 'bangladesh|bangladeshi|bengali'),
  Tradition._('Nepal', 'nepal', const [], 'nepal|nepali|nepalese'),
  Tradition._('Sri Lanka', 'sri lanka', const [], 'sri lanka|sri lankan|sinhalese|sinhala'),
  Tradition._('Bhutan', 'bhutan', const [], 'bhutan|bhutanese'),
  Tradition._('Afghanistan', 'afghanistan', const [], 'afghanistan|afghan'),
  Tradition._('Japan', 'japan', const [], 'japan|japanese'),
  Tradition._('Korea', 'south korea|korea|republic of korea', const [], 'korea|korean'),
  Tradition._('China', 'china', const [], 'china|chinese'),
  Tradition._('Mongolia', 'mongolia', const [], 'mongolia|mongolian'),
  Tradition._('Vietnam', 'vietnam|viet nam', const [], 'vietnam|vietnamese'),
  Tradition._('Thailand', 'thailand', const [], 'thailand|thai'),
  Tradition._('Cambodia', 'cambodia', const [], 'cambodia|cambodian|khmer'),
  Tradition._('Laos', "laos|lao people's democratic republic", const [], 'laos|lao|laotian'),
  Tradition._('Myanmar', 'myanmar|burma', const [], 'myanmar|burmese'),
  Tradition._('Indonesia', 'indonesia', const [], 'indonesia|indonesian|javanese|balinese'),
  Tradition._('Malaysia', 'malaysia', const [], 'malaysia|malaysian|malay'),
  Tradition._('Singapore', 'singapore', const [], 'singapore|singaporean|peranakan'),
  Tradition._('the Philippines', 'philippines', const [], 'philippines|filipino|filipina|pinoy'),
  Tradition._('Uzbekistan', 'uzbekistan', const [], 'uzbekistan|uzbek'),
  Tradition._('Kazakhstan', 'kazakhstan', const [], 'kazakhstan|kazakh'),
  Tradition._('Georgia', 'georgia', const [], 'georgian'),
  // The Middle East and North Africa
  Tradition._('the UAE', 'united arab emirates', const [], 'uae|emirati|united arab emirates'),
  Tradition._('Saudi Arabia', 'saudi arabia', const [], 'saudi|saudi arabia'),
  Tradition._('Oman', 'oman', const [], 'oman|omani'),
  Tradition._('Kuwait', 'kuwait', const [], 'kuwait|kuwaiti'),
  Tradition._('Qatar', 'qatar', const [], 'qatar|qatari'),
  Tradition._('Jordan', 'jordan', const [], 'jordan|jordanian'),
  Tradition._('Palestine', 'palestine|palestinian territory|palestinian territories|state of palestine', const [], 'palestine|palestinian'),
  Tradition._('Turkey', 'turkey|türkiye|turkiye', const [], 'turkey|turkish'),
  Tradition._('Egypt', 'egypt', const [], 'egypt|egyptian'),
  Tradition._('Morocco', 'morocco', const [], 'morocco|moroccan'),
  Tradition._('Tunisia', 'tunisia', const [], 'tunisia|tunisian'),
  Tradition._('Algeria', 'algeria', const [], 'algeria|algerian'),
  // Africa
  Tradition._('Nigeria', 'nigeria', const [], 'nigeria|nigerian|yoruba'),
  Tradition._('Ghana', 'ghana', const [], 'ghana|ghanaian|ashanti|akan'),
  Tradition._('Senegal', 'senegal', const [], 'senegal|senegalese|wolof'),
  Tradition._('Cameroon', 'cameroon', const [], 'cameroon|cameroonian'),
  Tradition._('Ethiopia', 'ethiopia', const [], 'ethiopia|ethiopian|habesha|amhara'),
  Tradition._('Somalia', 'somalia', const [], 'somalia|somali'),
  Tradition._('Sudan', 'sudan', const [], 'sudan|sudanese'),
  Tradition._('Kenya', 'kenya', const [], 'kenya|kenyan'),
  Tradition._('Tanzania', 'tanzania|united republic of tanzania', const [], 'tanzania|tanzanian'),
  Tradition._('Uganda', 'uganda', const [], 'uganda|ugandan|baganda'),
  Tradition._('South Africa', 'south africa', const [], 'south africa|south african'),
  // Europe
  Tradition._('Scotland', 'united kingdom|uk', const ['scotland'], 'scotland|scottish'),
  Tradition._('Bavaria', 'germany', const ['bavaria', 'bayern'], 'bavaria|bavarian'),
  Tradition._('Austria', 'austria', const [], 'austria|austrian'),
  Tradition._('Norway', 'norway', const [], 'norway|norwegian'),
  Tradition._('Ukraine', 'ukraine', const [], 'ukraine|ukrainian'),
  Tradition._('Romania', 'romania', const [], 'romania|romanian'),
  Tradition._('Greece', 'greece', const [], 'greece|greek'),
  Tradition._('Andalusia', 'spain', const ['andalu'], 'andalusia|andalusian'),
  Tradition._('Russia', 'russia|russian federation', const [], 'russia|russian'),
  // The Americas and the Pacific
  Tradition._('Mexico', 'mexico', const [], 'mexico|mexican'),
  Tradition._('Peru', 'peru', const [], 'peru|peruvian'),
  Tradition._('Ecuador', 'ecuador', const [], 'ecuador|ecuadorian'),
  Tradition._('Colombia', 'colombia', const [], 'colombia|colombian'),
  Tradition._('Venezuela', 'venezuela', const [], 'venezuela|venezuelan'),
  Tradition._('Panama', 'panama', const [], 'panama|panamanian'),
  Tradition._('Cuba', 'cuba', const [], 'cuba|cuban'),
  Tradition._('Chile', 'chile', const [], 'chile|chilean'),
  Tradition._('Argentina', 'argentina', const [], 'argentina|argentine|argentinian'),
  Tradition._('Hawaii', 'united states of america|united states|usa', const ['hawaii'], 'hawaii|hawaiian'),
  Tradition._('Samoa', 'samoa', const [], 'samoa|samoan'),
  Tradition._('Tonga', 'tonga', const [], 'tonga|tongan'),
  Tradition._('Fiji', 'fiji', const [], 'fiji|fijian'),
];
