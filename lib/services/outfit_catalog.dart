import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'catalog.dart';
import 'database_service.dart';
import 'local_store.dart';
import 'style_rules.dart';

/// A garment someone could own, in the colors it is usually made in.
class CatalogGarment {
  final String id, type, who, material; // who: men, women or all
  final String name; // as it reads after a color: "Oxford shirt" in "Navy Oxford shirt"
  final String? cut; // null when it comes in every cut
  final int low, high; // the air it suits with nothing over it, in Celsius
  final int formality; // 1 lounging to 5 black tie
  final Set<String> vibes, places;
  final List<StyleColor> colors; // empty when the name says it
  final int rain, wind; // 0 spoilt by it, 2 keeps it off
  final String? photo; // its name in `PhotoLibrary`, when that shows this very garment

  CatalogGarment._(Map<String, dynamic> j)
      : id = j['id'] as String,
        type = j['type'] as String,
        who = j['who'] as String,
        material = j['material'] as String,
        name = j['name'] as String,
        cut = j['cut'] as String?,
        low = j['low'] as int,
        high = j['high'] as int,
        formality = j['formality'] as int,
        vibes = {...(j['vibes'] as List).cast<String>()},
        places = {...(j['places'] as List).cast<String>()},
        colors = [for (final c in j['colors'] as List) _colors[c] ?? (throw FormatException('color $c'))],
        rain = j['rain'] as int,
        wind = j['wind'] as int,
        photo = j['photo'] as String? {
    if (!Catalog.types.contains(type) || !const {'men', 'women', 'all'}.contains(who) || low >= high) {
      throw FormatException('garment $id');
    }
  }

  static final _colors = {for (final c in styleColors) c.name: c};

  /// "Navy Oxford shirt", or "Blue jeans" when it has a color of its own.
  String named(StyleColor? color) =>
      color == null ? name[0].toUpperCase() + name.substring(1) : '${color.name} $name';
}

typedef CatalogPiece = ({CatalogGarment garment, StyleColor? color});

/// A whole outfit from the collection, dressed from the body out.
class CatalogLook {
  final String id, name;
  final bool womens;
  final String? place; // the tradition it belongs to
  final int low, high; // the air it suits as it is worn, in Celsius
  final Set<Occasion> occasions;
  final bool atHome; // for a day in, which isn't an occasion to dress for
  final List<CatalogPiece> pieces;
  final int rain; // 0 spoilt by it, 2 keeps it off

  CatalogLook._(Map<String, dynamic> j, Map<String, CatalogGarment> garments)
      : id = j['id'] as String,
        name = j['name'] as String,
        womens = j['who'] == 'women',
        place = j['place'] as String?,
        low = j['low'] as int,
        high = j['high'] as int,
        occasions = {for (final o in j['occasions'] as List) ?Occasion.values.asNameMap()[o]},
        atHome = (j['occasions'] as List).contains('home'),
        pieces = [
          for (final p in j['pieces'] as List)
            (
              garment: garments[(p as Map)['garment']] ?? (throw FormatException('garment ${p['garment']}')),
              color: p['color'] == null ? null : CatalogGarment._colors[p['color']] ?? (throw FormatException('color ${p['color']}')),
            ),
        ],
        rain = j['rain'] as int {
    final types = {for (final g in worn) g.type};
    final whole = types.contains('Dress') ||
        types.contains('Traditional') ||
        types.contains('Pants') && types.any(const {'Top', 'T-shirt', 'Hoodie'}.contains);
    if (!whole || low >= high || occasions.isEmpty && !atHome) throw FormatException('look $id');
  }

  Iterable<CatalogGarment> get worn => pieces.map((p) => p.garment);

  /// What is left once the coat or jacket comes off.
  late final List<CatalogGarment> body = [
    for (final g in worn) if (!const {'Outerwear', 'Accessory', 'Shoes'}.contains(g.type)) g, //
  ];
  late final List<CatalogGarment> layers = [for (final g in worn) if (g.type == 'Outerwear') g];

  /// The air it suits without a layer.
  late final int bareLow = body.fold(-40, (n, g) => g.low > n ? g.low : n);
  late final int bareHigh = body.fold(60, (n, g) => g.high < n ? g.high : n);
}

/// The outfit collection: a copy comes with the app, so it works at once and
/// offline, and a newer one is fetched from the database when there is one.
///
/// Written in `tool/catalog`. Only the version is looked at, and at most once a
/// day; nothing about the person is sent.
class OutfitCatalog {
  final int version;
  final Map<String, CatalogGarment> garments;
  final List<CatalogLook> looks;
  OutfitCatalog._(this.version, this.garments, this.looks);

  static final _none = OutfitCatalog._(0, const {}, const []);
  static OutfitCatalog _current = _none;
  static Future<OutfitCatalog>? _loading;

  /// What [load] found; empty before that.
  static OutfitCatalog get current => _current;

  static Future<OutfitCatalog> load() => _loading ??= _load().onError((e, stack) {
        _loading = null; // so that trying again does
        Error.throwWithStackTrace(e!, stack);
      });

