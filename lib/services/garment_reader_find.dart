import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color_harmony.dart' show everydayColours;
import 'garment_kinds.dart';
import 'garment_reader.dart';
import 'photo_analysis.dart' show PixelPhoto, rgbToLab;
import 'style_rules.dart' show styleColors;

/// Runs one of the bundled models: numbers in, numbers out.
///
/// * `touch`: 512 x 512 x (red, green, blue, 1 where someone would tap) from 0
///   to 1. Out: 512 x 512, how much each point belongs to the thing tapped.
/// * `wear`: 256 x 256 x RGB from -1 to 1. Out: 256 x 256 x 6 marks for
///   nothing, hair, body skin, face skin, clothes, other things worn.
/// * `pose`: 256 x 256 x RGB from 0 to 1. Out: 39 points of a body, five
///   numbers each, then how likely there is a body at all.
/// * `kind`: 224 x 224 x RGB from 0 to 255. Out: one mark for each of [garmentKinds].
typedef RunModel = Future<Float32List> Function(String model, Float32List input);

typedef Lab = (double, double, double);

/// Finds the clothes in a photo. The models only say where things are and what
/// they look like; every decision is made here.
class GarmentFinder {
  final RunModel run;
  final PixelPhoto photo;
  GarmentFinder(this.run, this.photo);

  static const _most = 12; // pieces from one photo

  Future<List<FoundPiece>> find() async {
    final whole = Box(0, 0, photo.width.toDouble(), photo.height.toDouble());
    final worn = await _wear(whole);
    final person = await _person(whole, worn);
    var found = person == null ? await _lying(whole, worn) : await _onBody(person);
    double most(List<_Piece> all) => all.fold(0.0, (m, p) => max(m, p.sure));
    if (person != null && most(found) < 0.35) {
      // Nothing on them makes sense: perhaps it was no person.
      final again = await _lying(whole, worn);
      if (most(again) > most(found)) found = again;
    }
    found.sort((a, b) => b.sure.compareTo(a.sure));
    if (found.length > 1) found.removeWhere((p) => p.sure < 0.06 && p != found.first);
    return [for (final p in found.take(_most)) p.done(photo)];
  }

  // ─── Models ────────────────────────────────────────────────────────────────

  /// What each point of [box] is: 0 nothing, 1 hair, 2 body, 3 face, 4 clothes, 5 other.
  Future<Uint8List> _wear(Box box) async {
    final out = await run('wear', photo.sample(box, 256, scale: 1 / 127.5, shift: -1));
    final marks = Uint8List(256 * 256);
    for (var i = 0; i < marks.length; i++) {
      var best = 0;
      for (var c = 1; c < 6; c++) {
        if (out[i * 6 + c] > out[i * 6 + best]) best = c;
      }
      marks[i] = best;
    }
    return marks;
  }

  /// What is at a point of [box], given from 0 to 1.
  Future<Mask> _touch(Box box, double x, double y, {Float32List? pixels}) async {
    final rgb = pixels ?? photo.sample(box, 512, scale: 1 / 255);
    final input = Float32List(512 * 512 * 4);
    for (var i = 0, o = 0; i < rgb.length; i += 3, o += 4) {
      input[o] = rgb[i];
      input[o + 1] = rgb[i + 1];
      input[o + 2] = rgb[i + 2];
    }
    final (cx, cy) = ((x * 512).round(), (y * 512).round());
    for (var dy = -6; dy <= 6; dy++) {
      for (var dx = -6; dx <= 6; dx++) {
        final (px, py) = (cx + dx, cy + dy);
        if (dx * dx + dy * dy > 36 || px < 0 || py < 0 || px > 511 || py > 511) continue;
        input[(py * 512 + px) * 4 + 3] = 1;
      }
    }
    return Mask(await run('touch', input), 512, 512, box);
  }

  /// How likely [mask] is each kind, from 0 to 1.
  Future<Float64List> _kinds(Mask mask) async {
    final b = mask.bounds();
    if (b == null) return Float64List(garmentKinds.length);
    final out = await run('kind', photo.sample(b.square(1.06), 224, mask: mask));
    final top = out.reduce(max);
    final p = Float64List.fromList([for (final v in out) exp(v - top)]);
    final sum = p.reduce((a, b) => a + b);
    for (var i = 0; i < p.length; i++) {
      p[i] /= sum;
    }
    return p;
  }

  /// The best kind [where] allows, and how sure that is.
  static ({GarmentKind kind, double sure}) _best(Float64List p, bool Function(GarmentKind k) where) {
    final byType = <String, double>{};
    for (var i = 0; i < p.length; i++) {
      final k = garmentKinds[i];
      if (where(k)) byType[k.type] = (byType[k.type] ?? 0) + p[i];
    }
    final all = byType.values.fold(0.0, (a, b) => a + b);
    final type = byType.entries.reduce((a, b) => b.value > a.value ? b : a);
    final byName = <String, double>{};
    for (var i = 0; i < p.length; i++) {
      final k = garmentKinds[i];
      if (where(k) && k.type == type.key) byName[k.name] = (byName[k.name] ?? 0) + p[i];
    }
    final name = byName.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return (kind: garmentKinds.firstWhere((k) => k.name == name), sure: all == 0 ? 0 : type.value / all);
  }

  static double _sum(Float64List p, bool Function(GarmentKind k) where) {
    var s = 0.0;
    for (var i = 0; i < p.length; i++) {
      if (where(garmentKinds[i])) s += p[i];
    }
    return s;
  }

  // ─── Pieces lying flat or hanging ──────────────────────────────────────────

