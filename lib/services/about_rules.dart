import 'catalog.dart';
import 'style_profile.dart';
import 'style_rules.dart';

/// Pieces that suit something a person told us, and the sentence that says so.
class _Leaning {
  final int weight;
  final Set<String> types;
  final RegExp words;
  final String why;
  _Leaning(this.weight, this.types, String words, this.why) : words = RegExp(words);

  bool fits(String name, String type) => types.contains(type) && words.hasMatch(name.toLowerCase());
}

const _tops = {'Top', 'T-shirt', 'Hoodie'};
const _pants = {'Pants'};
const _layers = {'Outerwear'};
const _shoes = {'Shoes'};

// What someone's work asks of their clothes, weighed above everything else here.
const _job = 6, _height = 4, _age = 2;

enum _Work {
  classroom(r'\b(teach|professor|lectur|student|tutor|school|universit|academic|librarian|nursery)'),
  screens(r'\b(software|developer|programm|coder|tech\b|data |designer|design\b|artist|writer|editor|journalis|'
      r'creative|architect|animator|musician|product manager|marketing|web |ux\b)|^it\b'),
  care(r'\b(nurs|doctor|physician|surgeon|dentist|dental|paramedic|midwi|hospital|care ?giver|carer\b|physio|pharmac|'
      r'medic|vet\b|veterinar|health|clinic|chef|cook\b|kitchen|baker|barista|butcher|caterer)'),
  sharp(r'\b(lawyer|law\b|legal|attorney|solicitor|barrister|judge|paralegal|financ|bank|account(ant|ing)|auditor|'
      r'invest|broker|insurance|consultant|executive|ceo\b)'),
  outdoors(r'\b(farm|construct|builder|garden|landscap|deliver|courier|postal|mail carrier|survey|ranger|roof|'
      r'electrician|plumb|carpent|mechanic\b|warehouse|factory|retail|shop|store|cashier|server\b|wait(er|ress)|'
      r'guard\b|police|firefight|clean(er|ing)|civil engineer|tour guide)'),
  desk(r'\bengineer');

  final String words;
  const _Work(this.words);

  static _Work? of(String? job) {
    final said = (job ?? '').toLowerCase();
    if (said.trim().isEmpty) return null;
    for (final w in values) {
      if (RegExp(w.words).hasMatch(said)) return w;
    }
    return null;
  }
}

List<_Leaning> _forWork(_Work work) => switch (work) {
      _Work.care => [
          _Leaning(_job, _tops, r'cotton|t-?shirt|\btee\b|polo', 'Easy to wash, which your job calls for.'),
          _Leaning(_job, _pants, 'chino|cotton trouser|scrub', 'Easy to wash, which your job calls for.'),
          _Leaning(_job, _shoes, 'sneaker|trainer|clog|boot', 'Closed and comfortable, which your job calls for.'),
        ],
      _Work.outdoors => [
          _Leaning(_job, _shoes, 'boot|hiking|work shoe', 'Sturdy, because your job keeps you on your feet.'),
          _Leaning(_job - 3, _shoes, 'sneaker|trainer|walking', 'Comfortable for a job that keeps you on your feet.'),
          _Leaning(_job, _layers, 'denim|bomber|fleece|rain|parka|work|field',
              'A layer you can take off when your job warms you up.'),
          _Leaning(_job, _pants, 'jean|chino|cargo|work', 'Hard wearing enough for your job.'),
        ],
      _Work.screens || _Work.desk => [
          _Leaning(_job, _tops, r't-?shirt|\btee\b|polo|oxford|linen|knit|jumper|sweater',
              'Relaxed but smart, which fits your line of work.'),
          _Leaning(_job, _pants, 'chino|jean', 'Relaxed but smart, which fits your line of work.'),
          _Leaning(_job, _shoes, 'sneaker|loafer', 'Relaxed but smart, which fits your line of work.'),
        ],
      _Work.sharp => [
          _Leaning(_job, _tops, 'dress shirt|silk blouse|oxford', 'Sharp, because your line of work dresses up.'),
          _Leaning(_job, _pants, 'tailored|trousers|suit', 'Sharp, because your line of work dresses up.'),
          _Leaning(_job, _layers, 'blazer|suit', 'Sharp, because your line of work dresses up.'),
          _Leaning(_job, _shoes, 'oxford|loafer|heel|derby|brogue', 'Sharp, because your line of work dresses up.'),
        ],
      _Work.classroom => [
          _Leaning(_job, _tops, 'polo|oxford|cotton blouse|knit|jumper|sweater|cardigan',
              'Comfortable and smart, for days in a classroom.'),
          _Leaning(_job, _pants, 'chino', 'Comfortable and smart, for days in a classroom.'),
          _Leaning(_job, _shoes, 'sneaker|loafer', 'Comfortable for days in a classroom.'),
        ],
    };

