// Reads photos with the app's own code and the app's own models, away from a
// phone, and leaves the cut-outs to look at. See README.md beside this file.
//
//   python tool/garments/serve.py &
//   PHOTOS=folder OUT=folder flutter test tool/garments/read_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/garment_reader_find.dart';
import 'package:shivanjay/services/photo_analysis.dart';

void main() {
  test('reads a folder of photos', () async {
    HttpOverrides.global = null; // these are real answers, from this computer
    final env = Platform.environment;
    final client = HttpClient();
    var runs = 0;
    Future<Float32List> run(String model, Float32List input) async {
      runs++;
      final data = input.buffer.asUint8List(input.offsetInBytes, input.lengthInBytes);
      final request = await client.post('127.0.0.1', int.parse(env['PORT'] ?? '8765'), model);
      request.contentLength = data.length;
      request.add(data);
      final reply = await request.close();
      return (await consolidateHttpClientResponseBytes(reply)).buffer.asFloat32List();
    }

    final out = Directory(env['OUT']!)..createSync(recursive: true);
    final only = env['ONLY']?.split(',');
    final files = Directory(env['PHOTOS']!).listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));
    final results = <String, Object>{};
    for (final file in files) {
      final name = file.uri.pathSegments.last.split('.').first;
      if (only != null && !only.contains(name)) continue;
      runs = 0;
      final clock = Stopwatch()..start();
      final found = await GarmentFinder(run, await PixelPhoto.decode(await file.readAsBytes())).find();
      results[name] = {
        'runs': runs, 'ms': clock.elapsedMilliseconds,
        'found': [
          for (final (i, p) in found.indexed) {'name': p.name, 'type': p.type, 'kind': p.kind, 'colour': p.colour, 'maybe': p.maybe, 'sure': p.sure, 'file': '$name-$i.jpg'},
        ], //
      };
      for (final (i, p) in found.indexed) {
        File('${out.path}/$name-$i.jpg').writeAsBytesSync(p.photo);
      }
    }
    File('${out.path}/found.json').writeAsStringSync(jsonEncode(results));
    client.close();
  }, skip: Platform.environment['PHOTOS'] == null ? 'PHOTOS is not set' : false, timeout: Timeout.none);
}