  Future<List<_Piece>> _lying(Box whole, Uint8List worn) async {
    final pixels = photo.sample(whole, 512, scale: 1 / 255);
    final plain = _plain(pixels);
    final taps = <Mask>[];
    final seen = Uint8List(512 * 512); // already part of something
    var tries = 0;
    for (final (x, y) in _seeds) {
      final at = (y * 512).floor() * 512 + (x * 512).floor();
      if (seen[at] != 0 || tries >= 12 || (tries >= 4 && plain[at] != 0)) continue;
      tries++;
      final m = await _touch(whole, x, y, pixels: pixels);
      final share = m.share();
      if (m.v[at] < 0.5 || share < 0.003 || share > 0.92 || m.crisp() < 0.85) continue;
      for (var i = 0; i < seen.length; i++) {
        if (m.v[i] > 0.5) seen[i] = 1;
      }
      taps.add(m);
    }

    // A print or a pocket can be tapped by itself: it belongs to what is all
    // around it, unless that is the bed everything lies on.
    final rim = _rim(pixels);
    for (final m in [...taps]) {
      final around = taps.indexWhere((o) => o != m && o.share() > m.share() && m.within(o.holes()) > 0.8 && !_floor(o, pixels, rim));
      if (around < 0) continue;
      taps[around] = taps[around].plus(m);
      taps.remove(m);
    }

    // A tap beside a piece can bring it along with a bit of floor, so the
    // clearest outlines go first and the others only add what is left.
    taps.sort((a, b) => b.crisp().compareTo(a.crisp()));
    final things = <Mask>[];
    for (final m in taps) {
      final left = things.fold(m, (left, t) => left.without(t));
      final whole = left.share() > m.share() * 0.98;
      for (final part in left.parts(0.0025)) {
        if (part.crisp() < 0.8 || (!whole && _floor(part, pixels, rim))) continue;
        things.add(part);
      }
    }

    final found = <_Piece>[];
    for (final t in things) {
      final fine = _lessHanger(await _finer(t), worn);
      final p = await _kinds(fine);
      final other = _sum(p, (k) => !k.isClothing && k.name != 'outfit');
      if (other > 0.6) continue;
      final best = _best(p, (k) => k.isClothing);
      found.add(_Piece(fine, best.kind, best.sure * (1 - other)));
    }
    if (found.isEmpty) return found;
    // Small and cut off by the edge of the photo: mostly rug, or the next pair of shoes.
    final largest = found.map((f) => f.mask.area()).reduce(max);
    bool scrap(_Piece f) =>
        f.mask.area() < largest * 0.5 &&
        (f.kind.type == 'Accessory' || f.sure < 0.6) &&
        f.mask.onEdge(photo) > 0.3 * sqrt(f.mask.area());
    return _pairs([for (final f in found) if (!scrap(f)) f]);
  }

  /// Which points look like the edge of the photo and have nothing on them:
  /// floor, wall or bed, where a tap finds nothing.
  static Uint8List _plain(Float32List rgb) {
    const n = 512, r = 10;
    final rim = _rim(rgb), out = Uint8List(n * n);
    for (final (x, y) in _seeds) {
      final (cx, cy) = ((x * n).floor(), (y * n).floor());
      final here = [for (var dy = -r; dy <= r; dy += 5) for (var dx = -r; dx <= r; dx += 5) _labAt(rgb, cx + dx, cy + dy)];
      final mid = _middle(here)!;
      if (here.every((c) => labGap(c, mid) < 7) && _likeRim(mid, rim)) out[cy * n + cx] = 1;
    }
    return out;
  }

  /// The colors along the edge of the photo.
  static List<Lab> _rim(Float32List rgb) =>
      [for (var t = 4; t < 512; t += 8) for (final (x, y) in [(t, 4), (t, 507), (4, t), (507, t)]) _labAt(rgb, x, y)];

  static bool _likeRim(Lab c, List<Lab> rim) => rim.where((r) => labGap(c, r) < 7).length > rim.length * 0.12;

  static bool _floor(Mask m, Float32List rgb, List<Lab> rim) {
    final inside = <Lab>[];
    for (var y = 2; y < 512; y += 4) {
      for (var x = 2; x < 512; x += 4) {
        if (m.v[y * 512 + x] > 0.5) inside.add(_labAt(rgb, x, y));
      }
    }
    final mid = _middle(inside);
    return mid == null || _likeRim(mid, rim);
  }

  static Lab _labAt(Float32List rgb, int x, int y) {
    final i = (y.clamp(0, 511) * 512 + x.clamp(0, 511)) * 3;
    return rgbToLab((rgb[i] * 255).round(), (rgb[i + 1] * 255).round(), (rgb[i + 2] * 255).round());
  }

  /// From the middle outwards, so the first tap is on what the photo is of.
  static final _seeds = [
    for (var y = 0; y < 6; y++)
      for (var x = 0; x < 5; x++) ((x + 0.5) / 5, (y + 0.5) / 6),
  ]..sort((a, b) => _off(a).compareTo(_off(b)));
  static double _off((double, double) p) => pow(p.$1 - 0.5, 2) + pow(p.$2 - 0.5, 2).toDouble();

  /// Looks again from closer by, because small things get few points of 512.
  Future<Mask> _finer(Mask m) async {
    final b = m.bounds()!;
    if (b.width > photo.width * 0.6 || b.height > photo.height * 0.6) return m;
    final near = b.grown(0.18, photo);
    final (x, y) = m.inside();
    final again = await _touch(near, (x - near.left) / near.width, (y - near.top) / near.height);
    // Smaller and clearer means the first look brought some floor along.
    final clearer = again.crisp() > 0.93 && again.crisp() > m.crisp() + 0.02 && again.within(m) > 0.9 && again.overlapIn(m) > 0.35;
    return clearer || again.overlapIn(m) > 0.7 ? again : m;
  }

