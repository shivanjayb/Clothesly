import 'dart:io' show File;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/database_service.dart';
import '../services/photo_analysis.dart';
import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import '../widgets/foggy_window.dart';
import '../widgets/motion.dart';
import '../widgets/style_card.dart';
import '../widgets/ui.dart';

/// Reads a face photo and a body photo on the phone and turns them into colours
/// and fits. Everything it reads can be changed, and photos are optional.
///
/// [onDone] runs after saving or skipping; without it the screen closes and
/// resolves to true when something was saved.
class StyleSetupScreen extends StatefulWidget {
  final StyleProfile? initial;
  final void Function(BuildContext context)? onDone;
  const StyleSetupScreen({super.key, this.initial, this.onDone});

  @override
  State<StyleSetupScreen> createState() => _StyleSetupScreenState();
}

enum _Part { face, body }

class _StyleSetupScreenState extends State<StyleSetupScreen> {
  late Wears? _wears = widget.initial?.wears;
  late FaceShape? _face = widget.initial?.face;
  late SkinDepth? _depth = widget.initial?.depth;
  late Undertone? _undertone = widget.initial?.undertone;
  late BodyShape? _body = widget.initial?.body;

  late bool _byHand = !PhotoAnalysis.supported;
  _Part? _reading;
  final _problems = <_Part, String>{};
  bool _saving = false;
  String? _formError;

  bool get _knowsAny => _face != null || _depth != null || _undertone != null || _body != null;
  StyleProfile get _style =>
      StyleProfile(face: _face, depth: _depth, undertone: _undertone, body: _body, wears: _wears ?? Wears.both);

