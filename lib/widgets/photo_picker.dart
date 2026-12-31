import 'dart:io' show File, Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/local_store.dart';
import '../services/photo_analysis.dart' show PhotoProblem;
import 'controls.dart';

/// What a photo was going to be used for. Android may close the app while the
/// camera is open; the photo then waits for [lostPhotos] the next time it opens.
enum PhotoUse { scan, piece, face, body }

const _use = 'photo_use';
bool get _canLose => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Notes what the photo is for while the camera or library covers the app.
Future<T> _noted<T>(PhotoUse? use, String? piece, Future<T> Function() open) async {
  if (!_canLose || use == null) return open();
  // Without the note a lost photo is only dropped, so it never stops the camera.
  await LocalStore.write(_use, {'use': use.name, 'piece': piece}).catchError((_) {});
  try {
    return await open();
  } finally {
    LocalStore.delete(_use).ignore();
  }
}

/// The photos taken just before Android closed the app, once. [piece] is the id
/// of the piece it was a new picture for.
Future<({PhotoUse use, String? piece, List<Uint8List> photos})?> lostPhotos() async {
  if (!_canLose) return null;
  try {
    final lost = await ImagePicker().retrieveLostData();
    final note = await LocalStore.read(_use);
    LocalStore.delete(_use).ignore(); // also when they had changed their mind
    if (lost.isEmpty) return null;
    final photos = await _taken(lost.files ?? [?lost.file]);
    final use = note is Map ? PhotoUse.values.asNameMap()[note['use']] : null;
    return use == null || photos.isEmpty ? null : (use: use, piece: (note as Map)['piece'] as String?, photos: photos);
  } catch (_) {
    return null;
  }
}

/// Reads what the picker left in the app's cache, then deletes those copies. A
/// photo that came from the library stays where it was.
Future<List<Uint8List>> _taken(List<XFile> files) async {
  final out = <Uint8List>[];
  for (final file in files) {
    try {
      out.add(await file.readAsBytes());
    } catch (_) {
      if (files.length == 1) rethrow;
    } finally {
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) File(file.path).delete().ignore();
    }
  }
  return out;
}

PhotoProblem _didNotOpen(PlatformException e, bool fromCamera, String otherwise) => PhotoProblem(e.code.contains('denied')
    ? 'Clothesly can’t use your ${fromCamera ? 'camera' : 'photos'}. Allow it in Settings$otherwise.'
    : 'Your ${fromCamera ? 'camera' : 'photo library'} didn’t open. Try again$otherwise.');

const _longest = 1600.0; // plenty to read clothes by, and quick to keep

/// Photos of clothes to read: one from the camera, or many from the library.
/// Empty when the person changes their mind. [missed] of several couldn't be
/// opened, such as one that is only in the cloud.
Future<({List<Uint8List> photos, int missed})> photosToScan({required bool camera}) => _noted(PhotoUse.scan, null, () async {
      try {
        final picker = ImagePicker();
        final files = camera
            ? [?await picker.pickImage(source: ImageSource.camera, maxWidth: _longest, maxHeight: _longest, imageQuality: 88, requestFullMetadata: false)]
            : await picker.pickMultiImage(maxWidth: _longest, maxHeight: _longest, imageQuality: 88, requestFullMetadata: false);
        final photos = await _taken(files);
        return (photos: photos, missed: files.length - photos.length);
      } on PlatformException catch (e) {
        throw _didNotOpen(e, camera, '');
      }
    });

/// Asks for the camera or the photo library and returns the photo, or null when
/// the person changes their mind. [message] is the advice above the choices.
///
/// Throws `PhotoProblem` when neither opens; [otherwise] ends its sentence with
/// what to do instead, like ", or choose yourself below". [use] and [piece] say
/// what to do with the photo if Android closes the app meanwhile.
Future<Uint8List?> pickPhoto(
  BuildContext context, {
  required String message,
  String otherwise = '',
  CameraDevice camera = CameraDevice.rear,
  PhotoUse? use,
  String? piece,
}) async {
  final source = await showAppAlert<ImageSource>(
    context,
    message: message,
    actions: const [
      AlertAction('Take a photo', ImageSource.camera),
      AlertAction('Choose from your photos', ImageSource.gallery),
    ],
  );
  if (source == null) return null;

  return _noted(use, piece, () async {
    try {
      final file = await ImagePicker().pickImage(source: source, requestFullMetadata: false, preferredCameraDevice: camera);
      return (await _taken([?file])).firstOrNull;
    } on PlatformException catch (e) {
      throw _didNotOpen(e, source == ImageSource.camera, otherwise);
    }
  });
}