  /// Wood reads as skin to `wear`, so a hanger can be told from the piece on it.
  Mask _lessHanger(Mask m, Uint8List worn) {
    final b = m.bounds()!;
    var skin = 0, all = 0, low = 0;
    m.each((i, x, y) {
      all++;
      if (_wornAt(worn, x, y) != 2) return;
      skin++;
      if (y > b.top + b.height * 0.3) low++;
    });
    if (skin == 0 || skin > all * 0.15 || low > skin * 0.2) return m;
    final v = Float32List.fromList(m.v);
    m.each((i, x, y) {
      if (y < b.top + b.height * 0.3 && _wornAt(worn, x, y) == 2) v[i] = 0;
    });
    final cut = Mask(v, m.w, m.h, m.box);
    return cut.parts(0).firstOrNull ?? m;
  }

  int _wornAt(Uint8List worn, double x, double y) =>
      worn[min(255, (y / photo.height * 256).floor()) * 256 + min(255, (x / photo.width * 256).floor())];

  /// Two shoes side by side are one pair.
  static List<_Piece> _pairs(List<_Piece> all) {
    final out = <_Piece>[];
    for (final p in all) {
      final b = p.mask.bounds()!;
      final i = p.kind.type != 'Shoes'
          ? -1
          : out.indexWhere((o) {
              if (o.kind.type != 'Shoes' || o.paired) return false;
              final c = o.mask.bounds()!;
              final size = b.area / c.area;
              final near = (b.middle.$1 - c.middle.$1).abs() < (b.width + c.width) * 0.9 &&
                  (b.middle.$2 - c.middle.$2).abs() < (b.height + c.height) * 0.9;
              return size > 0.45 && size < 2.2 && near;
            });
      if (i < 0) {
        out.add(p);
      } else {
        final o = out[i];
        final better = o.sure >= p.sure ? o : p;
        out[i] = _Piece(o.mask, better.kind, max(o.sure, p.sure), also: p.mask);
      }
    }
    return out;
  }

  // ─── Someone wearing them ──────────────────────────────────────────────────

  Future<_Person?> _person(Box whole, Uint8List worn) async {
    var skin = 0, face = 0, cloth = 0;
    var (sx, sy) = (0.0, 0.0);
    for (var i = 0; i < worn.length; i++) {
      if (worn[i] == 2) skin++;
      if (worn[i] == 3) face++;
      if (worn[i] == 4) {
        cloth++;
        sx += i % 256;
        sy += i ~/ 256;
      }
    }
    if (cloth < worn.length * 0.01) return null;
    // The clothes nearest to the middle of all of them.
    final (mx, my) = (sx / cloth, sy / cloth);
    var (best, at) = (double.infinity, 0);
    for (var i = 0; i < worn.length; i++) {
      if (worn[i] != 4) continue;
      final d = pow(i % 256 - mx, 2) + pow(i ~/ 256 - my, 2).toDouble();
      if (d < best) (best, at) = (d, i);
    }
    final touched = await _touch(whole, (at % 256 + 0.5) / 256, (at ~/ 256 + 0.5) / 256);
    final body = touched.parts(0.01).firstOrNull;
    if (body == null) return null;
    final frame = body.bounds()!.square(1.12);
    var pose = await _pose(frame);
    if (pose != null) pose = await _pose(pose.around) ?? pose;
    final sees = face > worn.length * 0.0015 || skin > worn.length * 0.03;
    if (pose == null || pose.sure < (sees ? 0.3 : 0.8)) return null;
    // A shirt laid out flat can pass for a body, so without any skin it must
    // also look like someone dressed.
    if (!sees && (!pose.looksReal(photo) || _sum(await _kinds(body), (k) => k.name == 'outfit') < 0.4)) return null;
    return _Person(body, frame, await _wear(frame), pose);
  }

  Future<Pose?> _pose(Box box) async {
    final out = await run('pose', photo.sample(box, 256, scale: 1 / 255));
    if (out.length < 196) return null;
    return Pose(
      [for (var i = 0; i < 39; i++) (box.left + out[i * 5] / 256 * box.width, box.top + out[i * 5 + 1] / 256 * box.height)],
      [for (var i = 0; i < 39; i++) 1 / (1 + exp(-out[i * 5 + 3]))],
      out[195],
    );
  }

