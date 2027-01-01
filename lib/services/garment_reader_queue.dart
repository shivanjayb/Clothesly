import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'catalog.dart';
import 'color_harmony.dart' show everydayColours;
import 'database_service.dart';
import 'garment_kinds.dart';
import 'garment_reader.dart';
import 'garment_reader_find.dart' show coloursLike;
import 'garment_reader_phone.dart';
import 'local_store.dart';
import 'own_photos.dart';
import 'photo_analysis.dart' show PhotoProblem, rgbToLab;
import 'style_rules.dart' show styleColors;
import 'sync.dart';

/// One piece waiting to be added, as found or as the person changed it.
class ScanPiece {
  final String id;
  final Uint8List photo;
  final double sure; // 1 when the person entered it
  String type, style, kind;
  String? colour;
  List<String> maybe; // names nearly as close as [colour], with it first; empty when it is clear
  String? ownName; // typed by hand; otherwise the name follows the color and the kind
  bool checked; // looked at by the person
  String? problem; // why it wasn't saved
  ScanPiece({
    required this.id,
    required this.photo,
    required this.type,
    this.style = 'Casual',
    this.kind = '',
    this.colour,
    this.maybe = const [],
    this.ownName,
    this.sure = 1,
    this.checked = false,
    this.problem,
  });

