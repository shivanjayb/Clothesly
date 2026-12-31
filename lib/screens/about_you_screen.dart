import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../services/database_service.dart';
import '../services/photo_analysis.dart' show PhotoAnalysis;
import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import '../widgets/body_figures.dart';
import '../widgets/controls.dart';
import '../widgets/links.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'style_setup_screen.dart';
import 'your_model_screen.dart';

/// The questions, one to a page. Photos, colors and what someone likes to wear
/// come last, on [StyleSetupScreen].
enum AboutStep { name, gender, background, job, size, shape }

/// Listed so nobody has to type, never so anybody has to fit.
const backgrounds = [
  'South Asian', 'East Asian', 'Southeast Asian', 'Central Asian', 'Middle Eastern', 'North African', 'Black or African',
  'Caribbean', 'Hispanic or Latino', 'White or European', 'Indigenous American', 'Pacific Islander', 'Mixed', //
];

const _jobs = [
  'Student', 'Teacher', 'Nurse', 'Software developer', 'Designer', 'Engineer', 'Accountant', 'Lawyer', 'Chef',
  'Shop assistant', 'Builder', //
];

/// True until someone has answered something beyond the name they signed up with.
bool nothingAbout(AboutYou a) =>
    a.age == null &&
    a.gender == null &&
    a.ethnicity == null &&
    a.job == null &&
    a.heightCm == null &&
    a.weightKg == null;

String formatHeight(double cm, {required bool metric}) {
  if (metric) return '${cm.round()} cm';
  final inches = (cm / 2.54).round();
  return '${inches ~/ 12} ft ${inches % 12} in';
}

String formatWeight(double kg, {required bool metric}) =>
    metric ? '${kg.round()} kg' : '${(kg / _kgPerPound).round()} lb';

const _kgPerPound = 0.45359237;

/// Asks about someone a page at a time. Everything can be skipped and changed
/// later. With [only], it is a single page that saves and closes.
///
/// [profile] is the `profiles` row to start from. [onDone] runs at the end;
/// without it the screen closes and resolves to true when it reached the end.
class AboutYouScreen extends StatefulWidget {
  final Map<String, dynamic>? profile;
  final AboutStep? only;
  final void Function(BuildContext context)? onDone;
  const AboutYouScreen({super.key, this.profile, this.only, this.onDone});

  @override
  State<AboutYouScreen> createState() => _AboutYouScreenState();
}

class _AboutYouScreenState extends State<AboutYouScreen> {
  static const _total = 8; // AboutStep, then the photos, then the 3D model

  late AboutYou _saved = AboutYou.fromRow(widget.profile);
  late StyleProfile? _style = StyleProfile.fromRow(widget.profile);
  late AboutStep _step = widget.only ?? AboutStep.values.first;
  late bool _metric = widget.profile?['temp_unit'] != 'Fahrenheit';

  final _name = TextEditingController(), _age = TextEditingController();
  final _background = TextEditingController(), _job = TextEditingController();
  final _height = TextEditingController(), _inches = TextEditingController(), _weight = TextEditingController();
  final _focus = {for (final k in ['name', 'age', 'background', 'job', 'height', 'inches', 'weight']) k: FocusNode()};
  Gender? _gender;
  BodyShape? _shape;

  // What the size fields stand for while nobody has typed in them, so switching
  // units back and forth doesn't round it away.
  double? _cm, _kg;
  (String, String, String) _sizeShown = ('', '', '');

