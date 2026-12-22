import 'dart:convert';

import 'package:flutter/services.dart';

/// A real photo of a garment, with the credit its licence asks for.
class OutfitPhoto {
  final String garment; // "linen shirt", as the stylist names it
  final String? colour; // a name from `styleColors`
  final String who; // man, woman or any
  final String url, credit, source;
  const OutfitPhoto({
    required this.garment, this.colour, this.who = 'any', required this.url, required this.credit, required this.source, //
  });

  factory OutfitPhoto.fromJson(Map<String, dynamic> j) => OutfitPhoto(
        garment: j['garment'] as String,
        colour: j['colour'] as String?,
        who: j['who'] as String? ?? 'any',
        url: j['url'] as String,
        credit: j['credit'] as String,
        source: j['source'] as String,
      );
}

/// Where garment photos come from. Swap the implementation to change source.
abstract interface class OutfitPhotos {
  /// The best photo for a piece called [name], or null when none fits.
  OutfitPhoto? of(String name, {String who = 'any', String? colour});

  /// Photos to choose from for a piece someone is adding.
  List<OutfitPhoto> search(String words, {int limit = 8});

  /// The colours a garment can be shown in.
  Set<String> coloursOf(String garment, {String who = 'any'});
}

/// Photos chosen by hand from free stock libraries. Only links ship with the
/// app, so they cost no storage, need no key and can't return a surprise.
class PhotoLibrary implements OutfitPhotos {
  final List<OutfitPhoto> photos;
  const PhotoLibrary(this.photos);

  static const empty = PhotoLibrary([]);
  static Future<PhotoLibrary>? _loaded;
  static Future<PhotoLibrary> load() => _loaded ??= rootBundle.loadString('assets/photos.json').then(parse);

  static PhotoLibrary parse(String source) => PhotoLibrary([
        for (final p in jsonDecode(source) as List) OutfitPhoto.fromJson((p as Map).cast()),
      ]);

  static Set<String> _words(String s) =>
      s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 1).map((w) => w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.substring(0, w.length - 1) : w).toSet();

  bool _for(OutfitPhoto p, String who) => who == 'any' || p.who == 'any' || p.who == who;

  /// Photos of exactly this garment. The longest garment name wins, so
  /// "Mysore silk saree" finds "silk saree" and never a plain "saree".
  Iterable<OutfitPhoto> _of(String name, String who) {
    final words = _words(name);
    final right = photos.where((p) => _for(p, who) && words.containsAll(_words(p.garment))).toList();
    final longest = right.fold(0, (n, p) => p.garment.length > n ? p.garment.length : n);
    return right.where((p) => p.garment.length == longest);
  }

  @override
  OutfitPhoto? of(String name, {String who = 'any', String? colour}) {
    // A photo in the wrong colour would contradict the name, so show none.
    final right = _of(name, who).where((p) => p.colour == colour);
    return right.where((p) => p.who == who).firstOrNull ?? right.firstOrNull;
  }

  @override
  List<OutfitPhoto> search(String words, {int limit = 8}) {
    final want = _words(words);
    if (want.isEmpty) return const [];
    int score(OutfitPhoto p) =>
        3 * want.intersection(_words(p.garment)).length + want.intersection(_words(p.colour ?? '')).length;
    final hits = photos.where((p) => want.intersection(_words(p.garment)).isNotEmpty).toList()
      ..sort((a, b) => score(b).compareTo(score(a)));
    return hits.take(limit).toList();
  }

  @override
  Set<String> coloursOf(String garment, {String who = 'any'}) => {for (final p in _of(garment, who)) ?p.colour};
}