  Future<List<_Piece>> _onBody(_Person who) async {
    const n = 256;
    final (box, pose) = (who.frame, who.pose);
    final inPhoto = Uint8List(n * n), body = Uint8List(n * n);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final (px, py) = (box.left + (x + 0.5) / n * box.width, box.top + (y + 0.5) / n * box.height);
        final i = y * n + x;
        if (px < 0 || py < 0 || px >= photo.width || py >= photo.height) continue;
        inPhoto[i] = 1;
        if (who.mask.near(px, py) > 0.5) body[i] = 1;
      }
    }
    bool cloth(int i) => body[i] == 1 && (who.worn[i] == 4 || who.worn[i] == 0);

    // Which half of the body each bit of cloth hangs on.
    (double, double) p(int i) => ((pose.at[i].$1 - box.left) / box.width * n, (pose.at[i].$2 - box.top) / box.height * n);
    final shoulders = _mid(p(11), p(12)), hips = _mid(p(23), p(24)), knees = _mid(p(25), p(26));
    final torso = max(4.0, _dist(shoulders, hips));
    final arms = [(p(11), p(13)), (p(13), p(15)), (p(12), p(14)), (p(14), p(16))];
    final trunk = [(p(11), p(12)), (p(11), p(23)), (p(12), p(24)), (shoulders, hips)];
    final thighs = [(p(23), p(25)), (p(24), p(26)), (hips, knees)], shins = [(p(25), p(27)), (p(26), p(28))];
    final down = Float32List(n * n); // how far down the body: 0 shoulders, 1 hips, then along the legs
    final sleeve = Uint8List(n * n);
    final lab = List<Lab>.filled(n * n, (0, 0, 0));
    final rgb = photo.sample(box, n);
    for (var i = 0; i < n * n; i++) {
      if (!cloth(i)) continue;
      final q = (i % n + 0.5, (i ~/ n) + 0.5);
      lab[i] = rgbToLab(rgb[i * 3].round(), rgb[i * 3 + 1].round(), rgb[i * 3 + 2].round());
      double near(List<((double, double), (double, double))> lines) => lines.map((s) => _toLine(q, s.$1, s.$2)).reduce(min);
      final (arm, body, thigh, shin) = (near(arms), near(trunk), near(thighs), near(shins));
      final along = _along(q, shoulders, hips);
      if (min(thigh, shin) < min(arm, body) || along > 1) {
        final leg = thighs.take(2).reduce((a, b) => _toLine(q, a.$1, a.$2) < _toLine(q, b.$1, b.$2) ? a : b);
        final onThigh = _along(q, leg.$1, leg.$2) * _dist(leg.$1, leg.$2) / torso;
        down[i] = max(1 + onThigh, shin < thigh ? 1 + _dist(leg.$1, leg.$2) / torso + 0.05 : 0.8);
      } else {
        down[i] = min(along, 1.0);
        if (arm < body && along < 1.05) sleeve[i] = 1;
      }
    }

    // One piece ends and the next begins where the color changes most, near the
    // hips. No change: one piece, or two of the same color.
    final rows = [for (var k = 0; k < 60; k++) <Lab>[]]; // twentieths of a torso
    for (var i = 0; i < n * n; i++) {
      if (cloth(i) && sleeve[i] == 0) rows[(down[i] * 20).floor().clamp(0, 59)].add(lab[i]);
    }
    var (seam, change) = (1.05, 0.0);
    Lab? above, below;
    for (var k = 9; k < 38; k++) {
      final a = _middle([for (final r in rows.sublist(k - 7, k - 1)) ...r]), b = _middle([for (final r in rows.sublist(k + 1, k + 7)) ...r]);
      if (a == null || b == null) continue;
      final c = labGap(a, b) * (1 - 0.6 * (k / 20 - 1.05).abs());
      if (c > change) (seam, change, above, below) = (k / 20, c, a, b);
    }
    final twoColours = change > 11;
    final half = Uint8List(n * n); // 1 upper, 2 lower
    for (var i = 0; i < n * n; i++) {
      if (!cloth(i)) continue;
      var l = down[i] - seam;
      if (sleeve[i] == 1) l = min(l, -0.2);
      // Near the seam the color says more than the place.
      if (twoColours && l.abs() < 0.4) l = l * 0.5 + (labGap(lab[i], above!) - labGap(lab[i], below!)) / labGap(above, below) * 0.3;
      half[i] = l <= 0 ? 1 : 2;
    }
    _smooth(half, n);

    Mask pick(bool Function(int i) want) {
      final v = Float32List(n * n);
      for (var i = 0; i < v.length; i++) {
        if (want(i)) v[i] = 1;
      }
      return Mask(_blurred(v, n), n, n, box, soft: who.mask);
    }

    final all = pick((i) => half[i] != 0);
    var upper = pick((i) => half[i] == 1).tidy();
    final lower = pick((i) => half[i] == 2).tidy();
    bool inside((double, double) q) => q.$1 >= 0 && q.$2 >= 0 && q.$1 <= photo.width && q.$2 <= photo.height;
    double reach(Mask m) {
      var (least, most) = (9.0, 0.0);
      for (var i = 0; i < m.v.length; i++) {
        if (m.v[i] <= 0.5 || sleeve[i] == 1) continue;
        least = min(least, down[i]);
        most = max(most, down[i]);
      }
      return most - least;
    }

    final seesTop = upper.share() > 0.01 && reach(upper) > 0.5;
    var seesLegs = lower.share() > 0.012 && reach(lower) > 0.4;
    // A knee that is only guessed doesn't make legs of cloth without any change.
    bool knee(int k) => inside(pose.at[k]) && (change >= 4 || pose.sees[k] > 0.4);
    if (!knee(25) && !knee(26)) {
      // Cut off above the knees: the end of a long top, or a strip of trousers.
      seesLegs = seesLegs && twoColours && reach(lower) > 0.6;
      if (!twoColours) upper = all.tidy();
    }

    final found = <_Piece>[];
    bool full(GarmentKind k) => k.type == 'Dress' || k.type == 'Traditional';
    bool top(GarmentKind k) =>
        const {'Top', 'T-shirt', 'Hoodie', 'Outerwear'}.contains(k.type) || const {'kurta', 'sherwani', 'kimono', 'agbada'}.contains(k.name);
    // How likely it is one of the kinds that may hang there at all counts too:
    // a guess between the wrong ones is not a sure one.
    _Piece piece(Mask m, Float64List p, bool Function(GarmentKind k) where) {
      final best = _best(p, where), rest = 1 - _sum(p, (k) => k.name == 'outfit');
      return _Piece(m, best.kind, best.sure * sqrt((_sum(p, where) / max(1e-6, rest)).clamp(0.0, 1.0)));
    }

    bool legs(GarmentKind k) => k.type == 'Pants' || k.name == 'dhoti';
    var one = false;
    if (seesTop && lower.share() > 0.01) {
      final p = await _kinds(all);
      final together = _sum(p, full), split = _sum(p, (k) => k.name == 'outfit' || k.type == 'Pants' || top(k) && k.type != 'Traditional');
      final likeness = change < 8 ? 2.5 : (change < 18 ? 1.0 : 0.4);
      final best = _best(p, full);
      final draped = const {'saree', 'lehenga choli', 'hanbok', 'kimono', 'agbada', 'ao dai'}.contains(best.kind.name);
      final odds = together / max(1e-6, split) * (draped ? max(1.0, likeness) : likeness);
      if (odds > 1) {
        one = true;
        found.add(_Piece(all.tidy(), best.kind, best.sure * (odds / (1 + odds))));
      }
    }
    if (!one) {
      final low = seesLegs ? await _kinds(lower) : null;
      // A long sweater without a seam: its lower half is no trousers.
      final knees = inside(pose.at[25]) || inside(pose.at[26]);
      final long = low != null && seesTop && !twoColours && _sum(low, legs) < (knees ? 0.05 : 0.5) * (1 - _sum(low, (k) => k.name == 'outfit'));
      if (long) upper = all.tidy();
      final alone = low == null || long;
      if (seesTop || alone && upper.share() > 0.02) {
        final p = await _kinds(upper);
        // Photographed from the waist down, or close by: it need not be a top.
        final where = !alone || _sum(p, top) > 0.15 ? top : (_sum(p, legs) > _sum(p, full) ? legs : full);
        found.add(piece(upper, p, where));
      }
      if (low != null && !long) found.add(piece(lower, low, legs));
    }

    // Shoes: what is on the feet and is neither skin nor trousers.
    final shin = max(4.0, (_dist(p(25), p(27)) + _dist(p(26), p(28))) / 2);
    final feet = [for (final i in [27, 28, 29, 30, 31, 32]) if (inside(pose.at[i]) && pose.sees[i] > 0.4) p(i)];
    if (feet.isNotEmpty) {
      final toes = [for (final i in [29, 30, 31, 32]) p(i)];
      double off(int i, List<(double, double)> from) => from.map((f) => _dist(f, (i % n + 0.5, (i ~/ n) + 0.5))).reduce(min);
      final onToes = _middle([
        for (var i = 0; i < n * n; i++)
          if (body[i] == 1 && who.worn[i] != 2 && who.worn[i] != 4 && off(i, toes) < shin * 0.12) rgbToLab(rgb[i * 3].round(), rgb[i * 3 + 1].round(), rgb[i * 3 + 2].round()),
      ]);
      final hem = seesLegs || one ? _middle([for (var i = 0; i < n * n; i++) if (half[i] == 2 && off(i, feet) < shin * 0.8 && off(i, feet) > shin * 0.25) lab[i]]) : null;
      final shoes = pick((i) {
        if (body[i] == 0 || who.worn[i] == 2 || (who.worn[i] == 4 && off(i, toes) > shin * 0.1)) return false;
        if (off(i, feet) > shin * (who.worn[i] == 5 ? 0.42 : 0.14)) return false;
        if (hem == null || onToes == null || labGap(hem, onToes) < 10) return true;
        final c = rgbToLab(rgb[i * 3].round(), rgb[i * 3 + 1].round(), rgb[i * 3 + 2].round());
        return labGap(c, onToes) < labGap(c, hem) + 4;
      }).tidy();
      if (shoes.share() > 0.0015) {
        final p = await _kinds(shoes);
        bool worn(GarmentKind k) => k.type == 'Shoes';
        if (_sum(p, worn) > 0.25) found.add(piece(shoes, p, worn));
      }
    }

    // A hat, a bag, a scarf: other things worn, away from the feet.
    final rest = pick((i) {
      if (body[i] == 0 || who.worn[i] != 5) return false;
      final q = (i % n + 0.5, (i ~/ n) + 0.5);
      return feet.isEmpty || feet.map((f) => _dist(f, q)).reduce(min) > shin * 0.6;
    });
    for (final part in rest.parts(0.006).take(2)) {
      final b = part.bounds()!;
      final onHead = b.middle.$2 < pose.at[0].$2;
      final p = await _kinds(part);
      final best = _best(p, (k) => k.type == 'Accessory' && (!onHead || const {'cap', 'beanie', 'hat', 'scarf'}.contains(k.name)));
      final real = _sum(p, (k) => k.isClothing);
      if (real < 0.4) continue;
      found.add(_Piece(part, best.kind, min(best.sure * real, _sum(p, (k) => k.type == 'Accessory')) * 0.7));
    }
    return found;
  }
}

