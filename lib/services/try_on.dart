import 'dart:typed_data';

/// Photo try-on isn't available yet. Nothing may call a [TryOn] while this is
/// false, and turning it on needs the privacy policy to say where photos go.
const bool kTryOnActive = false;

/// A service that shows someone wearing an outfit, in a photo of their own.
abstract interface class TryOn {
  /// [person] is a photo they chose for this; [pieces] are clothes rows, top to
  /// bottom. Returns a new picture and keeps neither.
  Future<Uint8List> wear({required Uint8List person, required List<Map<String, dynamic>> pieces});
}
