import 'dart:typed_data';

/// One piece of clothing found in a photo.
class FoundPiece {
  /// The piece by itself on white, as a JPEG ready for `DatabaseService.addCloth`.
  final Uint8List photo;
  final String type; // one of `Catalog.types`
  final String kind; // what it is called, such as "polo shirt"
  final String? colour; // a name from `garmentColours`
  final List<String> maybe; // names nearly as close as [colour], with it first; empty when it is clear
  final double sure; // 0 to 1; under 0.8 the person should check it
  const FoundPiece({required this.photo, required this.type, required this.kind, this.colour, this.maybe = const [], required this.sure});

  /// "Navy polo shirt".
  String get name {
    final words = [if (colour != null) colour!.toLowerCase(), kind].join(' ');
    return words.isEmpty ? type : words[0].toUpperCase() + words.substring(1);
  }
}

/// Finds the clothes in a photo, on the phone itself.
abstract interface class GarmentReader {
  /// False where nothing can read photos, such as in a browser.
  bool get supported;

  /// Every piece in the photo, best first; empty when there is none. Throws
  /// `PhotoProblem` with words to show when the photo can't be read.
  Future<List<FoundPiece>> read(Uint8List file);
}