// ─── What was found ───────────────────────────────────────────────────────────

class _Piece {
  final Mask mask;
  final GarmentKind kind;
  final double sure;
  final Mask? also; // the other shoe
  const _Piece(this.mask, this.kind, this.sure, {this.also});

  bool get paired => also != null;

  FoundPiece done(PixelPhoto photo) {
    var b = mask.bounds()!;
    if (also?.bounds() case final c?) b = b.joined(c);
    final cut = photo.cut(b.grown(0.04, photo), [mask, ?also]);
    return FoundPiece(photo: cut.jpg, type: kind.type, kind: kind.name, colour: cut.colour, sure: sure.clamp(0, 1).toDouble());
  }
}

class _Person {
  final Mask mask;
  final Box frame; // the square around them
  final Uint8List worn; // what each point of the square is
  final Pose pose;
  const _Person(this.mask, this.frame, this.worn, this.pose);
}

class Pose {
  final List<(double, double)> at; // in the photo; 11 to 32 are shoulders to toes
  final List<double> sees;
  final double sure;
  const Pose(this.at, this.sees, this.sure);

  /// The square the model reads best: around the hips, as large as the body.
  Box get around {
    final (c, top) = (at[33], at[34]);
    final r = _dist(c, top) * 1.25;
    return Box(c.$1 - r, c.$2 - r, c.$1 + r, c.$2 + r);
  }

  /// Clothes on a hanger can pass for a body without its head and hands.
  bool looksReal(PixelPhoto photo) {
    bool here(int i) => sees[i] > 0.7 && at[i].$1 > 0 && at[i].$2 > 0 && at[i].$1 < photo.width && at[i].$2 < photo.height;
    return [23, 24, 25, 26, 27, 28].where(here).length >= 5 || [11, 12, 13, 14, 15, 16].where(here).length == 6;
  }
}

