import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/database_service.dart';
import '../widgets/controls.dart';
import '../widgets/photo_picker.dart';
import 'piece_screen.dart';
import 'scan_screen.dart';
import 'style_setup_screen.dart';

/// Android may close the app while its camera is open. The next time the app
/// opens, this goes back to what the photo was for. True when something was
/// saved from it, so the page underneath has to load again.
Future<bool> bringBackPhoto(BuildContext context) async {
  final lost = await lostPhotos();
  if (lost == null || !context.mounted) return false;
  switch (lost.use) {
    case PhotoUse.scan:
      final messenger = ScaffoldMessenger.of(context);
      final added = await openScan(context, photos: lost.photos);
      if (added > 0) toast(messenger, addedMessage(added));
      return added > 0;
    case PhotoUse.piece:
      Map<String, dynamic>? item;
      if (lost.piece case final id?) {
        List<Map<String, dynamic>>? all;
        while (true) {
          all = await DatabaseService().getClothes().then<List<Map<String, dynamic>>?>((all) => all).onError((_, _) => null);
          if (all != null) break;
          // As a new piece, it would be in the wardrobe twice.
          if (!context.mounted) return false;
          final again = await showAppAlert<bool>(
            context,
            title: 'Your wardrobe didn’t load',
            message: 'Your new photo is for a piece in it. Check your connection, then try again.',
            actions: const [AlertAction('Try again', true)],
          );
          if (again != true) return false;
        }
        item = all.where((p) => p['id'] == id).firstOrNull;
      }
      if (!context.mounted) return false;
      final messenger = ScaffoldMessenger.of(context);
      final saved = await showPieceSheet(context, item: item, photo: lost.photos.first) == true;
      if (saved) toast(messenger, item == null ? 'Added to your wardrobe' : 'Changes saved');
      return saved;
    case PhotoUse.face || PhotoUse.body:
      final profile = await DatabaseService().getProfile().onError((_, _) => null);
      if (!context.mounted) return false;
      return await Navigator.of(context).push<bool>(CupertinoPageRoute(
            builder: (_) => StyleSetupScreen(initial: styleToStart(profile), lost: (use: lost.use, photo: lost.photos.first)),
          )) ??
          false;
  }
}

String addedMessage(int n) => n == 1 ? 'Added 1 piece' : 'Added $n pieces';
