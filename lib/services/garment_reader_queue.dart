import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'catalog.dart';
import 'color_harmony.dart' show everydayColours;
import 'database_service.dart';
import 'garment_kinds.dart';
import 'garment_reader.dart';
import 'garment_reader_phone.dart';
import 'local_store.dart';
import 'own_photos.dart';
import 'photo_analysis.dart' show PhotoProblem;
import 'style_rules.dart' show styleColors;

/// One piece waiting to be added, as found or as the person changed it.
class ScanPiece {
  final String id;
  final Uint8List photo;
  final double sure; // 1 when the person entered it
  String type, style, kind;
  String? colour;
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
  bool get unsure => !checked && sure < 0.8;

  ScanPiece copy(String id, {Uint8List? photo}) => ScanPiece(
      id: id, photo: photo ?? this.photo, type: type, style: style, kind: kind, colour: colour, ownName: ownName, sure: sure, checked: checked);

  Map<String, Object?> toJson() => {
        'id': id, 'type': type, 'style': style, 'kind': kind, 'colour': colour, 'name': ownName, 'sure': sure, 'checked': checked, //
      };

  static ScanPiece? fromJson(Map<String, dynamic> row, Uint8List? photo) => photo == null || !Catalog.types.contains(row['type'])
      ? null
      : ScanPiece(
          id: '${row['id']}', photo: photo, type: '${row['type']}', style: '${row['style']}', kind: '${row['kind'] ?? ''}',
          colour: row['colour'] as String?, ownName: row['name'] as String?,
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

  static const _list = 'scan/list', _folder = 'scan';

  final pieces = <ScanPiece>[];
  final photos = <ScanPhoto>[];
  int read = 0, asked = 0; // photos in this go, for "2 of 5"
  bool saving = false;
  bool full = false; // the phone has no room to keep them safe
  bool _working = false, _gone = false;
  String? _trying; // the photo being read
  Future<void> _last = Future.value();

  bool get reading => _working;
  bool get isEmpty => pieces.isEmpty && photos.isEmpty;
  Iterable<ScanPhoto> get problems => photos.where((p) => p.problem != null);

  static Future<void> _toWardrobe(ScanPiece p) => DatabaseService().addCloth(
        name: p.name.trim(),
        category: '${p.type} - ${p.style}',
        photo: p.photo,
        weatherTags: Catalog.weatherTagsFor(p.type),
      );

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

  static final _random = Random();
  static String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_random.nextInt(1 << 30).toRadixString(36)}';
  static String _file(String id) => '$_folder/$id.jpg';

  // ─── What waits on the phone ───────────────────────────────────────────────

  /// How many pieces and photos wait from last time.
  static Future<int> waiting() async {
    final all = await _kept();
    return all == null ? 0 : (all['pieces'] as List).length + (all['photos'] as List).length;
  }

  static Future<Map<String, dynamic>?> _kept() async {
    final all = await LocalStore.read(_list);
    if (all is! Map<String, dynamic> || all['pieces'] is! List || all['photos'] is! List) return null;
    // Someone else's on this phone. Theirs wait while nobody is signed in, and
    // go once another person is.
    final whose = all['who'];
    if (whose == null || whose == _who) return all;
    if (_who != null) await throwAway();
    return null;
  }

  static String? get _who => DatabaseService.client.auth.currentUser?.id;

  static Future<void> throwAway() => LocalStore.deleteFolder(_folder);

