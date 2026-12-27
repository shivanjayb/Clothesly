/// What Clothesly knows about someone: the looks read from their photos (only
/// these words are ever stored, never the photos) and what they say themselves.
library;

import 'dart:ui' show Color;

import 'body_model.dart' show BodyModel, Figure;

enum FaceShape {
  oval('Oval'),
  round('Round'),
  square('Square'),
  oblong('Long'),
  heart('Heart'),
  diamond('Diamond');

  final String label;
  const FaceShape(this.label);
}

enum SkinDepth {
  light('Light'),
  medium('Medium'),
  brown('Brown'),
  deep('Deep');

  final String label;
  const SkinDepth(this.label);
}

enum Undertone {
  cool('Cool'),
  neutral('Neutral'),
  warm('Warm');

  final String label;
  const Undertone(this.label);
}

enum BodyShape {
  rectangle('Rectangle', 'Shoulders, waist and hips about the same width'),
  triangle('Triangle', 'Hips wider than shoulders'),
  invertedTriangle('Inverted triangle', 'Shoulders wider than hips'),
  hourglass('Hourglass', 'Shoulders and hips even, waist narrower'),
  oval('Oval', 'Fuller around the middle');

  final String label, description;
  const BodyShape(this.label, this.description);
}

/// Which clothes to suggest. Always asked, never guessed from a photo.
enum Wears {
  menswear('Menswear'),
  womenswear('Womenswear'),
  both('Both');

  final String label;
  const Wears(this.label);
}

class StyleProfile {
  final FaceShape? face;
  final SkinDepth? depth;
  final Undertone? undertone;
  final BodyShape? body;
  final Wears wears;
  final Color? skin; // read from their photo or picked for their model; kept with the model

  const StyleProfile({this.face, this.depth, this.undertone, this.body, this.wears = Wears.both, this.skin});

  bool get knowsColour => depth != null && undertone != null;

  /// Reads the style columns of a `profiles` row; null when none were saved.
  static StyleProfile? fromRow(Map<String, dynamic>? row) {
    if (row == null || row['wears'] == null) return null;
    return StyleProfile(
      face: FaceShape.values.asNameMap()[row['face_shape']],
      depth: SkinDepth.values.asNameMap()[row['skin_depth']],
      undertone: Undertone.values.asNameMap()[row['undertone']],
      body: BodyShape.values.asNameMap()[row['body_shape']],
      wears: Wears.values.asNameMap()[row['wears']] ?? Wears.both,
      skin: BodyModel.colorFrom((row['model'] as Object?) is Map ? row['model']['skin'] : null),
    );
  }

  Map<String, dynamic> toRow() => {
        'face_shape': face?.name,
        'skin_depth': depth?.name,
        'undertone': undertone?.name,
        'body_shape': body?.name,
        'wears': wears.name,
      };

  /// The columns emptied, for "Forget my style".
  static const emptyRow = <String, dynamic>{
    'face_shape': null, 'skin_depth': null, 'undertone': null, 'body_shape': null, 'wears': null, //
  };
}

enum Gender {
  woman('Woman'),
  man('Man'),
  nonbinary('Nonbinary');

  final String label;
  const Gender(this.label);

  /// The clothes to start from.
  Wears get wears => switch (this) {
        Gender.woman => Wears.womenswear,
        Gender.man => Wears.menswear,
        Gender.nonbinary => Wears.both,
      };
}

/// What someone chose to say about themselves. Every part is optional.
class AboutYou {
  final String? name, ethnicity, job;
  final int? age;
  final Gender? gender;
  final double? heightCm, weightKg;
  final Figure? figure; // picked for their model, and kept with it
  const AboutYou({this.name, this.age, this.gender, this.ethnicity, this.job, this.heightCm, this.weightKg, this.figure});

  /// What to suggest until they say what they like to wear.
  Wears get wears => gender?.wears ?? figure?.wears ?? Wears.both;

  /// Reads a `profiles` row. The year of birth is stored, so an age stays right.
  static AboutYou fromRow(Map<String, dynamic>? row) {
    final born = num.tryParse('${row?['birth_year']}');
    return AboutYou(
      name: _said(row?['full_name']),
      age: born == null ? null : DateTime.now().year - born.toInt(),
      gender: Gender.values.asNameMap()[row?['gender']],
      ethnicity: _said(row?['ethnicity']),
      job: _said(row?['job']),
      heightCm: num.tryParse('${row?['height_cm']}')?.toDouble(),
      weightKg: num.tryParse('${row?['weight_kg']}')?.toDouble(),
      figure: Figure.values.asNameMap()[(row?['model'] as Object?) is Map ? row!['model']['figure'] : null],
    );
  }

  /// Every column, null for what wasn't said, so saving can also clear.
  Map<String, dynamic> toRow() => {
        'full_name': _said(name),
        'birth_year': age == null ? null : DateTime.now().year - age!,
        'gender': gender?.name,
        'ethnicity': _said(ethnicity),
        'job': _said(job),
        'height_cm': heightCm,
        'weight_kg': weightKg,
      };

  bool get isEmpty => toRow().values.every((v) => v == null);

  static String? _said(Object? words) {
    final s = '${words ?? ''}'.trim();
    return s.isEmpty ? null : s;
  }
}