double _dist((double, double) a, (double, double) b) => sqrt(pow(a.$1 - b.$1, 2) + pow(a.$2 - b.$2, 2));
(double, double) _mid((double, double) a, (double, double) b) => ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
/// How far along the line from [a] to [b] a point is: 0 at a, 1 at b.
double _along((double, double) p, (double, double) a, (double, double) b) {
  final (dx, dy) = (b.$1 - a.$1, b.$2 - a.$2);
  return ((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / max(1e-6, dx * dx + dy * dy);
}

double _toLine((double, double) p, (double, double) a, (double, double) b) {
  final (dx, dy) = (b.$1 - a.$1, b.$2 - a.$2);
  final len = dx * dx + dy * dy;
  final t = len == 0 ? 0.0 : (((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / len).clamp(0.0, 1.0);
  return _dist(p, (a.$1 + dx * t, a.$2 + dy * t));
}

Lab? _middle(List<Lab> all) {
  if (all.length < 20) return null;
  double median(double Function(Lab) of) => (all.map(of).toList()..sort())[all.length ~/ 2];
  return (median((c) => c.$1), median((c) => c.$2), median((c) => c.$3));
}

/// How different two colors look. Light and shade count for less than hue.
double labGap(Lab a, Lab b, {double light = 0.6}) =>
    sqrt(pow((a.$1 - b.$1) * light, 2) + pow(a.$2 - b.$2, 2) + pow(a.$3 - b.$3, 2));

/// Rounds the steps of a coarse outline.
Float32List _blurred(Float32List v, int n) {
  var from = v;
  for (var round = 0; round < 2; round++) {
    final to = Float32List(v.length);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        var sum = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            sum += from[(y + dy).clamp(0, n - 1) * n + (x + dx).clamp(0, n - 1)];
          }
        }
        to[y * n + x] = sum / 9;
      }
    }
    from = to;
  }
  return from;
}

/// Each point takes the half most points around it have.
void _smooth(Uint8List half, int n) {
  for (var round = 0; round < 3; round++) {
    final from = Uint8List.fromList(half);
    for (var y = 2; y < n - 2; y++) {
      for (var x = 2; x < n - 2; x++) {
        if (from[y * n + x] == 0) continue;
        var (a, b) = (0, 0);
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final h = from[(y + dy) * n + x + dx];
            if (h == 1) a++;
            if (h == 2) b++;
          }
        }
        half[y * n + x] = a >= b ? 1 : 2;
      }
    }
  }
}

// ─── Places and shapes ────────────────────────────────────────────────────────

/// A place in the photo, in its pixels. It may reach past the edges.
class Box {
  final double left, top, right, bottom;
  const Box(this.left, this.top, this.right, this.bottom);
  double get width => right - left;
  double get height => bottom - top;
  double get area => width * height;
  (double, double) get middle => ((left + right) / 2, (top + bottom) / 2);

  Box square(double room) {
    final r = max(width, height) * room / 2;
    final (x, y) = middle;
    return Box(x - r, y - r, x + r, y + r);
  }

  Box grown(double by, PixelPhoto within) {
    final d = max(width, height) * by;
    return Box(max(0, left - d), max(0, top - d), min(within.width.toDouble(), right + d), min(within.height.toDouble(), bottom + d));
  }

  Box joined(Box b) => Box(min(left, b.left), min(top, b.top), max(right, b.right), max(bottom, b.bottom));
}

/// Where something is: from 0 to 1 for each point of a grid over [box].
class Mask {
  final Float32List v;
  final int w, h;
  final Box box;
  final Mask? soft; // a finer outline this one stays inside of
  const Mask(this.v, this.w, this.h, this.box, {this.soft});

  double at(double x, double y) => v[(y * h).floor().clamp(0, h - 1) * w + (x * w).floor().clamp(0, w - 1)];

  /// The value at a point of the photo, between the grid's points.
  double near(double px, double py) {
    final x = (px - box.left) / box.width * w - 0.5, y = (py - box.top) / box.height * h - 0.5;
    if (x < -0.5 || y < -0.5 || x > w - 0.5 || y > h - 0.5) return 0;
    final x0 = x.floor().clamp(0, w - 1), y0 = y.floor().clamp(0, h - 1);
    final x1 = min(x0 + 1, w - 1), y1 = min(y0 + 1, h - 1);
    final (fx, fy) = ((x - x0).clamp(0.0, 1.0), (y - y0).clamp(0.0, 1.0));
    final value = (v[y0 * w + x0] * (1 - fx) + v[y0 * w + x1] * fx) * (1 - fy) + (v[y1 * w + x0] * (1 - fx) + v[y1 * w + x1] * fx) * fy;
    return soft == null ? value.clamp(0.0, 1.0) : min(value, soft!.near(px, py));
  }

