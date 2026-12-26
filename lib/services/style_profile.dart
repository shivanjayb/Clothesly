/// What Clothesly knows about someone's looks. Only these words are ever
/// stored; the photos they were read from are not.
library;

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

  const StyleProfile({this.face, this.depth, this.undertone, this.body, this.wears = Wears.both});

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