/// When someone's work has a say in what they wear.
bool _working(_Work work, Occasion o) => switch (o) {
      Occasion.office => true,
      Occasion.everyday => work != _Work.sharp,
      Occasion.formal => work == _Work.sharp,
      Occasion.college => work == _Work.classroom,
      _ => false,
    };

/// How age, work, height and build steer the picks. What people read about
/// their height and build is about lines and proportions, never numbers.
class AboutGuide {
  final List<_Leaning> _leanings;
  final List<_Leaning> _work;

  /// What one color family from top to bottom suits: "your height"; null when
  /// it makes no difference.
  final String? oneColor;

  /// Offered when they haven't given a body shape.
  final FitGuide? fit;

  /// Degrees earlier than usual that a layer is suggested.
  final double layerSooner;
  final bool tall;
  const AboutGuide._(this._leanings, this._work,
      {this.oneColor, this.fit, this.layerSooner = 0, this.tall = false});

  factory AboutGuide.of(AboutYou? about, Occasion occasion) {
    if (about == null) return const AboutGuide._([], []);
    final work = _Work.of(about.job);
    final forWork = work != null && _working(work, occasion) ? _forWork(work) : const <_Leaning>[];
    final (short, tall) = _heightOf(about);
    final fit = _fitOf(about);
    final age = about.age;
    final relaxed = {Occasion.everyday, Occasion.college, Occasion.travel, Occasion.party, Occasion.date}.contains(occasion);
    return AboutGuide._(
      [
        ...forWork,
        if (short)
          _Leaning(_height, _layers, 'denim|bomber|crop|biker|short', 'It ends near the waist, a good line for your height.'),
        if (tall) _Leaning(_height, _layers, 'coat|trench|parka|long', 'A longer layer, a good line for your height.'),
        if (age != null && age < 25 && relaxed)
          _Leaning(_age, {..._tops, ..._pants, ..._layers, ..._shoes}, 'hoodie|t-?shirt|jean|denim|bomber|sneaker',
              'A relaxed piece, picked with your age in mind.'),
        if (age != null && age >= 40 && relaxed)
          _Leaning(_age, {..._tops, ..._pants, ..._layers, ..._shoes}, 'polo|oxford|knit|jumper|chino|loafer|blazer|coat',
              'A classic piece, picked with your age in mind.'),
      ],
      forWork,
      oneColor: short ? 'your height' : fit?.top == 'Relaxed' ? 'your proportions' : null,
      fit: fit,
      layerSooner: (age ?? 0) >= 65 ? 3 : 0, // people feel the cold more easily from about this age
      tall: tall,
    );
  }

  static (bool, bool) _heightOf(AboutYou about) {
    final cm = about.heightCm;
    if (cm == null) return (false, false);
    final (short, tall) = switch (about.gender) {
      Gender.woman => (160, 173),
      Gender.man => (170, 185),
      _ => (165, 180),
    };
    return (cm < short, cm >= tall);
  }

  /// Weight only means something next to height, and not for people who are
  /// still growing.
  static FitGuide? _fitOf(AboutYou about) {
    final cm = about.heightCm, kg = about.weightKg;
    if (cm == null || kg == null || cm <= 0 || (about.age ?? 18) < 18) return null;
    final build = kg / (cm * cm / 10000);
    if (build >= 27.5) {
      return const FitGuide(
          top: 'Relaxed', bottom: 'Straight-leg', dress: 'A-line', why: 'easy, straight lines suit your proportions');
    }
    if (build < 19) {
      return const FitGuide(
          top: 'Regular-fit', bottom: 'Straight-leg', dress: 'Belted', why: 'soft layers and texture suit your proportions');
    }
    return null;
  }

  /// How strongly a piece is preferred; 0 when nothing they said speaks for it.
  int weigh(String name, String type) {
    var sum = 0;
    for (final l in _leanings) {
      if (l.fits(name, type)) sum += l.weight;
    }
    return sum;
  }

  bool suitsWork(String name, String type) => _work.any((l) => l.fits(name, type));

  /// The strongest reason a piece is preferred, ready to follow another
  /// sentence; empty when there is none.
  String why(String name, String type) {
    _Leaning? best;
    for (final l in _leanings) {
      if (l.fits(name, type) && l.weight > (best?.weight ?? 0)) best = l;
    }
    return best == null ? '' : ' ${best.why}';
  }
}
