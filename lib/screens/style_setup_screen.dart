import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show CameraDevice;

import '../services/body_model.dart';
import '../services/database_service.dart';
import '../services/photo_analysis.dart';
import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import '../widgets/body_figures.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/photo_picker.dart';
import '../widgets/showroom.dart';
import '../widgets/style_card.dart';
import '../widgets/ui.dart';

/// The style in a `profiles` row, or else only the cuts that go with the gender.
StyleProfile? styleToStart(Map<String, dynamic>? profile) {
  final wears = AboutYou.fromRow(profile).gender?.wears;
  return StyleProfile.fromRow(profile) ?? (wears == null ? null : StyleProfile(wears: wears));
}

/// Reads a face photo and a body photo on the phone and turns them into colours
/// and fits. Everything it reads can be changed, and photos are optional.
///
/// [onDone] runs after saving or skipping; without it the screen closes and
/// resolves to true when something was saved. [step] shows it as part of the
/// sign-up questions: which page this is, and of how many.
class StyleSetupScreen extends StatefulWidget {
  final StyleProfile? initial;
  final void Function(BuildContext context)? onDone;
  final (int, int)? step;

  /// A photo taken before Android closed the app, to go on with.
  final ({PhotoUse use, Uint8List photo})? lost;
  const StyleSetupScreen({super.key, this.initial, this.onDone, this.step, this.lost});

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
  Color? _skin; // these two only from a photo, for the 3D model
  Proportions? _measured;

  late bool _byHand = !PhotoAnalysis.supported;
  _Part? _reading;
  final _problems = <_Part, String>{};
  final _photographed = <_Part>{}; // now, rather than answered or read before
  bool _saving = false;
  String? _formError;

  bool get _knowsAny => _face != null || _depth != null || _undertone != null || _body != null;
  StyleProfile get _style =>
      StyleProfile(face: _face, depth: _depth, undertone: _undertone, body: _body, wears: _wears ?? Wears.both);

  @override
  void initState() {
    super.initState();
    if (widget.lost case final lost?) _read(lost.use == PhotoUse.face ? _Part.face : _Part.body, () async => lost.photo);
  }

  void _pickDepth(SkinDepth v) {
    _depth = v;
    _skin = null;
  }

  void _pickUndertone(Undertone v) {
    _undertone = v;
    _skin = null;
  }

  Future<void> _photo(_Part part) => _read(
      part,
      () => pickPhoto(
        context,
        message: part == _Part.face
            ? 'Face the camera in daylight, without glasses or a filter.'
            : 'Stand back in fitted clothes, arms slightly away from your body.',
        otherwise: ', or choose yourself below',
        camera: part == _Part.face ? CameraDevice.front : CameraDevice.rear,
        use: part == _Part.face ? PhotoUse.face : PhotoUse.body,
      ));