  /// Calls [f] with every point that is in, and its place in the photo.
  void each(void Function(int i, double x, double y) f) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (v[y * w + x] > 0.5) f(y * w + x, box.left + (x + 0.5) / w * box.width, box.top + (y + 0.5) / h * box.height);
      }
    }
  }

  double share() => v.where((e) => e > 0.5).length / v.length;

  /// How sharp the outline is: near 1 for a thing, less for a patch of floor.
  double crisp() {
    var (sure, maybe) = (0, 0);
    for (final e in v) {
      if (e > 0.2) maybe++;
      if (e > 0.8) sure++;
    }
    return maybe == 0 ? 0 : sure / maybe;
  }

  double area() => share() * box.area;

  /// How much of the photo's edge it lies along, in photo pixels.
  double onEdge(PixelPhoto photo) {
    final (dx, dy) = (box.width / w, box.height / h);
    var along = 0.0;
    each((i, x, y) {
      if (x < 2.5 * dx || x > photo.width - 2.5 * dx) along += dy / 2.5;
      if (y < 2.5 * dy || y > photo.height - 2.5 * dy) along += dx / 2.5;
    });
    return along;
  }

  Mask plus(Mask o) {
    final out = Float32List.fromList(v);
    for (var i = 0; i < out.length; i++) {
      out[i] = max(out[i], o.v[i]);
    }
    return Mask(out, w, h, box, soft: soft);
  }

  /// What it goes all the way around.
  Mask holes() {
    final out = Float32List(v.length)..fillRange(0, v.length, 1);
    final queue = <int>[];
    void open(int i) {
      if (out[i] == 0 || v[i] > 0.5) return;
      out[i] = 0;
      queue.add(i);
    }

    for (var x = 0; x < w; x++) {
      open(x);
      open((h - 1) * w + x);
    }
    for (var y = 0; y < h; y++) {
      open(y * w);
      open(y * w + w - 1);
    }
    while (queue.isNotEmpty) {
      final i = queue.removeLast(), x = i % w;
      if (x > 0) open(i - 1);
      if (x < w - 1) open(i + 1);
      if (i >= w) open(i - w);
      if (i < v.length - w) open(i + w);
    }
    for (var i = 0; i < out.length; i++) {
      if (v[i] > 0.5) out[i] = 0;
    }
    return Mask(out, w, h, box);
  }

  Mask without(Mask o) {
    final out = Float32List.fromList(v);
    for (var i = 0; i < out.length; i++) {
      out[i] = max(0, min(out[i], 1 - o.v[i]));
    }
    return Mask(out, w, h, box, soft: soft);
  }

  Box? bounds() {
    var (l, t, r, b) = (w, h, -1, -1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (v[y * w + x] <= 0.5) continue;
        l = min(l, x);
        r = max(r, x);
        t = min(t, y);
        b = max(b, y);
      }
    }
    if (r < 0) return null;
    return Box(box.left + l / w * box.width, box.top + t / h * box.height, box.left + (r + 1) / w * box.width, box.top + (b + 1) / h * box.height);
  }

  /// How much of the two outlines is shared; [o] may lie on another grid.
  double overlapIn(Mask o) {
    var (mine, both, theirs) = (0.0, 0.0, 0.0);
    final cell = box.area / v.length, other = o.box.area / o.v.length;
    each((i, x, y) {
      mine += cell;
      if (o.near(x, y) > 0.5) both += cell;
    });
    o.each((_, _, _) => theirs += other);
    return both / max(1e-9, mine + theirs - both);
  }

  /// How much of this lies inside [o].
  double within(Mask o) {
    var (n, both) = (0, 0);
    each((i, x, y) {
      n++;
      if (o.near(x, y) > 0.5) both++;
    });
    return n == 0 ? 0 : both / n;
  }

  /// A point well inside, in the photo: the one farthest from the outline.
  (double, double) inside() {
    final d = Int32List(v.length);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (v[i] > 0.5) d[i] = 1 + min(x > 0 ? d[i - 1] : 0, y > 0 ? d[i - w] : 0);
      }
    }
    var best = 0;
    for (var y = h - 1; y >= 0; y--) {
      for (var x = w - 1; x >= 0; x--) {
        final i = y * w + x;
        if (d[i] > 0) d[i] = min(d[i], 1 + min(x < w - 1 ? d[i + 1] : 0, y < h - 1 ? d[i + w] : 0));
        if (d[i] > d[best]) best = i;
      }
    }
    return (box.left + (best % w + 0.5) / w * box.width, box.top + (best ~/ w + 0.5) / h * box.height);
  }

  /// The separate parts that cover at least [share] of the grid, largest first.
  List<Mask> parts(double share) {
    final mark = Int32List(v.length), sizes = <int>[0];
    final queue = Int32List(v.length);
    for (var start = 0; start < v.length; start++) {
      if (v[start] <= 0.5 || mark[start] != 0) continue;
      final id = sizes.length;
      var (from, to) = (0, 1);
      queue[0] = start;
      mark[start] = id;
      while (from < to) {
        final i = queue[from++], x = i % w;
        for (final j in [if (x > 0) i - 1, if (x < w - 1) i + 1, if (i >= w) i - w, if (i < v.length - w) i + w]) {
          if (v[j] <= 0.5 || mark[j] != 0) continue;
          mark[j] = id;
          queue[to++] = j;
        }
      }
      sizes.add(to);
    }
    final ids = [for (var i = 1; i < sizes.length; i++) if (sizes[i] >= max(1, share * v.length)) i]..sort((a, b) => sizes[b].compareTo(sizes[a]));
    if (ids.length == 1 && sizes.length == 2) return [this];
    return [for (final id in ids) _only(mark, {id})];
  }

  /// Without the crumbs.
  Mask tidy() {
    final all = parts(0);
    if (all.length < 2) return this;
    final sizes = [for (final p in all) p.share()];
    final v = Float32List(this.v.length);
    for (var k = 0; k < all.length; k++) {
      if (sizes[k] < sizes.first * 0.06) continue;
      for (var i = 0; i < v.length; i++) {
        if (all[k].v[i] > 0.5) v[i] = all[k].v[i];
      }
    }
    return Mask(v, w, h, box, soft: soft);
  }

  /// One part with its soft edge.
  Mask _only(Int32List mark, Set<int> ids) {
    final out = Float32List(v.length);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (v[i] <= 0) continue;
        final mine = mark[i] != 0
            ? ids.contains(mark[i])
            : (x > 0 && ids.contains(mark[i - 1])) || (x < w - 1 && ids.contains(mark[i + 1])) || (i >= w && ids.contains(mark[i - w])) || (i < v.length - w && ids.contains(mark[i + w]));
        if (mine) out[i] = v[i];
      }
    }
    return Mask(out, w, h, box, soft: soft);
  }
}

// ─── Pixels ───────────────────────────────────────────────────────────────────