  static Future<OutfitCatalog> _load() async {
    // Not `loadString`: it starts another thread to read text this long.
    final bytes = await rootBundle.load('assets/catalog.json');
    final own = parse(jsonDecode(utf8.decode(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes))));
    _current = own;
    final kept = await LocalStore.read(_store);
    if (kept is Map && kept['version'] is int && (kept['version'] as int) > own.version) {
      try {
        _current = parse(kept);
      } on FormatException {
        await LocalStore.delete(_store).onError((_, _) {});
      }
    }
    unawaited(refresh(_Tables()));
    return _current;
  }

  static const _store = 'catalog', _checked = 'catalog-checked';

  /// Reads a copy, leaving out looks this version of the app can't show.
  /// Throws a [FormatException] when what's left is no collection to dress from.
  static OutfitCatalog parse(Object? json) {
    if (json is! Map || json['version'] is! int || json['garments'] is! List || json['outfits'] is! List) {
      throw const FormatException('catalog');
    }
    List<T> read<T>(Object? rows, T Function(Map<String, dynamic>) one) {
      final out = <T>[];
      for (final row in rows as List) {
        try {
          out.add(one((row as Map).cast<String, dynamic>()));
        } on FormatException {
          continue; // a color, a type or a plan from a later version
        } on TypeError {
          continue;
        }
      }
      return out;
    }

    final garments = {for (final g in read(json['garments'], CatalogGarment._)) g.id: g};
    final looks = {for (final l in read(json['outfits'], (j) => CatalogLook._(j, garments))) l.id: l}.values.toList();
    for (final o in Occasion.values) {
      for (final womens in [false, true]) {
        if (!looks.any((l) => l.womens == womens && l.occasions.contains(o))) throw FormatException('no ${o.name} looks');
      }
    }
    return OutfitCatalog._(json['version'] as int, garments, looks);
  }

  /// Fetches a newer copy for the next start, so today's outfits stay put.
  /// Never throws: without a connection, or without the tables, all stays as it is.
  static Future<void> refresh(CatalogSource from, {DateTime? now}) async {
    final time = (now ?? DateTime.now()).millisecondsSinceEpoch;
    try {
      final last = await LocalStore.read(_checked);
      if (last is int && time >= last && time - last < const Duration(days: 1).inMilliseconds) return;
      final version = await from.version();
      if (version != null && version > _current.version) {
        final fresh = {'version': version, 'garments': await from.garments(), 'outfits': await from.outfits()};
        // Published again while it was being read: the halves may not match.
        if (await from.version() != version) return;
        parse(fresh);
        await LocalStore.write(_store, fresh);
      }
      await LocalStore.write(_checked, time);
    } catch (e) {
      if (e is! PostgrestException && e is! FormatException) return; // no connection
      // The server answered, but not with a catalog. Ask again tomorrow.
      await LocalStore.write(_checked, time).onError((_, _) {});
    }
  }

  /// Traditional pieces of one place, as people name them.
  Iterable<CatalogGarment> wornIn(String place) => garments.values.where((g) => g.places.contains(place));
}

/// Where a newer catalog comes from.
abstract interface class CatalogSource {
  Future<int?> version();
  Future<List<Map<String, dynamic>>> garments();
  Future<List<Map<String, dynamic>>> outfits();
}

class _Tables implements CatalogSource {
  static const _wait = Duration(seconds: 20);

  @override
  Future<int?> version() async =>
      (await DatabaseService.client.from('catalog_version').select('version').maybeSingle().timeout(_wait))?['version'] as int?;

  @override
  Future<List<Map<String, dynamic>>> garments() => _all('catalog_garments');
  @override
  Future<List<Map<String, dynamic>>> outfits() => _all('catalog_outfits');

  /// The server gives at most a thousand rows at a time.
  Future<List<Map<String, dynamic>>> _all(String table) async {
    const page = 500;
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final next = await DatabaseService.client.from(table).select().order('id').range(rows.length, rows.length + page - 1).timeout(_wait);
      rows.addAll(next);
      if (next.length < page) return rows;
    }
  }
}

/// The looks someone was shown lately, kept on this phone only, so that ideas
/// don't come round again within days.
class RecentLooks {
  static const _store = 'recent-looks', _days = 14, _most = 300;

  /// Look id to the last two days it was shown on, newest first. The day before
  /// is kept so that today's order of ideas doesn't change once one is shown.
  final Map<String, List<int>> _seen;
  final bool _keep;
  RecentLooks([Map<String, List<int>>? seen]) : _seen = {...?seen}, _keep = false;
  RecentLooks._(this._seen) : _keep = true;

  static Future<RecentLooks>? _loading;
  static RecentLooks? _mine;
  static int _forgotten = 0;
  static Future<RecentLooks> load() => _loading ??= _load();

  /// They are for one person only. Pages that are open keep the same list, empty.
  static Future<void> forget() {
    _forgotten++;
    _mine?._seen.clear();
    return LocalStore.delete(_store);
  }

  /// Reads them again, as after the app was closed.
  @visibleForTesting
  static void reopen() => _loading = _mine = null;

  static Future<RecentLooks> _load() async {
    final before = _forgotten;
    final kept = await LocalStore.read(_store), today = dayOf(DateTime.now());
    return _mine = RecentLooks._({
      if (kept is Map<String, dynamic> && before == _forgotten)
        for (final MapEntry(:key, :value) in kept.entries)
          if (value is List && value.isNotEmpty && value.every((d) => d is int) && today - (value.first as int) <= _days)
            key: value.cast<int>().toList(),
    });
  }

  static int dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// How many days ago a look was last shown, not counting today.
  int? daysSince(String look, DateTime now) {
    final today = dayOf(now), day = _seen[look]?.where((d) => d < today).firstOrNull;
    return day == null || today - day > _days ? null : today - day;
  }

  bool today(String look, DateTime now) => _seen[look]?.first == dayOf(now);

  void saw(String look, DateTime now) {
    final today = dayOf(now);
    _seen[look] = [today, ...?_seen.remove(look)?.where((d) => d != today).take(1)];
    while (_seen.length > _most) {
      _seen.remove(_seen.keys.first);
    }
    if (_keep) unawaited(LocalStore.write(_store, _seen).onError((_, _) {})); // forgetting one is no loss
  }
}