  Future<void> _photo(_Part part) async {
    final source = await showCupertinoModalPopup<ImageSource>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        message: Text(part == _Part.face
            ? 'Face the camera in daylight, without glasses or a filter.'
            : 'Stand back in fitted clothes, arms slightly away from your body.'),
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
    if (source == null || !mounted) return;

    XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: source,
        requestFullMetadata: false,
        preferredCameraDevice: part == _Part.face ? CameraDevice.front : CameraDevice.rear,
      );
      if (file == null || !mounted) return;
      setState(() {
        _reading = part;
        _problems.remove(part);
      });
      final bytes = await file.readAsBytes();
      if (part == _Part.face) {
        final read = await PhotoAnalysis().face(bytes);
        _face = read.shape;
        _depth = read.depth;
        _undertone = read.undertone;
      } else {
        _body = await PhotoAnalysis().body(bytes);
      }
      HapticFeedback.mediumImpact();
    } on PhotoProblem catch (e) {
      _problems[part] = e.message;
    } on PlatformException catch (e) {
      _problems[part] = e.code.contains('denied')
          ? 'Clothesly can’t use your ${source == ImageSource.camera ? 'camera' : 'photos'}. Allow it in Settings, or choose yourself below.'
          : 'Your ${source == ImageSource.camera ? 'camera' : 'photo library'} didn’t open. Try again, or choose yourself below.';
    } catch (_) {
      _problems[part] = 'That photo couldn’t be read. Try another one, or choose yourself below.';
    } finally {
      // The picker leaves a copy in the app's cache. The photo itself, if it
      // came from the library, stays where it was.
      if (file != null && !kIsWeb) File(file.path).delete().ignore();
      if (mounted) setState(() => _reading = null);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await DatabaseService().saveStyle(_style);
      if (mounted) _finish(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = "Couldn't save your style. Check your connection and try again.";
      });
    }
  }

  void _finish(bool saved) {
    final done = widget.onDone;
    done == null ? Navigator.of(context).pop(saved) : done(context);
  }

  @override
  Widget build(BuildContext context) {
    final photos = PhotoAnalysis.supported;
    final first = widget.onDone != null;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars,
        child: FoggyWindow(
          child: ContentWidth(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                MediaQuery.paddingOf(context).top + Space.md,
                Space.gutter,
                MediaQuery.paddingOf(context).bottom + Space.xxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (first)
                    const SizedBox(height: Space.xxxl)
                  else
                    IconCircleButton(
                      icon: CupertinoIcons.chevron_back,
                      semanticLabel: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  const SizedBox(height: Space.lg),
                  Semantics(
                    header: true,
                    child: RevealWords('Find the colors and fits that suit you.', style: AppText.display()),
                  ),
                  const SizedBox(height: Space.md),
                  Text(
                    photos
                        ? 'Two photos are enough. They’re read on this phone, never uploaded, and not kept.'
                        : 'Pick what describes you. On an iPhone or Android phone, a photo can do this for you.',
                    style: AppText.body(color: AppColors.inkSecondary),
                  ),
                  const SizedBox(height: Space.xxl),
                  _choices('What do you like to wear?', Wears.values, _wears, (w) => w.label, (w) => _wears = w),
                  const SizedBox(height: Space.xxl),
                  if (photos) ...[
                    _photoCard(
                      _Part.face,
                      icon: CupertinoIcons.smiley,
                      title: 'Your face',
                      hint: 'For your colors and necklines',
                      found: _face == null && _depth == null
                          ? null
                          : [
                              if (_face != null) '${_face!.label} face',
                              if (_depth != null) '${_depth!.label.toLowerCase()} skin',
                              if (_undertone != null) '${_undertone!.label.toLowerCase()} undertone',
                            ].join(', '),
                    ),
                    const SizedBox(height: Space.md),
                    _photoCard(
                      _Part.body,
                      icon: CupertinoIcons.person_fill,
                      title: 'Your body',
                      hint: 'For the fits that suit your shape',
                      found: _body == null ? null : '${_body!.label}: ${_body!.description.toLowerCase()}',
                    ),
                    const SizedBox(height: Space.sm),
                    if (!_byHand)
                      Center(
                        child: Pressable(
                          onTap: () => setState(() => _byHand = true),
                          child: Padding(
                            padding: const EdgeInsets.all(Space.md),
                            child: Text(_knowsAny ? 'Not quite right? Change it' : 'Choose yourself instead',
                                style: AppText.callout(weight: FontWeight.w600)),
                          ),
                        ),
                      ),
                  ],
                  if (_byHand) ...[
                    const SizedBox(height: Space.lg),
                    _choices('Face shape', FaceShape.values, _face, (v) => v.label, (v) => _face = v),
                    const SizedBox(height: Space.xl),
                    _choices('Skin', SkinDepth.values, _depth, (v) => v.label, (v) => _depth = v),
                    const SizedBox(height: Space.xl),
                    _choices('Undertone', Undertone.values, _undertone, (v) => v.label, (v) => _undertone = v,
                        help: 'Look at the veins on your wrist: blue is cool, green is warm, a mix is neutral.'),
                    const SizedBox(height: Space.xl),
                    _choices('Body shape', BodyShape.values, _body, (v) => v.label, (v) => _body = v,
                        help: _body == null ? null : '${_body!.description}.'),
                  ],
                  if (_style.knowsColour || _body != null || _face != null) ...[
                    const SizedBox(height: Space.xxl),
                    Reveal(child: SizedBox(width: double.infinity, child: StyleCard(_style))),
                    const SizedBox(height: Space.md),
                    Text('These are estimates. Light and clothes can shift them, so trust your eye.', style: AppText.footnote()),
                  ],
                  if (_formError != null) ...[
                    const SizedBox(height: Space.lg),
                    FormMessage(_formError!),
                  ],
                  const SizedBox(height: Space.xxl),
                  AppButton(
                    label: 'Save my style',
                    loading: _saving,
                    onPressed: _wears == null && !_knowsAny || _reading != null ? null : _save,
                  ),
                  if (first)
                    Center(
                      child: Pressable(
                        onTap: () => _finish(false),
                        child: Padding(
                          padding: const EdgeInsets.all(Space.lg),
                          child: Text('Skip for now', style: AppText.callout(weight: FontWeight.w600)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _photoCard(_Part part, {required IconData icon, required String title, required String hint, String? found}) {
    final reading = _reading == part;
    final problem = _problems[part];
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.headline()),
                    const SizedBox(height: Space.xxs),
                    Semantics(
                      liveRegion: true,
                      child: Text(reading ? 'Reading your photo…' : (found ?? hint), style: AppText.subhead()),
                    ),
                  ],
                ),
              ),
              if (found != null && !reading)
                const Icon(CupertinoIcons.checkmark_alt, size: 20, color: AppColors.success, semanticLabel: 'Done'),
            ],
          ),
          if (problem != null && !reading) ...[
            const SizedBox(height: Space.md),
            FieldError(problem),
          ],
          const SizedBox(height: Space.lg),
          AppButton(
            label: found == null ? 'Add a photo' : 'Use another photo',
            icon: CupertinoIcons.camera_fill,
            variant: found == null ? ButtonVariant.tinted : ButtonVariant.secondary,
            loading: reading,
            onPressed: _reading == null || reading ? () => _photo(part) : null,
          ),
        ],
      ),
    );
  }

  Widget _choices<T>(String label, List<T> options, T? value, String Function(T) name, void Function(T) set,
          {String? help}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Text(label, style: AppText.headline())),
          const SizedBox(height: Space.md),
          Semantics(
            label: label,
            container: true,
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final o in options)
                  ChoicePill(label: name(o), selected: o == value, onTap: () => setState(() => set(o))),
              ],
            ),
          ),
          if (help != null) ...[
            const SizedBox(height: Space.sm),
            Text(help, style: AppText.footnote()),
          ],
        ],
      );
}
