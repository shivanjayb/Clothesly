import 'dart:io' show File;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/photo_analysis.dart' show PhotoProblem;

/// Asks for the camera or the photo library and returns the photo, or null when
/// the person changes their mind. [message] is the advice above the choices.
///
/// Throws `PhotoProblem` when neither opens; [otherwise] ends its sentence with
/// what to do instead, like ", or choose yourself below".
Future<Uint8List?> pickPhoto(
  BuildContext context, {
  required String message,
  String otherwise = '',
  CameraDevice camera = CameraDevice.rear,
}) async {
  final source = await showCupertinoModalPopup<ImageSource>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      message: Text(message),
      actions: [
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, ImageSource.camera),
          child: const Text('Take a photo'),
        ),
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
          child: const Text('Choose from your photos'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
  if (source == null) return null;

  final fromCamera = source == ImageSource.camera;
  XFile? file;
  try {
    file = await ImagePicker().pickImage(source: source, requestFullMetadata: false, preferredCameraDevice: camera);
    return await file?.readAsBytes();
  } on PlatformException catch (e) {
    throw PhotoProblem(e.code.contains('denied')
        ? 'Clothesly can’t use your ${fromCamera ? 'camera' : 'photos'}. Allow it in Settings$otherwise.'
        : 'Your ${fromCamera ? 'camera' : 'photo library'} didn’t open. Try again$otherwise.');
  } finally {
    // The picker leaves a copy in the app's cache. The photo itself, if it
    // came from the library, stays where it was.
    if (file != null && !kIsWeb) File(file.path).delete().ignore();
  }
}