  /// "Navy polo shirt"; empty when nothing says what it is.
  String get name {
    if (ownName case final own?) return own;
    if (kind.isEmpty) return '';
    final words = [if (colour != null) colour!.toLowerCase(), kind].join(' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Under this, more guesses are wrong than right
  /// (tool/garments/SOURCES.md).
  bool get unsureKind => !checked && sure < 0.8;

  bool get unsureColour => !checked && maybe.isNotEmpty;

  bool get unsure => unsureKind || unsureColour;

  /// One of the two this turned out to be, which the person should check.
  ScanPiece half(String id, String type, String kind, (Uint8List, List<String>) seen) => ScanPiece(
        id: id, photo: seen.$1, type: type, style: style, kind: kind, colour: seen.$2.firstOrNull,
        maybe: seen.$2.length > 1 ? seen.$2 : const [], sure: 0, //
      );

  Map<String, Object?> toJson() => {
        'id': id, 'type': type, 'style': style, 'kind': kind, 'colour': colour, 'maybe': maybe, 'name': ownName, 'sure': sure, 'checked': checked, //
      };

  static ScanPiece? fromJson(Map<String, dynamic> row, Uint8List? photo) => photo == null || !Catalog.types.contains(row['type'])
      ? null
      : ScanPiece(
          id: '${row['id']}', photo: photo, type: '${row['type']}', style: '${row['style']}', kind: '${row['kind'] ?? ''}',
          colour: row['colour'] as String?, maybe: [...?(row['maybe'] as List?)?.whereType<String>()], ownName: row['name'] as String?,
          sure: (row['sure'] as num?)?.toDouble() ?? 0, checked: row['checked'] == true, //
        );
}

/// A photo that hasn't become pieces yet.
class ScanPhoto {
  final String id;
  final Uint8List file;
  String? problem; // why it gave none; null while it waits
  ScanPhoto(this.id, this.file, {this.problem});
}

/// The photos of someone's clothes on their way into the wardrobe: read one at
/// a time, then kept until they are added or thrown away. All of it is also on
/// the phone's disk, because Android may close the app while the camera is open.
class ScanQueue extends ChangeNotifier {
  final GarmentReader reader;
  final Future<void> Function(ScanPiece piece) _save;
  ScanQueue({GarmentReader? reader, Future<void> Function(ScanPiece piece)? save})
      : reader = reader ?? PhoneGarmentReader(),
        _save = save ?? _toWardrobe;

  // [_theirs] is the list of someone who is signed out, kept for their return.
  static const _list = 'scan/list', _theirs = 'scan/theirs', _folder = 'scan';

  final pieces = <ScanPiece>[];
  final photos = <ScanPhoto>[];
  int read = 0; // photos done in this go, for "2 of 5"
  bool saving = false;
  bool full = false; // the phone has no room to keep them safe
  bool _working = false, _gone = false;
  String? _trying; // the photo being read
  Future<void> _last = Future.value();
  Future<void>? _loading;
  final _unsaved = <String, Uint8List>{}; // pictures the phone hasn't taken yet
  String? _owner = _who;

  bool get reading => _working;
  int get asked => read + photos.where((p) => p.problem == null).length;
  bool get isEmpty => pieces.isEmpty && photos.isEmpty;
  Iterable<ScanPhoto> get problems => photos.where((p) => p.problem != null);

  static Future<void> _toWardrobe(ScanPiece p) async => DatabaseService().addCloth(
        id: p.id.length == 36 ? p.id : null, // shorter in a list from an older version of the app
        name: p.name.trim(),
        category: '${p.type} - ${p.style}',
        photo: await compute(_forCard, p.photo),
        weatherTags: Catalog.weatherTagsFor(p.type),
        wait: false, // Wardrobe says when something couldn't be sent
      );

  /// A cut-out on white in the shape of a card. Cards show the middle of a
  /// picture, which of a pair of jeans would only be the knees.
  static Uint8List _forCard(Uint8List photo) {
    final cut = img.decodeJpg(photo);
    if (cut == null || !_isCutOut(cut)) return photo;
    final height = max(cut.height * 1.2, cut.width * 1.12 / 0.8), scale = min(1.0, 900 / height);
    final card = img.Image(width: (height * 0.8 * scale).round(), height: (height * scale).round());
    img.fill(card, color: img.ColorRgb8(255, 255, 255));
    final small = scale == 1
        ? cut
        : img.copyResize(cut, width: max(1, (cut.width * scale).round()), height: max(1, (cut.height * scale).round()), interpolation: img.Interpolation.average);
    img.compositeImage(card, small, center: true);
    return img.encodeJpg(card, quality: 85, chroma: img.JpegChroma.yuv420);
  }

  @override
  void dispose() {
    _gone = true;
    if (_trying != null) {
      _trying = null; // left on purpose, so it is read next time
      _keep().ignore();
    }
    super.dispose();
  }

  void _changed() {
    if (!_gone) notifyListeners();
  }

  static String _file(String id) => '$_folder/$id.jpg';

  // ─── What waits on the phone ───────────────────────────────────────────────

  /// How many pieces and photos wait from last time.
  static Future<int> waiting() async {
    final all = await _kept();
    return all == null ? 0 : (all['pieces'] as List).length + (all['photos'] as List).length;
  }

  /// What this person may see, from both lists. Someone else's waits while
  /// nobody is signed in, and goes once another person is.
  static Future<Map<String, dynamic>?> _kept() async {
    final me = _who;
    final lists = {_list: await _read(_list), _theirs: await _read(_theirs)};
    final mine = [for (final l in lists.values) if (l != null && (l['who'] == null || l['who'] == me)) l];
    for (final MapEntry(:key, :value) in lists.entries) {
      if (me == null || value == null || mine.contains(value)) continue;
      for (final row in [...value['pieces'] as List, ...value['photos'] as List]) {
        if (row is Map) await LocalStore.deleteBytes(_file('${row['id']}'));
      }
      await LocalStore.delete(key);
    }
    if (mine.isEmpty) return null;
    final all = {for (final k in ['pieces', 'photos']) k: [for (final l in mine) ...l[k] as List]};
    if (all['pieces']!.isEmpty) return all;
    // A piece keeps its id in the wardrobe, so one that was added just before the app was closed isn't added twice.
    final added = {for (final c in await DatabaseService().clothesOnPhone()) c['id']};
    all['pieces']!.removeWhere((row) => row is Map && added.contains(row['id']));
    return all;
  }

  /// Before the first change here: one list for what is this person's, and
  /// what is someone else's out of its way.
  static Future<void> _settle(Map<String, dynamic>? kept) async {
    final list = await _read(_list), theirs = await _read(_theirs);
    if (_who == null && list?['who'] != null) {
      await LocalStore.write(_theirs, list);
      await LocalStore.delete(_list);
    } else if (_who != null && kept != null && theirs != null) {
      await LocalStore.write(_list, {'who': _who, ...kept});
      await LocalStore.delete(_theirs);
    }
  }

  static Future<Map<String, dynamic>?> _read(String name) async {
    final all = await LocalStore.read(name);
    return all is Map<String, dynamic> && all['pieces'] is List && all['photos'] is List ? all : null;
  }

  static String? get _who => DatabaseService.client.auth.currentUser?.id;

  static Future<void> throwAway() => LocalStore.deleteFolder(_folder);

  /// Goes on where the last scan stopped.
  Future<void> load() => _loading = _load();

  Future<void> _load() async {
    final all = await _kept();
    try {
      await _settle(all);
    } catch (_) {
      full = true;
    }
    if (all == null) return;
    for (final row in (all['pieces'] as List).whereType<Map<String, dynamic>>()) {
      final p = ScanPiece.fromJson(row, await LocalStore.readBytes(_file('${row['id']}')));
      if (p != null) pieces.add(p);
    }
    for (final row in (all['photos'] as List).whereType<Map<String, dynamic>>()) {
      final file = await LocalStore.readBytes(_file('${row['id']}'));
      // It may be this photo that closed the app, so it isn't read again unasked.
      final problem = row['trying'] == true ? 'Clothesly closed while it read this photo.' : row['problem'] as String?;
      if (file != null) photos.add(ScanPhoto('${row['id']}', file, problem: problem));
    }
    _changed();
    _work();
  }

  /// The list, after the files it names. A phone without room still scans; the
  /// screen then says these pieces aren't safe yet.
  Future<void> _keep({Map<String, Uint8List> files = const {}}) {
    _unsaved.addAll(files);
    return _last = _last.then((_) => _write());
  }

  Future<void> _write() async {
    try {
      // One that didn't fit before has to be there before the list names it.
      for (final id in [..._unsaved.keys]) {
        if (pieces.any((p) => p.id == id) || photos.any((p) => p.id == id)) await LocalStore.writeBytes(_file(id), _unsaved[id]!);
        _unsaved.remove(id);
      }
      if (isEmpty) return await (await _read(_theirs) == null ? throwAway() : LocalStore.delete(_list));
      await LocalStore.write(_list, {
        'who': _owner = _who ?? _owner,
        'pieces': [for (final p in pieces) p.toJson()],
        'photos': [for (final p in photos) {'id': p.id, 'problem': p.problem, if (p.id == _trying) 'trying': true}],
      });
      full = false;
    } catch (_) {
      full = true;
    }
    _changed();
  }

  /// Throws away everything here.
  Future<void> clear() async {
    final ids = [for (final p in pieces) p.id, for (final p in photos) p.id];
    pieces.clear();
    photos.clear();
    await _keep();
    ids.forEach(_forget);
  }

  void _forget(String id) => LocalStore.deleteBytes(_file(id)).ignore();

  // ─── Reading ───────────────────────────────────────────────────────────────

  Future<void> add(List<Uint8List> files) async {
    if (files.isEmpty) return;
    await _loading; // or the list on the phone would lose what is still loading
    final fresh = [for (final f in files) ScanPhoto(Sync.newId(), f)];
    photos.addAll(fresh);
    _changed();
    await _keep(files: {for (final p in fresh) p.id: p.file});
    _work();
  }

  void retry(ScanPhoto photo) {
    photo.problem = null;
    _changed();
    _work();
  }

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    read = 0;
    while (!_gone) {
      final next = photos.where((p) => p.problem == null).firstOrNull;
      if (next == null) break;
      _trying = next.id;
      await _keep();
      try {
        final found = reader.supported
            ? [
                for (final f in await reader.read(next.file))
                  ScanPiece(
                    id: Sync.newId(), photo: f.photo, type: f.type, kind: f.kind, colour: f.colour, maybe: f.maybe, sure: f.sure,
                    style: garmentKinds.where((k) => k.name == f.kind).firstOrNull?.style ?? 'Casual', //
                  ),
              ]
            : [await _whole(next)]; // the person says what it is
        _trying = null;
        if (_gone) return;
        if (!photos.contains(next)) continue; // thrown away while it was being read
        read++;
        if (found.isEmpty) {
          next.problem = 'We found no clothes in this photo.';
          await _keep();
        } else {
          pieces.addAll(found);
          photos.remove(next);
          await _keep(files: {for (final p in found) p.id: p.photo});
          _forget(next.id);
        }
      } catch (e) {
        if (_gone) return; // the page may be open again, with a list of its own
        _trying = null;
        next.problem = e is PhotoProblem ? e.message : 'This photo couldn’t be read.';
        read++;
        await _keep();
      }
    }
    _working = false;
    _changed();
  }

  static Future<ScanPiece> _whole(ScanPhoto photo) async =>
      ScanPiece(id: Sync.newId(), photo: await OwnPhotos.shrink(photo.file), type: 'T-shirt', checked: true);

  /// The photo as it is becomes a piece, for the person to name. Null when it
  /// isn't a photo at all.
  Future<ScanPiece?> byHand(ScanPhoto photo) async {
    try {
      final piece = await _whole(photo);
      if (!photos.remove(photo)) return null;
      pieces.add(piece);
      await _keep(files: {piece.id: piece.photo});
      _forget(photo.id);
      return piece;
    } on PhotoProblem catch (e) {
      photo.problem = e.message;
      _changed();
      return null;
    }
  }

  Future<void> dropPhoto(ScanPhoto photo) async {
    photos.remove(photo);
    _changed();
    await _keep();
    _forget(photo.id);
  }

  // ─── Changing ──────────────────────────────────────────────────────────────

  Future<void> change(ScanPiece piece) async {
    piece
      ..checked = true
      ..problem = null;
    _changed();
    await _keep();
  }

  /// The person said which of [ScanPiece.maybe] it is. What the piece is may
  /// still be a question.
  Future<void> sayColour(ScanPiece piece, String colour) async {
    piece
      ..colour = colour
      ..maybe = const [];
    _changed();
    await _keep();
  }

  Future<void> remove(ScanPiece piece) async {
    pieces.remove(piece);
    _changed();
    await _keep();
    _forget(piece.id);
  }

  Future<void> putBack(ScanPiece piece, int at) async {
    pieces.insert(at.clamp(0, pieces.length), piece);
    _changed();
    await _keep(files: {piece.id: piece.photo});
  }

  /// Two pieces that were taken for one, cut apart at [at] of its height.
  Future<void> split(ScanPiece piece, double at) async {
    final halves = await compute(_halves, (piece.photo, at, piece.colour));
    final i = pieces.indexOf(piece);
    if (halves == null || i < 0) return;
    final top = piece.half(Sync.newId(), 'Top', 'shirt', halves.$1), bottom = piece.half(Sync.newId(), 'Pants', 'trousers', halves.$2);
    pieces.replaceRange(i, i + 1, [top, bottom]);
    await _keep(files: {top.id: top.photo, bottom.id: bottom.photo});
    _forget(piece.id);
  }

  /// Both pictures, each with the names of its own color where that can be told.
  static ((Uint8List, List<String>), (Uint8List, List<String>))? _halves((Uint8List, double, String?) job) {
    final whole = img.decodeJpg(job.$1);
    if (whole == null) return null;
    final y = (whole.height * job.$2).round().clamp(1, whole.height - 1);
    final cutOut = _isCutOut(whole); // only then are the points cloth and not the room
    (Uint8List, List<String>) part(int from, int to) {
      final p = _trimmed(img.copyCrop(whole, x: 0, y: from, width: whole.width, height: to - from));
      final every = max(1, p.width * p.height ~/ 6000);
      final cloth = [
        if (cutOut)
          for (var i = 0; i < p.width * p.height; i += every)
            if (p.getPixel(i % p.width, i ~/ p.width) case final c when !_empty(c)) rgbToLab(c.r.toInt(), c.g.toInt(), c.b.toInt()),
      ];
      return (img.encodeJpg(p, quality: 85, chroma: img.JpegChroma.yuv420), cutOut ? coloursLike(cloth) : [?job.$3]);
    }

    return (part(0, y), part(y, whole.height));
  }

  static bool _isCutOut(img.Image p) {
    final sides = [for (var y = 0; y < p.height; y++) for (final x in [0, p.width - 1]) p.getPixel(x, y)];
    return sides.where(_empty).length > sides.length / 2;
  }

  static bool _empty(img.Pixel c) => c.r > 243 && c.g > 243 && c.b > 243;

  /// Without the empty white around it.
  static img.Image _trimmed(img.Image p) {
    var (l, t, r, b) = (p.width, p.height, -1, -1);
    for (final c in p) {
      if (_empty(c)) continue;
      (l, t, r, b) = (min(l, c.x), min(t, c.y), max(r, c.x), max(b, c.y));
    }
    if (r < 0) return p;
    final room = (max(r - l, b - t) * 0.04).round();
    (l, t) = (max(0, l - room), max(0, t - room));
    return img.copyCrop(p, x: l, y: t, width: min(p.width, r + room + 1) - l, height: min(p.height, b + room + 1) - t);
  }

  // ─── Adding ────────────────────────────────────────────────────────────────

  /// Saves every piece that has a name. Those that couldn't be stay here with
  /// the reason.
  Future<({int added, int failed})> saveAll() async {
    if (saving) return (added: 0, failed: 0);
    saving = true;
    _changed();
    var (added, failed) = (0, 0);
    for (final p in [...pieces]) {
      if (p.name.trim().isEmpty) {
        p.problem = 'Say what this is first.';
        failed++;
        continue;
      }
      try {
        await _save(p);
        added++;
        pieces.remove(p);
        await _keep(); // at once, so it is never added twice
        _forget(p.id);
      } catch (_) {
        failed++;
        p.problem = 'Couldn’t be added. Try again.';
      }
    }
    saving = false;
    _changed();
    return (added: added, failed: failed);
  }
}

/// What a piece of [type] can be called.
List<String> kindsOf(String type) => {for (final k in garmentKinds) if (k.type == type) k.name}.toList();

/// Every color a piece can be named by, the palette's first.
final colourNames = [for (final c in styleColors) c.name, for (final c in everydayColours) c.name];
