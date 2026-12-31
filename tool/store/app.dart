import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:http/http.dart' as http;
import 'package:shivanjay/main.dart' as app;
import 'package:shivanjay/screens/scan_screen.dart';
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The app as `pictures.mjs` photographs it. It is the real one, except that a
/// browser can't read photos of clothes. With `?scan`, the scan opens on what
/// the reader of the Android app found in five library photos: `scan/found.json`
/// holds its own answers and cut-outs.
class _Found implements GarmentReader {
  final List<Map<String, dynamic>> answers;
  _Found(this.answers);
  int _next = 0;

  @override
  bool get supported => true;

  @override
  Future<List<FoundPiece>> read(Uint8List file) async {
    final a = answers[_next++];
    return [FoundPiece(photo: file, type: a['type'], kind: a['kind'], colour: a['colour'], sure: (a['sure'] as num).toDouble())];
  }
}

Future<void> main() async {
  if (!Uri.base.queryParameters.containsKey('scan')) return app.main();
  WidgetsFlutterBinding.ensureInitialized();
  SemanticsBinding.instance.ensureSemantics(); // how the script finds things
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  Future<Uint8List> get(String file) async => (await http.get(Uri.base.resolve('/scan/$file'))).bodyBytes;
  final answers = (jsonDecode(utf8.decode(await get('found.json'))) as List).cast<Map<String, dynamic>>();
  final photos = [for (final a in answers) await get(a['file'])];
  runApp(MaterialApp(
    theme: AppTheme.theme,
    debugShowCheckedModeBanner: false,
    home: ScanScreen(photos: photos, queue: ScanQueue(reader: _Found(answers))),
  ));
}
