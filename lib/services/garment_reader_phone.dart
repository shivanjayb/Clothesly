import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'garment_reader.dart';
import 'garment_reader_find.dart';
import 'photo_analysis.dart' show PhotoProblem, PixelPhoto;

/// Reads clothes with the models that come with the Android app
/// (`GarmentModels.kt`). Nothing leaves the phone.
class PhoneGarmentReader implements GarmentReader {
  static const _channel = MethodChannel('clothesly/garments');
  Timer? _rest;

  @override
  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<List<FoundPiece>> read(Uint8List file) async {
    if (!supported) return const [];
    final photo = await PixelPhoto.decode(file);
    _rest?.cancel();
    try {
      return await compute(_find, (photo: photo, app: RootIsolateToken.instance!));
    } on PhotoProblem {
      rethrow;
    } catch (e) {
      throw PhotoProblem('Your phone couldn’t read this photo. Try again, or add the piece by hand.', cause: '$e');
    } finally {
      // The next photo often follows at once; after that the memory is freed.
      _rest?.cancel();
      _rest = Timer(const Duration(seconds: 20), () => _channel.invokeMethod<void>('rest').ignore());
    }
  }

  /// Away from the screen's own thread, so nothing stutters meanwhile.
  static Future<List<FoundPiece>> _find(({PixelPhoto photo, RootIsolateToken app}) job) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(job.app);
    return GarmentFinder(_run, job.photo).find();
  }

  static Future<Float32List> _run(String model, Float32List input) async =>
      (await _channel.invokeMethod<Float32List>('run', {'model': model, 'input': input}))!;
}
