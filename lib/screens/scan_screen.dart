import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../services/color_harmony.dart' show swatchIn;
import '../services/garment_kinds.dart';
import '../services/garment_reader_queue.dart';
import '../services/photo_analysis.dart' show PhotoProblem;
import '../theme/app_theme.dart';
import '../widgets/controls.dart';
import '../widgets/motion.dart';
import '../widgets/photo_picker.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'piece_screen.dart';

/// Opens the scan. Resolves to how many pieces were added.
Future<int> openScan(BuildContext context, {List<Uint8List> photos = const []}) async {
  final added = await Navigator.of(context).push<int>(CupertinoPageRoute(builder: (_) => ScanScreen(photos: photos)));
  scansLeft.value++;
  return added ?? 0;
}

/// Goes up each time a scan was left, when something else may be waiting.
final scansLeft = ValueNotifier(0);

/// How many pieces and photos wait from an earlier scan.
Future<int> scansWaiting() => ScanQueue.waiting();

/// Photographs clothes, one photo after another or many from the library, and
/// lays out every piece found in them to check before they are added.
class ScanScreen extends StatefulWidget {
  final List<Uint8List> photos; // taken before the app was closed
  final ScanQueue? queue; // for tests
  const ScanScreen({super.key, this.photos = const [], this.queue});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  late final _queue = widget.queue ?? ScanQueue();
  bool _picking = false;
  int _added = 0;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _queue
      ..addListener(_follow)
      ..load().then((_) => _queue.add(widget.photos));
  }

  @override
  void dispose() {
    _queue
      ..removeListener(_follow)
      ..dispose();
    super.dispose();
  }

  void _follow() {
    if (mounted) setState(() {});
  }

  /// The camera opens again after each photo until the person goes back.
  Future<void> _take({required bool camera}) async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _problem = null;
    });
    try {
      while (mounted) {
        final (:photos, :missed) = await photosToScan(camera: camera);
        if (!mounted) break;
        if (missed > 0) {
          _problem = missed == 1
              ? '1 photo couldn’t be opened. Try choosing it again.'
              : '$missed photos couldn’t be opened. Try choosing them again.';
        }
        if (photos.isEmpty) break;
        await _queue.add(photos);
        if (!camera || kIsWeb) break; // a browser only opens it for a tap
      }
    } on PhotoProblem catch (e) {
      _problem = e.message;
    } catch (_) {
      _problem = 'That photo couldn’t be opened. Try another one.';
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _problem = null);
    final done = await _queue.saveAll();
    _added += done.added;
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (_queue.isEmpty) return Navigator.of(context).pop(_added);
    if (done.failed == 0) toast(messenger, '${_count(done.added)} added');
    setState(() {
      _problem = done.failed == 0
          ? null
          : [
              if (done.added > 0) '${_count(done.added)} added.',
              '${_count(done.failed)} couldn’t be added. Look below, then try again.',
            ].join(' ');
    });
  }

  Future<void> _leave() async {
    if (_queue.saving) return;
    final navigator = Navigator.of(context);
    if (_queue.isEmpty) return navigator.pop(_added);
    final n = _queue.pieces.length;
    final keep = await showAppAlert<bool>(
      context,
      title: _queue.full ? 'Leave without adding?' : 'Keep them for later?',
      message: '${n == 0 ? 'Your photos aren’t read' : '${_count(n)} ${n == 1 ? 'isn’t' : 'aren’t'} in your wardrobe'} yet.'
          '${_queue.full ? ' Your phone is full, so they can’t wait here.' : ''}',
      actions: [
        if (!_queue.full) const AlertAction('Keep for later', true),
        const AlertAction('Throw them away', false, destructive: true),
      ],
    );
    if (keep == null || !mounted) return;
    if (!keep) await _queue.clear();
    navigator.pop(_added);
  }

  Future<void> _edit(ScanPiece piece) async {
    await showAppSheet<void>(context, builder: (_) => _EditSheet(piece: piece, queue: _queue));
  }

  Future<void> _remove(ScanPiece piece) async {
    final at = _queue.pieces.indexOf(piece);
    final messenger = ScaffoldMessenger.of(context);
    await _queue.remove(piece);
    if (!mounted) return;
    toast(messenger, 'Removed', action: SnackBarAction(label: 'Undo', onPressed: () => mounted ? _queue.putBack(piece, at) : null));
  }

  Future<void> _byHand(ScanPhoto photo) async {
    final piece = await _queue.byHand(photo);
    if (piece != null && mounted) await _edit(piece);
  }

  static String _count(int n) => n == 1 ? '1 piece' : '$n pieces';

  @override
  Widget build(BuildContext context) {
    final pieces = _queue.pieces, check = pieces.where((p) => p.unsure || p.name.isEmpty).length;
    final started = !_queue.isEmpty, reads = _queue.reader.supported;
    return PopScope<int>(
      canPop: _queue.isEmpty && _added == 0,
      // Undo can't bring anything back once this page is gone.
      onPopInvokedWithResult: (popped, _) => popped ? ScaffoldMessenger.of(context).hideCurrentSnackBar() : _leave(),
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemBars,
          child: Showroom(
            child: Column(
              children: [
                ContentWidth(child: PageBar(title: 'Scan clothes', subtitle: pieces.isEmpty ? null : _count(pieces.length))),
                Expanded(
                  child: ContentWidth(
                    child: CustomScrollView(
                      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xxl, Space.gutter, Space.xl),
                          sliver: SliverList.list(children: [
                            Heading(
                              pieces.isEmpty ? 'Photograph your clothes' : (reads ? 'Check what we found' : 'Say what each piece is'),
                              eyebrow: 'Your wardrobe',
                              text: pieces.isEmpty
                                  ? reads
                                      ? 'We cut out every piece and name it. Photos are read on this phone, and only pieces you add are saved to your wardrobe.'
                                      : 'Take or choose photos of many pieces at once, then say what each one is.'
                                  : check == 0
                                      ? 'Tap a piece to change anything that isn’t right.'
                                      : '${check == 1 ? 'One needs' : '$check need'} a closer look. Tap a piece to change it.',
                            ),
                            const SizedBox(height: Space.xl),
                            if (!started) ...[_Tips(reads: reads), const SizedBox(height: Space.xl)],
                            _buttons(started),
                            if (_queue.reading) ...[
                              const SizedBox(height: Space.xl),
                              _Progress(queue: _queue),
                            ],
                            if (_queue.full && started) ...[
                              const SizedBox(height: Space.lg),
                              const FormMessage('Your phone is full. Add these pieces before you leave this page.'),
                            ],
                            if (_problem != null) ...[
                              const SizedBox(height: Space.lg),
                              FormMessage(_problem!),
                            ],
                            for (final p in _queue.problems) ...[
                              const SizedBox(height: Space.lg),
                              _ProblemCard(
                                key: ValueKey(p.id),
                                photo: p,
                                onAgain: reads ? () => _queue.retry(p) : null,
                                onByHand: () => _byHand(p),
                                onDrop: () => _queue.dropPhoto(p),
                              ),
                            ],
                          ]),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xxl),
                          sliver: SliverList.separated(
                            itemCount: pieces.length,
                            separatorBuilder: (_, _) => const SizedBox(height: Space.md),
                            itemBuilder: (_, i) => Reveal(
                              key: ValueKey(pieces[i].id),
                              child: _PieceRow(
                                piece: pieces[i],
                                onEdit: _queue.saving ? null : () => _edit(pieces[i]),
                                onRemove: _queue.saving ? null : () => _remove(pieces[i]),
                                onColour: _queue.saving ? null : (c) => _queue.sayColour(pieces[i], c),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (pieces.isNotEmpty)
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: AppColors.canvas,
                      border: Border(top: BorderSide(color: AppColors.hairline)),
                    ),
                    child: ContentWidth(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                            Space.gutter, Space.md, Space.gutter, MediaQuery.paddingOf(context).bottom + Space.md),
                        child: AppButton(label: 'Add ${_count(pieces.length)}', loading: _queue.saving, onPressed: _add),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The camera is the page's one black pill until there are pieces to add.
  Widget _buttons(bool started) {
    final camera = AppButton(
      label: started ? 'Take more' : 'Take photos',
      icon: CupertinoIcons.camera_fill,
      variant: started ? ButtonVariant.secondary : ButtonVariant.primary,
      onPressed: _picking || _queue.saving ? null : () => _take(camera: true),
    );
    final library = AppButton(
      label: started ? 'Choose more' : 'Choose from your photos',
      variant: ButtonVariant.secondary,
      onPressed: _picking || _queue.saving ? null : () => _take(camera: false),
    );
    return _Two(camera, library, beside: started);
  }
}

/// Two buttons beside each other, or below when their words need the width.
class _Two extends StatelessWidget {
  final Widget a, b;
  final bool beside;
  const _Two(this.a, this.b, {this.beside = true});

  @override
  Widget build(BuildContext context) => beside && MediaQuery.textScalerOf(context).scale(10) <= 13
      ? Row(children: [Expanded(child: a), const SizedBox(width: Space.md), Expanded(child: b)])
      : Column(children: [a, const SizedBox(height: Space.md), b]);
}

class _Tips extends StatelessWidget {
  final bool reads;
  const _Tips({required this.reads});

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(
          children: [
            if (reads) ...const [
              ListRow(
                leading: IconTile(CupertinoIcons.square_grid_2x2),
                title: 'One piece or several',
                subtitle: 'Lay them flat without touching, on a plain floor or bed.',
              ),
              ListRow(
                leading: IconTile(CupertinoIcons.person_fill),
                title: 'Or an outfit on you',
                subtitle: 'Stand back so all of it is in the photo.',
              ),
            ] else
              const ListRow(
                leading: IconTile(CupertinoIcons.square),
                title: 'One piece in each photo',
                subtitle: 'Lay it flat or hang it up, in daylight, and fill the frame.',
              ),
            if (!kIsWeb)
              const ListRow(
                leading: IconTile(CupertinoIcons.camera),
                title: 'One photo after another',
                subtitle: 'The camera opens again each time. Go back when you’re done.',
              ),
          ],
        ),
      );
}

class _Progress extends StatelessWidget {
  final ScanQueue queue;
  const _Progress({required this.queue});

  @override
  Widget build(BuildContext context) {
    final now = queue.photos.where((p) => p.problem == null).firstOrNull;
    final all = queue.asked, at = (queue.read + 1).clamp(1, all < 1 ? 1 : all);
    return SurfaceCard(
      child: Row(
        children: [
          if (now != null) _Thumb(now.file),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(all > 1 ? 'Reading photo $at of $all' : 'Reading your photo', style: AppText.headline()),
                ),
                const SizedBox(height: Space.md),
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.pill),
                    child: LayoutBuilder(
                      builder: (_, box) => Container(
                        height: 6,
                        color: AppColors.surfaceMuted,
                        alignment: Alignment.centerLeft,
                        child: AnimatedContainer(
                          duration: Motion.of(context, Motion.slow),
                          curve: Motion.out,
                          width: box.maxWidth * (queue.read + 0.5) / (all < 1 ? 1 : all),
                          color: AppColors.glow,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A piece or photo, small. White so a cut-out has no edge.
class _Thumb extends StatelessWidget {
  final Uint8List photo;
  final double width, height;
  const _Thumb(this.photo, {this.width = 64, this.height = 64});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.md),
          child: Image.memory(
            photo,
            width: width,
            height: height,
            fit: BoxFit.contain,
            cacheHeight: (height * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => SizedBox(width: width, height: height, child: const Icon(CupertinoIcons.photo, color: AppColors.inkTertiary)),
          ),
        ),
      );
}

class _ProblemCard extends StatelessWidget {
  final ScanPhoto photo;
  final VoidCallback? onAgain;
  final VoidCallback onByHand, onDrop;
  const _ProblemCard({super.key, required this.photo, required this.onAgain, required this.onByHand, required this.onDrop});

  @override
  Widget build(BuildContext context) {
    final byHand = AppButton(label: 'Add it by hand', variant: ButtonVariant.tinted, height: 48, onPressed: onByHand);
    return SurfaceCard(
      child: Column(
        children: [
          Row(
            children: [
              _Thumb(photo.file),
              const SizedBox(width: Space.lg),
              Expanded(child: Semantics(liveRegion: true, child: Text(photo.problem!, style: AppText.callout()))),
              IconCircleButton(icon: CupertinoIcons.xmark, semanticLabel: 'Remove this photo', onPressed: onDrop),
            ],
          ),
          const SizedBox(height: Space.md),
          if (onAgain == null)
            byHand
          else
            _Two(byHand, AppButton(label: 'Read again', variant: ButtonVariant.tinted, height: 48, onPressed: onAgain)),
        ],
      ),
    );
  }
}

/// One found piece: its picture, what we think it is, and a way to change that.
class _PieceRow extends StatelessWidget {
  final ScanPiece piece;
  final VoidCallback? onEdit, onRemove;
  final ValueChanged<String>? onColour;
  const _PieceRow({required this.piece, required this.onEdit, required this.onRemove, required this.onColour});

  @override
  Widget build(BuildContext context) {
    final name = piece.name.trim(), about = '${piece.type}, ${piece.style}';
    final note = piece.problem ?? (name.isEmpty ? 'Say what this is' : (piece.unsureKind ? 'Not sure. Is this right?' : null));
    return SurfaceCard(
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _found(name, about, note),
          if (piece.unsureColour) ...[
            const SizedBox(height: Space.md),
            _CloseColours(piece.maybe, onChanged: onColour),
          ],
        ],
      ),
    );
  }

  Widget _found(String name, String about, String? note) => Row(
        children: [
          Expanded(
            child: Pressable(
              onTap: onEdit,
              semanticLabel: '${name.isEmpty ? 'Piece without a name' : name}, $about${note == null ? '' : '. $note'}${note?.endsWith('?') == true ? '' : '.'} Change',
              focusRadius: BorderRadius.circular(Radii.md),
              child: Row(
                children: [
                  _Thumb(piece.photo, width: 84, height: 104),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name.isEmpty ? 'No name yet' : name, style: AppText.headline(), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: Space.xxs),
                        Text(about, style: AppText.subhead()),
                        if (note != null) ...[
                          const SizedBox(height: Space.xs),
                          Text(note,
                              style: AppText.footnote(
                                  color: piece.problem != null ? AppColors.danger : AppColors.accent, weight: FontWeight.w600)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.sm),
          IconCircleButton(icon: CupertinoIcons.xmark, semanticLabel: 'Remove ${name.isEmpty ? 'this piece' : name}', onPressed: onRemove),
        ],
      );
}

/// The few colors a piece may be, each one tap away.
class _CloseColours extends StatelessWidget {
  final List<String> names;
  final String? value;
  final ValueChanged<String>? onChanged;
  const _CloseColours(this.names, {this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Which color is it?',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text('Which color is it?', style: AppText.footnote(color: AppColors.accent, weight: FontWeight.w600)),
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final n in names)
                  ChoicePill(
                    label: n,
                    dot: swatchIn(n)?.color,
                    selected: n == value,
                    onTap: onChanged == null ? null : () => onChanged!(n),
                  ),
              ],
            ),
          ],
        ),
      );
}

/// Everything about one found piece. Changes count at once; there is nothing
/// to lose by closing it.
class _EditSheet extends StatefulWidget {
  final ScanPiece piece;
  final ScanQueue queue;
  const _EditSheet({required this.piece, required this.queue});

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _piece = widget.piece;
  late final _name = TextEditingController(text: _piece.name);
  late final _close = _piece.unsureColour ? _piece.maybe : const <String>[]; // stay while this is open
  double? _cut; // where two pieces are cut apart, while choosing
  bool _cutting = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) {
    setState(change);
    if (_piece.ownName == null) _name.text = _piece.name;
    widget.queue.change(_piece);
  }

  void _type(String type) => _set(() {
        _piece.type = type;
        if (!kindsOf(type).contains(_piece.kind)) _piece.kind = '';
        if (_piece.kind.isEmpty) _piece.kind = kindsOf(type).first;
      });

  void _kind(String kind) => _set(() {
        _piece.kind = kind;
        _piece.ownName = null; // the name says what was chosen
        _piece.style = garmentKinds.firstWhere((k) => k.name == kind && k.type == _piece.type).style;
      });

  void _colour(String colour) => _set(() {
        final old = _piece.colour, own = _piece.ownName;
        _piece.colour = colour;
        if (own == null) return;
        // Their own words stay; only the color in them changes.
        final at = old == null ? -1 : own.toLowerCase().indexOf(old.toLowerCase());
        if (at < 0) return;
        _piece.ownName = own.replaceRange(at, at + old!.length, at == 0 ? colour : colour.toLowerCase());
        _name.text = _piece.ownName!;
      });

  Future<void> _split() async {
    setState(() => _cutting = true);
    await widget.queue.split(_piece, _cut!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: Space.gutter); // in line with the rows of pills
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: side,
            child: Semantics(header: true, child: Text(_cut == null ? 'What is this?' : 'Where does one end?', style: AppText.title2())),
          ),
          const SizedBox(height: Space.lg),
          _picture(),
          const SizedBox(height: Space.md),
          if (_cut != null)
            Padding(
              padding: side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Slide the line to where the upper piece ends and the lower one begins.', style: AppText.subhead()),
                  AppSlider(value: _cut!, semanticLabel: 'Where to cut', onChanged: (v) => setState(() => _cut = v.clamp(0.05, 0.95))),
                  const SizedBox(height: Space.lg),
                  AppButton(label: 'Make two pieces', loading: _cutting, onPressed: _split),
                  const SizedBox(height: Space.sm),
                  AppButton(label: 'Keep as one', variant: ButtonVariant.tinted, onPressed: _cutting ? null : () => setState(() => _cut = null)),
                ],
              ),
            )
          else ...[
            Padding(
              padding: side,
              child: AppButton(
                label: 'These are two pieces',
                icon: CupertinoIcons.scissors,
                variant: ButtonVariant.tinted,
                height: 48,
                onPressed: () => setState(() => _cut = 0.5),
              ),
            ),
            const SizedBox(height: Space.xl),
            if (_close.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
                child: _CloseColours(_close, value: _piece.colour, onChanged: _colour),
              ),
            _row('Type', Catalog.types, _piece.type, _type),
            _row('What it is', [for (final k in kindsOf(_piece.type)) _capital(k)], _capital(_piece.kind), (v) => _kind(v.toLowerCase())),
            _row('Color', colourNames, _piece.colour ?? '', _colour),
            _row('Style', Catalog.styles, _piece.style, (v) => _set(() => _piece.style = v)),
            Padding(
              padding: side,
              child: Column(
                children: [
                  AppTextField(
                    label: 'Name',
                    controller: _name,
                    hint: 'e.g. Navy tee',
                    capitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: (v) {
                      _piece.ownName = v.trim().isEmpty ? null : v.trim();
                      widget.queue.change(_piece);
                    },
                  ),
                  const SizedBox(height: Space.xxl),
                  AppButton(
                    label: 'That’s right',
                    onPressed: () {
                      widget.queue.change(_piece);
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Kinds are kept in small letters, because they end up inside names.
  static String _capital(String kind) => kind.isEmpty ? kind : kind[0].toUpperCase() + kind.substring(1);

  Widget _picture() => Center(
        child: SizedBox(
          height: 220,
          child: Semantics(
            image: true,
            label: 'Photo of this piece',
            child: Stack(
              children: [
                ExcludeSemantics(child: Image.memory(_piece.photo, height: 220, fit: BoxFit.contain, gaplessPlayback: true)),
                if (_cut case final cut?)
                  Positioned(left: 0, right: 0, top: 220 * cut - 1.5, child: Container(height: 3, color: AppColors.glow)),
              ],
            ),
          ),
        ),
      );

  Widget _row(String label, List<String> options, String value, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.sm),
              child: ExcludeSemantics(child: Text(label, style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600))),
            ),
            ChoiceRow(semanticLabel: label, options: options, value: value, onChanged: onChanged),
          ],
        ),
      );
}
