import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/body_model.dart';
import '../services/database_service.dart';
import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import '../widgets/body_figures.dart';
import '../widgets/controls.dart';
import '../widgets/garment3d.dart';
import '../widgets/motion.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'style_setup_screen.dart' show StepBar;

/// The 3D model clothes are shown on: who it looks like, its shape, skin and
/// hair, changing in front of you. Works without an account.
///
/// [items] is what it wears when dressed, such as today's outfit. [onDone] and
/// [step] make it the last of the sign-up questions, as in `StyleSetupScreen`.
class YourModelScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? items;
  final void Function(BuildContext context)? onDone;
  final (int, int)? step;
  const YourModelScreen({super.key, this.items, this.onDone, this.step});

  @override
  State<YourModelScreen> createState() => _YourModelScreenState();
}

class _YourModelScreenState extends State<YourModelScreen> with SingleTickerProviderStateMixin {
  late final _turn = TurnController(this);
  Map<String, dynamic>? _profile;
  bool _loading = true, _failed = false, _saving = false, _dressed = false;
  String? _error;

  // What was changed here; null keeps what the profile says.
  Figure? _figure;
  (BodyShape?,)? _shape;
  double? _size;
  Color? _skin, _hairColor;
  Hair? _hair;

  bool get _changed =>
      _figure != null || _shape != null || _size != null || _skin != null || _hair != null || _hairColor != null;

  BodyModel get _saved => BodyModel.fromRow(_profile);
  BodyModel get _model {
    final s = _saved;
    return BodyModel(
      figure: _figure ?? s.figure,
      shape: _shape == null ? s.shape : _shape!.$1,
      measured: _shape == null ? s.measured : null,
      size: _size ?? s.size,
      skin: _skin ?? s.skin,
      hair: _hair ?? s.hair,
      hairColor: _hairColor ?? s.hairColor,
    );
  }