  /// Goes on where the last scan stopped.
  Future<void> load() async {
    final all = await _kept();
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
  Future<void> _keep({Map<String, Uint8List> files = const {}}) => _last = _last.then((_) => _write(files));

  Future<void> _write(Map<String, Uint8List> files) async {
    try {
      for (final MapEntry(:key, :value) in files.entries) {
        await LocalStore.writeBytes(_file(key), value);
      }
      if (isEmpty) return await throwAway();
      await LocalStore.write(_list, {
        'who': _who,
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
  Future<void> clear() {
    pieces.clear();
    photos.clear();
    return _keep();
  }

  void _forget(String id) => LocalStore.deleteBytes(_file(id)).ignore();

  // ─── Reading ───────────────────────────────────────────────────────────────

  Future<void> add(List<Uint8List> files) async {
    if (files.isEmpty) return;
    final fresh = [for (final f in files) ScanPhoto(_newId(), f)];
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
    read = asked = 0;
    while (!_gone) {
      final next = photos.where((p) => p.problem == null).firstOrNull;
      if (next == null) break;
      asked = read + photos.where((p) => p.problem == null).length;
      _trying = next.id;
      await _keep();
      try {
        final found = reader.supported
            ? [
                for (final f in await reader.read(next.file))
                  ScanPiece(
                    id: _newId(), photo: f.photo, type: f.type, kind: f.kind, colour: f.colour, sure: f.sure,
                    style: garmentKinds.where((k) => k.name == f.kind).firstOrNull?.style ?? 'Casual', //
                  ),
              ]
            : [await _whole(next)]; // the person says what it is
        _trying = null;
        if (_gone) return;
        if (!photos.contains(next)) {
          // Thrown away while it was being read.
        } else if (found.isEmpty) {
          next.problem = 'We found no clothes in this photo.';
          await _keep();
        } else {
          pieces.addAll(found);
          photos.remove(next);
          await _keep(files: {for (final p in found) p.id: p.photo});
          _forget(next.id);
        }
      } on PhotoProblem catch (e) {
        _trying = null;
        next.problem = e.message;
        await _keep();
      } catch (_) {
        _trying = null;
        next.problem = 'This photo couldn’t be read.';
        await _keep();
      }
      read++;
    }
    _working = false;
    _changed();
  }

  static Future<ScanPiece> _whole(ScanPhoto photo) async =>
      ScanPiece(id: _newId(), photo: await OwnPhotos.shrink(photo.file), type: 'T-shirt', checked: true);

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
    final halves = await compute(_halves, (piece.photo, at));
    final i = pieces.indexOf(piece);
    if (halves == null || i < 0) return;
    final top = _guess(piece.copy(_newId(), photo: halves.$1), 'Top'), bottom = _guess(piece.copy(_newId(), photo: halves.$2), 'Pants');
    pieces.replaceRange(i, i + 1, [top, bottom]);
    await _keep(files: {top.id: top.photo, bottom.id: bottom.photo});
    _forget(piece.id);
  }

  static ScanPiece _guess(ScanPiece p, String type) => p
    ..type = type
    ..kind = type == 'Top' ? 'shirt' : 'trousers'
    ..ownName = null
    ..checked = false;

  static (Uint8List, Uint8List)? _halves((Uint8List, double) job) {
    final whole = img.decodeJpg(job.$1);
    if (whole == null) return null;
    final y = (whole.height * job.$2).round().clamp(1, whole.height - 1);
    Uint8List part(int from, int to) =>
        img.encodeJpg(_trimmed(img.copyCrop(whole, x: 0, y: from, width: whole.width, height: to - from)), quality: 85, chroma: img.JpegChroma.yuv420);
    return (part(0, y), part(y, whole.height));
  }

  /// Without the empty white around it.
  static img.Image _trimmed(img.Image p) {
    var (l, t, r, b) = (p.width, p.height, -1, -1);
    for (final c in p) {
      if (c.r > 243 && c.g > 243 && c.b > 243) continue;
      (l, t, r, b) = (min(l, c.x), min(t, c.y), max(r, c.x), max(b, c.y));
    }
    if (r < 0) return p;
    final room = (max(r - l, b - t) * 0.04).round();
    (l, t) = (max(0, l - room), max(0, t - room));
    return img.copyCrop(p, x: l, y: t, width: min(p.width, r + room + 1) - l, height: min(p.height, b + room + 1) - t);
  }

  // ─── Adding ────────────────────────────────────────────────────────────────

  /// Saves every piece that has a name. Those that couldn't be stay here with
  /// the reason. [signIn] is true when an account is needed first.
  Future<({int added, int failed, bool signIn})> saveAll() async {
    if (saving) return (added: 0, failed: 0, signIn: false);
    saving = true;
    _changed();
    var (added, failed, signIn) = (0, 0, false);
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
      } on NotSignedInException {
        signIn = true;
        failed++;
        p.problem = 'Not added yet.';
      } catch (_) {
        failed++;
        p.problem = 'Couldn’t be added. Try again.';
      }
    }
    saving = false;
    _changed();
    return (added: added, failed: failed, signIn: signIn);
  }
}

/// What a piece of [type] can be called.
List<String> kindsOf(String type) => {for (final k in garmentKinds) if (k.type == type) k.name}.toList();

/// Every color a piece can be named by, the palette's first.
final colourNames = [for (final c in styleColors) c.name, for (final c in everydayColours) c.name];