  Future<void> _read(_Part part, Future<Uint8List?> Function() photo) async {
    try {
      final bytes = await photo();
      if (bytes == null || !mounted) return;
      setState(() {
        _reading = part;
        _problems.remove(part);
      });
      if (part == _Part.face) {
        final read = await PhotoAnalysis().face(bytes);
        _face = read.shape;
        _depth = read.depth;
        _undertone = read.undertone;
        _skin = read.tone;
      } else {
        final read = await PhotoAnalysis().body(bytes);
        _body = read.shape;
        _measured = read.proportions;
      }
      _photographed.add(part);
      HapticFeedback.mediumImpact();
    } on PhotoProblem catch (e) {
      _problems[part] = e.message;
    } catch (_) {
      _problems[part] = 'That photo couldn’t be read. Try another one, or choose yourself below.';
    } finally {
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
      final db = DatabaseService();
      await db.saveStyle(_style);
      if (_skin != null || _measured != null) {
        await db.saveModel({
          if (_skin != null) 'skin': BodyModel.hex(_skin!),
          if (_measured case final m?) ...{
            for (final (k, v) in [('shoulders', m.shoulders), ('waist', m.waist), ('hips', m.hips)]) k: double.parse(v.toStringAsFixed(3)),
          },
        });
      }
      if (!mounted) return;
      setState(() => _saving = false); // they can come back from the next question
      _finish(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = "Couldn't save your style. Please try again.";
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
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars,
        child: Showroom(
          child: SafeArea(
            bottom: false,
            child: ContentWidth(
              child: Column(
                children: [
                  if (Navigator.of(context).canPop() || widget.step != null)
                    StepBar(
                      step: widget.step,
                      onBack: Navigator.of(context).canPop() ? () => Navigator.of(context).maybePop() : null,
                      onSkip: widget.step == null || _saving ? null : () => _finish(false),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                          Space.gutter, Space.xxl, Space.gutter, MediaQuery.paddingOf(context).bottom + Space.xxl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Heading(
                            'Find the colors and fits that suit you',
                            eyebrow: 'Your style',
                            text: photos
                                ? 'Two photos are enough. They’re read on this phone, never uploaded, and not kept.'
                                : 'Pick what describes you. On an iPhone or Android phone, a photo can do this for you.',
                            style: large ? AppText.title2() : AppText.display(),
                          ),
                          const SizedBox(height: Space.xxxl),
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
                            const SizedBox(height: Space.lg),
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
                                child: TextLink(
                                  _knowsAny ? 'Not quite right? Change it' : 'Choose yourself instead',
                                  onTap: () => setState(() => _byHand = true),
                                ),
                              ),
                            const SizedBox(height: Space.xl),
                          ],
                          _choices('What do you like to wear?', Wears.values, _wears, (w) => w.label, (w) => _wears = w),
                          if (_byHand) ...[
                            const SizedBox(height: Space.xxxl),
                            _choices('Face shape', FaceShape.values, _face, (v) => v.label, (v) => _face = v),
                            const SizedBox(height: Space.xxl),
                            _choices('Skin', SkinDepth.values, _depth, (v) => v.label, _pickDepth),
                            const SizedBox(height: Space.xxl),
                            _choices('Undertone', Undertone.values, _undertone, (v) => v.label, _pickUndertone,
                                help: 'Look at the veins on your wrist: blue is cool, green is warm, a mix is neutral.'),
                            const SizedBox(height: Space.xxl),
                            _label('Body shape'),
                            BodyShapePicker(
                              value: _body,
                              onChanged: (v) => setState(() {
                                _body = v;
                                _measured = null;
                              }),
                            ),
                          ],
                          if (_style.knowsColour || _body != null || _face != null) ...[
                            const SizedBox(height: Space.xxxl),
                            Reveal(child: StyleCard(_style)),
                            const SizedBox(height: Space.md),
                            Text('These are estimates. Light and clothes can shift them, so trust your eye.',
                                style: AppText.footnote()),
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
                          if (first && widget.step == null)
                            Center(child: TextLink('Skip for now', onTap: () => _finish(false))),
                        ],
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
            label: _photographed.contains(part) ? 'Use another photo' : 'Add a photo',
            icon: MediaQuery.textScalerOf(context).scale(10) > 14 ? null : CupertinoIcons.camera_fill,
            variant: ButtonVariant.tinted,
            loading: reading,
            onPressed: _reading == null || reading ? () => _photo(part) : null,
          ),
        ],
      ),
    );
  }

  Widget _label(String s) => ExcludeSemantics(
        child: Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Text(s, style: AppText.title3())),
      );

  Widget _choices<T>(String label, List<T> options, T? value, String Function(T) name, void Function(T) set,
          {String? help}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          Semantics(
            label: label,
            container: true,
            explicitChildNodes: true,
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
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

/// The top of a sign-up page: back, how far along it is, and skip. Without
/// [step] only the back button shows.
class StepBar extends StatelessWidget {
  final (int, int)? step;
  final VoidCallback? onBack, onSkip;
  const StepBar({super.key, this.step, this.onBack, this.onSkip});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(onBack == null ? Space.gutter : Space.gutter - 2, Space.md, Space.sm, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (onBack != null) ...[
                IconCircleButton(icon: CupertinoIcons.chevron_back, semanticLabel: 'Back', onPressed: onBack),
                const SizedBox(width: Space.lg),
              ],
              if (step case (final now, final total))
                Expanded(
                  child: Semantics(
                    label: 'Step $now of $total',
                    child: Row(
                      children: [
                        for (var i = 1; i <= total; i++)
                          Expanded(
                            child: AnimatedContainer(
                              duration: Motion.of(context, Motion.base),
                              curve: Motion.out,
                              height: 4,
                              margin: EdgeInsets.only(right: i == total ? 0 : Space.xs),
                              decoration: BoxDecoration(
                                color: i <= now ? AppColors.glow : AppColors.inkTertiary.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(width: Space.xs),
              if (onSkip != null) TextLink('Skip', onTap: onSkip!) else const SizedBox(width: Space.sm),
            ],
          ),
        ),
      );
}