extension Cutting on PixelPhoto {
  /// [box] as [size] x [size] pixels of red, green and blue. Outside the photo,
  /// and outside [mask], it is white.
  Float32List sample(Box box, int size, {double scale = 1, double shift = 0, Mask? mask}) {
    final out = Float32List(size * size * 3);
    final (sx, sy) = (box.width / size, box.height / size);
    // Several photo pixels for one of these: look at a few of them.
    final (nx, ny) = (sx.ceil().clamp(1, 6), sy.ceil().clamp(1, 6));
    for (var y = 0, o = 0; y < size; y++) {
      for (var x = 0; x < size; x++, o += 3) {
        var (r, g, b) = (0.0, 0.0, 0.0);
        for (var j = 0; j < ny; j++) {
          final fy = box.top + (y + (j + 0.5) / ny) * sy;
          for (var i = 0; i < nx; i++) {
            final fx = box.left + (x + (i + 0.5) / nx) * sx;
            if (fx < 0 || fy < 0 || fx >= width || fy >= height) {
              r += 255;
              g += 255;
              b += 255;
              continue;
            }
            final p = (fy.floor() * width + fx.floor()) * 4;
            r += rgba[p];
            g += rgba[p + 1];
            b += rgba[p + 2];
          }
        }
        final n = nx * ny;
        r /= n;
        g /= n;
        b /= n;
        if (mask != null) {
          final a = mask.near(box.left + (x + 0.5) * sx, box.top + (y + 0.5) * sy);
          r = r * a + 255 * (1 - a);
          g = g * a + 255 * (1 - a);
          b = b * a + 255 * (1 - a);
        }
        out[o] = r * scale + shift;
        out[o + 1] = g * scale + shift;
        out[o + 2] = b * scale + shift;
      }
    }
    return out;
  }

  /// What is inside [masks], on white, and the name of its color.
  ({Uint8List jpg, String? colour}) cut(Box box, List<Mask> masks) {
    final (l, t) = (box.left.floor(), box.top.floor());
    final (w, h) = (max(1, box.right.ceil() - l), max(1, box.bottom.ceil() - t));
    final out = img.Image(width: w, height: h);
    final colours = <Lab>[];
    final every = max(1, sqrt(w * h / 6000).floor());
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final (px, py) = (l + x, t + y);
        var a = 0.0;
        for (final m in masks) {
          a = max(a, m.near(px + 0.5, py + 0.5));
        }
        a = ((a - 0.35) / 0.3).clamp(0.0, 1.0); // a crisp edge without a halo
        var (r, g, b) = (255, 255, 255);
        if (a > 0 && px >= 0 && py >= 0 && px < width && py < height) {
          final p = (py * width + px) * 4;
          r = (rgba[p] * a + 255 * (1 - a)).round();
          g = (rgba[p + 1] * a + 255 * (1 - a)).round();
          b = (rgba[p + 2] * a + 255 * (1 - a)).round();
          if (a == 1 && x % every == 0 && y % every == 0) colours.add(rgbToLab(r, g, b));
        }
        out.setPixelRgb(x, y, r, g, b);
      }
    }
    final small = max(w, h) > 900 ? img.copyResize(out, width: w >= h ? 900 : null, height: h > w ? 900 : null, interpolation: img.Interpolation.average) : out;
    return (jpg: img.encodeJpg(small, quality: 82, chroma: img.JpegChroma.yuv420), colour: colourName(colours));
  }
}

/// The name of the color most of these are; null when no name fits.
String? colourName(List<Lab> all) {
  if (all.isEmpty) return null;
  final seen = mainColour(all);
  // Cloth in a photo is darker and duller than the swatch of its color, by
  // this much on the library's photos.
  final main = (min(100.0, seen.$1 + 5), seen.$2 * 1.35, seen.$3 * 1.35);
  String? near(Lab c) {
    String? best;
    var least = 26.0;
    for (final (name, lab) in _named) {
      final d = labGap(c, lab);
      if (d < least) (best, least) = (name, d);
    }
    return best;
  }

  return near(main) ?? near(seen); // already as bright as its swatch
}

final _named = [
  ('Black', rgbToLab(43, 45, 56)), // black cloth in blue daylight
  for (final c in styleColors) (c.name, rgbToLab((c.color.r * 255).round(), (c.color.g * 255).round(), (c.color.b * 255).round())),
  for (final c in everydayColours) (c.name, rgbToLab((c.color.r * 255).round(), (c.color.g * 255).round(), (c.color.b * 255).round())),
];

/// The middle of the largest group of like colors.
Lab mainColour(List<Lab> all) {
  final by = [...all]..sort((a, b) => a.$1.compareTo(b.$1));
  var mids = [by[by.length ~/ 8], by[by.length ~/ 2], by[by.length * 7 ~/ 8]];
  var groups = <List<Lab>>[];
  for (var round = 0; round < 8; round++) {
    groups = [for (final _ in mids) <Lab>[]];
    for (final c in all) {
      var k = 0;
      for (var i = 1; i < mids.length; i++) {
        if (labGap(c, mids[i]) < labGap(c, mids[k])) k = i;
      }
      groups[k].add(c);
    }
    mids = [
      for (var i = 0; i < mids.length; i++)
        if (groups[i].isEmpty)
          mids[i]
        else
          (
            groups[i].fold(0.0, (s, c) => s + c.$1) / groups[i].length,
            groups[i].fold(0.0, (s, c) => s + c.$2) / groups[i].length,
            groups[i].fold(0.0, (s, c) => s + c.$3) / groups[i].length,
          ),
    ];
  }
  // Folds and shade split one cloth into groups of the same hue: count them as one.
  var (best, size) = (0, -1);
  for (var i = 0; i < mids.length; i++) {
    var n = 0;
    for (var j = 0; j < mids.length; j++) {
      if (labGap(mids[i], mids[j], light: 0.3) < 12) n += groups[j].length;
    }
    if (n > size || (n == size && groups[i].length > groups[best].length)) (best, size) = (i, n);
  }
  return mids[best];
}