  final _errors = <String, String>{};
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    for (final s in AboutStep.values) {
      _reset(s);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _age, _background, _job, _height, _inches, _weight]) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Puts a page back to what is saved.
  void _reset(AboutStep step) {
    switch (step) {
      case AboutStep.name:
        _name.text = _saved.name ?? '';
        _age.text = _saved.age?.toString() ?? '';
      case AboutStep.gender:
        _gender = _saved.gender;
      case AboutStep.background:
        _background.text = _saved.ethnicity ?? '';
      case AboutStep.job:
        _job.text = _saved.job ?? '';
      case AboutStep.size:
        _cm = _saved.heightCm;
        _kg = _saved.weightKg;
        _showSize();
      case AboutStep.shape:
        _shape = _style?.body;
    }
  }

  // ─── Height and weight ─────────────────────────────────────────────────────

  (String, String, String) get _sizeTyped => (_height.text, _inches.text, _weight.text);

  void _showSize() {
    final (cm, kg) = (_cm, _kg);
    final inches = cm == null ? null : (cm / 2.54).round();
    _height.text = cm == null ? '' : (_metric ? '${cm.round()}' : '${inches! ~/ 12}');
    _inches.text = inches == null || _metric ? '' : '${inches % 12}';
    _weight.text = kg == null ? '' : '${(_metric ? kg : kg / _kgPerPound).round()}';
    _sizeShown = _sizeTyped;
  }

  /// Reads the fields into [_cm] and [_kg]; anything it can't use is an error.
  void _readSize() {
    final (h, i, w) = _sizeTyped;
    final (shownH, shownI, shownW) = _sizeShown;
    if (h != shownH || i != shownI) {
      if (h.trim().isEmpty && i.trim().isEmpty) {
        _cm = null;
      } else if (_metric) {
        final cm = _number(h);
        _cm = cm;
        if (cm == null || cm < 90 || cm > 250) _errors['height'] = 'Enter a height between 90 and 250 cm.';
      } else {
        final feet = _number(h), inches = i.trim().isEmpty ? 0.0 : _number(i);
        final cm = feet == null || inches == null ? null : (feet * 12 + inches) * 2.54;
        _cm = cm;
        if (inches == null || inches < 0 || inches >= 12) {
          _errors['inches'] = 'Use 0 to 11 inches.';
        } else if (cm == null || cm < 90 || cm > 250) {
          _errors['height'] = 'Enter a height between 3 ft and 8 ft 2 in.';
        }
      }
    }
    if (w != shownW) {
      final typed = _number(w);
      final kg = typed == null ? null : typed * (_metric ? 1 : _kgPerPound);
      _kg = kg;
      if (w.trim().isNotEmpty && (kg == null || kg < 25 || kg > 350)) {
        _errors['weight'] = _metric ? 'Enter a weight between 25 and 350 kg.' : 'Enter a weight between 56 and 771 lb.';
      }
    }
  }

  void _setMetric(bool metric) {
    if (metric == _metric) return;
    setState(() {
      _errors.clear();
      _readSize();
      // Anything unreadable is left out rather than carried over wrongly.
      if (_errors.containsKey('height') || _errors.containsKey('inches')) _cm = null;
      if (_errors.containsKey('weight')) _kg = null;
      _errors.clear();
      _metric = metric;
      _showSize();
    });
  }

  static double? _number(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  // ─── Moving between pages ──────────────────────────────────────────────────

  bool _check() {
    _errors.clear();
    void tooLong(String key, TextEditingController c, int most) {
      if (c.text.trim().length > most) _errors[key] = 'Keep it under $most characters.';
    }

    switch (_step) {
      case AboutStep.name:
        tooLong('name', _name, 80);
        final typed = _age.text.trim();
        final age = int.tryParse(typed);
        if (typed.isNotEmpty && (age == null || age < 13 || age > 110)) {
          _errors['age'] = 'Enter an age between 13 and 110.';
        }
      case AboutStep.background:
        tooLong('background', _background, 60);
      case AboutStep.job:
        tooLong('job', _job, 80);
      case AboutStep.size:
        _readSize();
      case AboutStep.gender || AboutStep.shape:
    }
    if (_errors.isEmpty) return true;
    HapticFeedback.heavyImpact();
    _focus[_focus.keys.firstWhere(_errors.containsKey)]!.requestFocus();
    return false;
  }

  void _continue() {
    if (_saving) return;
    setState(() => _saveError = null);
    if (!_check()) return setState(() {});
    if (widget.only != null || _step == AboutStep.values.last) {
      _save();
    } else {
      _go(1);
    }
  }

  void _skip() {
    if (_saving) return;
    final gaveUp = _saveError != null; // saving failed and they'd rather move on
    setState(() {
      _errors.clear();
      _saveError = null;
      _reset(_step);
    });
    if (_step != AboutStep.values.last) return _go(1);
    gaveUp ? _toStyle() : _save();
  }

  void _back() {
    if (_saving) return;
    if (widget.only != null || _step == AboutStep.values.first) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {
        _errors.clear();
        _saveError = null;
      });
      _go(-1);
    }
  }

  void _go(int by) {
    FocusScope.of(context).unfocus();
    setState(() => _step = AboutStep.values[_step.index + by]);
    SemanticsService.sendAnnouncement(
        View.of(context), 'Step ${_step.index + 1} of $_total. ${_words(_step).$1}', TextDirection.ltr);
  }

  // ─── Saving ────────────────────────────────────────────────────────────────

  AboutYou get _answers {
    String? words(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return AboutYou(
      name: words(_name),
      age: int.tryParse(_age.text.trim()),
      gender: _gender,
      ethnicity: words(_background),
      job: words(_job),
      heightCm: _cm,
      weightKg: _kg,
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final answers = _answers;
    try {
      if (!mapEquals(answers.toRow(), _saved.toRow())) {
        await DatabaseService().saveAbout(answers);
        _saved = answers;
        _style = StyleProfile.fromRow(await DatabaseService().profileOnPhone()); // what it says to wear may follow the gender
      }
      if (_shape != _style?.body) {
        final style = StyleProfile(
          face: _style?.face,
          depth: _style?.depth,
          undertone: _style?.undertone,
          body: _shape,
          wears: _style?.wears ?? _gender?.wears ?? Wears.both,
        );
        await DatabaseService().saveStyle(style);
        _style = style;
      }
      if (!mounted) return;
      widget.only != null ? Navigator.of(context).pop(true) : _toStyle();
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = widget.only != null
            ? "Couldn't save. Please try again."
            : "Couldn't save your answers. Try again, or skip and add them later in Profile.");
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toStyle() async {
    final wears = _gender?.wears; // a starting point: the last page asks
    await Navigator.of(context).push(CupertinoPageRoute(
      builder: (_) => StyleSetupScreen(
        initial: _style ?? (wears == null ? null : StyleProfile(wears: wears)),
        step: (_total - 1, _total),
        onDone: (context) => Navigator.of(context).push(CupertinoPageRoute(
          builder: (_) => YourModelScreen(
            step: (_total, _total),
            onDone: widget.onDone ?? (context) => Navigator.of(context)..pop()..pop()..pop(true),
          ),
        )),
      ),
    ));
    // They came back: what the pages after this one saved must not be undone here.
    final now = StyleProfile.fromRow(await DatabaseService().profileOnPhone());
    if (!mounted) return;
    setState(() {
      _style = now;
      _shape = now?.body;
    });
  }

  // ─── Pages ─────────────────────────────────────────────────────────────────

  /// Each page's question, and in one line why it is asked.
  static (String, String) _words(AboutStep step) => switch (step) {
        AboutStep.name => ('Nice to meet you', 'Your name is for saying hello. Your age nudges the style, and how early to add a layer.'),
        AboutStep.gender => ('What’s your gender?', 'It decides which cuts to start from. You can change those in the last step.'),
        AboutStep.background => (
            'What’s your ethnicity?',
            'Used only to suggest traditional dress for weddings and festivals.',
          ),
        AboutStep.job => ('What do you do?', 'So your work outfits suit the place you work.'),
        AboutStep.size => ('How tall are you, and what do you weigh?', 'They help choose lengths and fits. Only you can see them.'),
        AboutStep.shape => (
            'Which shape is closest to yours?',
            PhotoAnalysis.supported
                ? 'It decides which cuts sit best on you. Not sure? A photo can tell in the next step.'
                : 'It decides which cuts sit best on you.',
          ),
      };

  @override
  Widget build(BuildContext context) {
    final alone = widget.only != null;
    final first = _step == AboutStep.values.first;
    final (title, why) = _words(_step);
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;

    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_saveError != null) ...[
          FormMessage(_saveError!),
          const SizedBox(height: Space.md),
        ],
        AppButton(label: alone ? 'Save' : 'Continue', loading: _saving, onPressed: _continue),
        if (first && widget.onDone != null)
          TextLink('Do this later', onTap: () => widget.onDone!(context)),
      ],
    );

    return PopScope(
      canPop: alone || first,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemBars,
          child: Showroom(
            child: SafeArea(
              child: ContentWidth(
                child: LayoutBuilder(builder: (context, box) {
                  final short = box.maxHeight < 420; // with a keyboard up, the button scrolls along
                  return Column(
                    children: [
                      StepBar(
                        step: alone ? null : (_step.index + 1, _total),
                        onBack: first && !Navigator.of(context).canPop() ? null : _back,
                        onSkip: alone ? null : _skip,
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: Motion.of(context, Motion.base),
                          switchInCurve: const Interval(0.35, 1, curve: Motion.out),
                          switchOutCurve: const Interval(0.6, 1, curve: Motion.out),
                          layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
                          child: SingleChildScrollView(
                            key: ValueKey(_step),
                            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xxl, Space.gutter, Space.xxl),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Heading(
                                  title,
                                  eyebrow: 'About you',
                                  text: why,
                                  style: large ? AppText.title2() : AppText.display(),
                                ),
                                const SizedBox(height: Space.xxxl),
                                _page(),
                                if (short) ...[const SizedBox(height: Space.xxl), actions],
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!short)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.lg),
                          child: actions,
                        ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page() => switch (_step) {
        AboutStep.name => Column(children: [
            _field('name', 'Name', _name, hint: 'First name is enough',
                capitalization: TextCapitalization.words, autofill: AutofillHints.name, next: 'age'),
            const SizedBox(height: Space.lg),
            _field('age', 'Age', _age, keyboard: TextInputType.number),
          ]),
        AboutStep.gender => Semantics(
            label: 'Gender',
            container: true,
            explicitChildNodes: true,
            child: Column(children: [
              for (final g in Gender.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: _BigChoice(g.label, selected: g == _gender, onTap: () => setState(() => _gender = g == _gender ? null : g)),
                ),
            ]),
          ),
        AboutStep.background => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _pills('Ethnicity', backgrounds, _background, 'background'),
            const SizedBox(height: Space.xxl),
            _field('background', 'Or type your own', _background,
                hint: 'Such as Punjabi or Yoruba',
                helper: 'The more exact, the closer the match.',
                capitalization: TextCapitalization.words),
          ]),
        AboutStep.job => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _field('job', 'Job', _job, hint: 'Such as architect', capitalization: TextCapitalization.sentences),
            const SizedBox(height: Space.xl),
            _pills('Suggestions', _jobs, _job, 'job'),
          ]),
        AboutStep.size => _size(),
        AboutStep.shape => BodyShapePicker(value: _shape, onChanged: (s) => setState(() => _shape = s)),
      };

  Widget _size() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: 'Units',
            container: true,
            explicitChildNodes: true,
            child: AppSegmented<bool>(
              segments: const {true: 'cm, kg', false: 'ft, lb'},
              value: _metric,
              onChanged: _setMetric,
            ),
          ),
          const SizedBox(height: Space.xxl),
          if (_metric)
            _field('height', 'Height (cm)', _height, keyboard: _decimal, next: 'weight')
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _field('height', 'Height (feet)', _height, keyboard: _decimal, next: 'inches')),
                const SizedBox(width: Space.md),
                Expanded(child: _field('inches', 'Inches', _inches, keyboard: _decimal, next: 'weight')),
              ],
            ),
          const SizedBox(height: Space.lg),
          _field('weight', _metric ? 'Weight (kg)' : 'Weight (lb)', _weight, keyboard: _decimal),
        ],
      );

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  Widget _field(
    String key,
    String label,
    TextEditingController controller, {
    String? hint,
    String? helper,
    TextInputType? keyboard,
    TextCapitalization capitalization = TextCapitalization.none,
    String? autofill,
    String? next,
  }) =>
      AppTextField(
        key: ValueKey(label),
        label: label,
        controller: controller,
        focusNode: _focus[key],
        hint: hint,
        helper: helper,
        keyboardType: keyboard,
        capitalization: capitalization,
        autofillHints: autofill == null ? null : [autofill],
        textInputAction: next == null ? TextInputAction.done : TextInputAction.next,
        error: _errors[key],
        onChanged: (_) => setState(() => _errors.remove(key)),
        onSubmitted: (_) => next == null ? _continue() : _focus[next]!.requestFocus(),
      );

  /// Pills that fill in the field they belong to. Tapping one again empties it.
  Widget _pills(String label, List<String> options, TextEditingController c, String key) {
    final typed = c.text.trim().toLowerCase();
    return Semantics(
      label: label,
      container: true,
      explicitChildNodes: true,
      child: Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          for (final o in options)
            ChoicePill(
              label: o,
              selected: o.toLowerCase() == typed,
              onTap: () => setState(() {
                c.text = o.toLowerCase() == typed ? '' : o;
                _errors.remove(key);
              }),
            ),
        ],
      ),
    );
  }
}

/// A full-width white pill to pick one of a few, black once chosen.
class _BigChoice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _BigChoice(this.label, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.onInk : AppColors.ink;
    return Pressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      scale: 0.985,
      focusRadius: BorderRadius.circular(Radii.lg),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.quick),
        curve: Motion.out,
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          boxShadow: Shadows.card,
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: AppText.headline(color: color))),
            if (selected) Icon(CupertinoIcons.checkmark_alt, size: 20, color: color),
          ],
        ),
      ),
    );
  }
}