  /// Something plain to try the shape with when there is no outfit.
  static const _plain = [
    {'id': 'p1', 'name': 'White tee', 'category': 'T-shirt - Casual'},
    {'id': 'p2', 'name': 'Navy trousers', 'category': 'Pants - Casual'},
    {'id': 'p3', 'name': 'White sneakers', 'category': 'Shoes - Casual'},
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn.still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await DatabaseService().getProfile();
      if (mounted) setState(() {
          _profile = profile;
          _loading = _failed = false;
        });
    } catch (_) {
      if (mounted) setState(() {
          _loading = false;
          _failed = true;
        });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_changed) return _finish(false);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final db = DatabaseService(), before = StyleProfile.fromRow(_profile);
      final tone = _skin == null ? null : _wordsFor(_skin!);
      // Clothes that only went by the old model go by the new one.
      final about = AboutYou.fromRow(_profile), next = AboutYou(gender: about.gender, figure: _figure ?? about.figure).wears;
      final wears = before == null || before.wears == about.wears ? next : before.wears;
      if (_shape != null || tone != null || before != null && wears != before.wears) {
        await db.saveStyle(StyleProfile(
          face: before?.face,
          depth: tone?.$1 ?? before?.depth,
          undertone: tone?.$2 ?? before?.undertone,
          body: _shape == null ? before?.body : _shape!.$1,
          wears: wears,
        ));
      }
      await db.saveModel({
        'figure': ?_figure?.name,
        if (_size != null) 'size': double.parse(_size!.toStringAsFixed(2)),
        if (_skin != null) 'skin': BodyModel.hex(_skin!),
        if (_shape != null) ...{'shoulders': null, 'waist': null, 'hips': null}, // the shape's own, as shown
        'hair': ?_hair?.name,
        if (_hairColor != null) 'hair_color': BodyModel.hex(_hairColor!),
      });
      HapticFeedback.mediumImpact();
      if (mounted) _finish(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "Couldn't save your model. Please try again.";
        });
      }
    }
  }

  void _finish(bool saved) {
    final done = widget.onDone;
    done == null ? Navigator.of(context).pop(saved) : done(context);
  }

  static (SkinDepth, Undertone)? _wordsFor(Color skin) {
    for (final (d, row) in BodyModel.skinTones.indexed) {
      final u = row.indexOf(skin);
      if (u >= 0) return (SkinDepth.values[d], Undertone.values[u]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final back = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars,
        child: Showroom(
          child: ContentWidth(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _body(context),
                if (back || widget.step != null)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top,
                    left: 0,
                    right: 0,
                    child: StepBar(
                      step: widget.step,
                      onBack: back ? () => Navigator.of(context).maybePop() : null,
                      onSkip: widget.step == null || _saving ? null : () => _finish(false),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: SkeletonBox(width: 160, height: 360));
    if (_failed) {
      return Center(
        child: ErrorState(
          title: 'Your model isn’t here yet',
          message: "Couldn't load it. Check your connection.",
          onRetry: () {
            setState(() => _loading = true);
            _load();
          },
        ),
      );
    }
    final model = _model, large = MediaQuery.textScalerOf(context).scale(10) > 14;
    // The wall runs on behind the bar at the top.
    final bar = MediaQuery.paddingOf(context).top + Space.md + 48;
    final tones = [
      // One read from a photo, unless it is one of the swatches.
      if (_saved.skin case final own? when _wordsFor(own) == null) (own, 'From your photo'),
      for (final (d, row) in BodyModel.skinTones.indexed)
        for (final (u, c) in row.indexed)
          (c, '${SkinDepth.values[d].label}, ${Undertone.values[u].label.toLowerCase()}'),
    ];
    // A phone on its side is too short for one above the other.
    final screen = MediaQuery.sizeOf(context), beside = screen.width > screen.height && screen.height < 500;
    return Flex(
      direction: beside ? Axis.horizontal : Axis.vertical,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The model stays in sight while the choices beside or below it scroll.
        if (beside)
          Expanded(flex: 2, child: SafeArea(top: false, bottom: false, right: false, child: _view(model, bar - Space.lg)))
        else
          RoomStage(
            height: bar + (screen.height * (large ? .34 : .44)).clamp(210.0, 460.0),
            child: _view(model, bar),
          ),
        Expanded(
          flex: 3,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              Space.gutter,
              beside ? bar : Space.xl,
              Space.gutter + (beside ? MediaQuery.paddingOf(context).right : 0),
              MediaQuery.paddingOf(context).bottom + Space.xxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Heading(
                  'Make it look like you',
                  eyebrow: 'Your model',
                  text: 'Your outfits are shown on it. It shows colors and layers, not the exact fit.',
                  style: large ? AppText.title2() : AppText.title1(),
                ),
                const SizedBox(height: Space.xxl),
                _part(
                  'Model',
                  AppSegmented<Figure>(
                    segments: {for (final f in Figure.values) f: f.label},
                    value: model.figure,
                    onChanged: (f) => setState(() => _figure = f),
                  ),
                ),
                _part('Body shape', BodyShapePicker(value: model.shape, onChanged: (v) => setState(() => _shape = (v,)))),
                _part(
                  'Build',
                  SurfaceCard(
                    child: Column(
                      children: [
                        AppSlider(
                          semanticLabel: 'Build, from slim to broad',
                          value: (model.size + 1) / 2.5,
                          onChanged: (v) => setState(() => _size = v * 2.5 - 1),
                        ),
                        const SizedBox(height: Space.sm),
                        ExcludeSemantics(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [Text('Slim', style: AppText.caption()), Text('Broad', style: AppText.caption())],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _part('Skin', _swatches(tones, model.skin, (c) => _skin = c)),
                if (model.figure.hair.length > 1)
                  _part(
                    'Hair',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.sm,
                          children: [
                            for (final h in model.figure.hair)
                              ChoicePill(label: h.label, selected: h == model.wornHair, onTap: () => setState(() => _hair = h)),
                          ],
                        ),
                        if (model.wornHair != Hair.none) ...[
                          const SizedBox(height: Space.md),
                          _swatches(BodyModel.hairColors, model.hairColor, (c) => _hairColor = c),
                        ],
                      ],
                    ),
                  ),
                if (_error != null) ...[FormMessage(_error!), const SizedBox(height: Space.lg)],
                AppButton(
                  label: widget.step != null && !_changed ? 'Looks good' : 'Save my model',
                  loading: _saving,
                  onPressed: widget.step == null && !_changed ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _view(BodyModel model, double bar) => Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            top: bar,
            bottom: Space.xl,
            child: Semantics(
              label: 'Your model: ${model.figure.label.toLowerCase()}'
                  '${model.shape == null ? '' : ', ${model.shape!.label.toLowerCase()} shape'}',
              image: true,
              value: 'Facing you',
              increasedValue: 'Turned right',
              decreasedValue: 'Turned left',
              onIncrease: () => _turn.turnTo(_turn.value + 1.5708),
              onDecrease: () => _turn.turnTo(_turn.value - 1.5708),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onHorizontalDragUpdate: (d) => _turn.drag(d.delta.dx),
                onHorizontalDragEnd: (d) => _turn.fling(d.primaryVelocity ?? 0),
                child: Reveal(
                  child: DressedModel(items: _dressed ? widget.items ?? _plain : const [], who: model, turn: _turn),
                ),
              ),
            ),
          ),
          Positioned(
            right: Space.gutter,
            bottom: Space.lg,
            child: HintPill(
              _dressed ? 'Hide outfit' : 'Show outfit',
              onTap: () => setState(() => _dressed = !_dressed),
            ),
          ),
        ],
      );

  Widget _part(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: Space.xxl),
        child: Semantics(
          label: title,
          container: true,
          explicitChildNodes: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: Text(title, style: AppText.title3()),
                ),
              ),
              child,
            ],
          ),
        ),
      );

  Widget _swatches(List<(Color, String)> colors, Color? value, void Function(Color) set) => Wrap(
        children: [
          for (final (color, name) in colors)
            Pressable(
              onTap: () => setState(() => set(color)),
              selected: color == value,
              semanticLabel: name,
              focusRadius: BorderRadius.circular(Radii.pill),
              child: SizedBox.square(
                dimension: 52,
                child: Center(
                  child: AnimatedContainer(
                    duration: Motion.of(context, Motion.quick),
                    curve: Motion.out,
                    width: 44,
                    height: 44,
                    padding: EdgeInsets.all(color == value ? 4 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: color == value ? AppColors.ink : AppColors.canvas, width: 2),
                    ),
                    child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
                  ),
                ),
              ),
            ),
        ],
      );
}
