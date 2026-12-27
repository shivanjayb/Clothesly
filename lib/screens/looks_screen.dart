import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../widgets/controls.dart';
import '../widgets/garment3d.dart';
import '../widgets/motion.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'piece_screen.dart';

/// Outfits someone kept, newest first.
class LooksScreen extends StatefulWidget {
  final VoidCallback onToday; // looks are saved there
  const LooksScreen({super.key, required this.onToday});

  @override
  State<LooksScreen> createState() => _LooksScreenState();
}

class _LooksScreenState extends State<LooksScreen> {
  final _db = DatabaseService();
  List<SavedLook>? _looks;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!DatabaseService.isSignedIn) return;
    if (_failed) setState(() => _failed = false);
    try {
      final looks = await _db.getLooks();
      if (mounted) setState(() => _looks = looks);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(SavedLook look) async {
    final remove = await showAppSheet<bool>(context, builder: (_) => _LookSheet(look));
    if (remove == true && mounted) await _confirmDelete(look);
  }

  Future<void> _confirmDelete(SavedLook look) async {
    final sure = await showAppAlert<bool>(
      context,
      title: 'Delete “${look.name}”?',
      message: 'The pieces stay in your wardrobe.',
      actions: const [AlertAction('Delete look', true, destructive: true)],
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final before = _looks!;
    setState(() => _looks = [for (final l in before) if (l.id != look.id) l]);
    try {
      await _db.deleteLook(look.id);
      toast(messenger, 'Deleted “${look.name}”');
    } catch (_) {
      if (mounted) setState(() => _looks = before);
      toast(messenger, "Couldn't delete “${look.name}”. Check your connection and try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final looks = _looks;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Showroom(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemBars,
          child: BackOnTop(child: ContentWidth(
            child: CustomScrollView(
              clipBehavior: Clip.none,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: BackOnTop.room(context))),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, Space.xl),
                    child: Heading('Saved looks', eyebrow: 'Your wardrobe', text: 'Outfits you kept, ready to wear again.'),
                  ),
                ),
                if (!DatabaseService.isSignedIn)
                  _note(EmptyState(
                    icon: CupertinoIcons.person_crop_circle,
                    title: 'Sign in to keep looks',
                    message: 'Saved looks are kept in your account.',
                    actionLabel: 'Sign in',
                    onAction: () => openSignIn(Navigator.of(context)),
                  ))
                else if (_failed)
                  _note(ErrorState(
                    title: 'Looks unavailable',
                    message: "Couldn't load your looks. Check your connection.",
                    onRetry: _load,
                  ))
                else if (looks == null)
                  _grid(2, (_, _) => const SkeletonBox(height: double.infinity, radius: Radii.lg))
                else if (looks.isEmpty)
                  _note(EmptyState(
                    icon: CupertinoIcons.bookmark,
                    title: 'No saved looks yet',
                    message: 'Save a look from Today and it will be here.',
                    actionLabel: 'Go to Today',
                    onAction: () {
                      Navigator.pop(context);
                      widget.onToday();
                    },
                  ))
                else
                  _grid(
                    looks.length,
                    (_, i) => Reveal(
                      key: ValueKey(looks[i].id),
                      order: i.clamp(0, 4),
                      child: _LookCard(looks[i], onTap: () => _open(looks[i])),
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + Space.xxxl)),
              ],
            ),
          )),
        ),
      ),
    );
  }

  Widget _note(Widget child) => SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: SurfaceCard(child: child)),
      );

  Widget _grid(int count, Widget Function(BuildContext, int) card) => SliverLayoutBuilder(
        builder: (context, box) {
          final across = (box.crossAxisExtent / 220).floor().clamp(2, 3);
          final width = (box.crossAxisExtent - 2 * Space.gutter - (across - 1) * Space.md) / across;
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: across,
                mainAxisSpacing: Space.md,
                crossAxisSpacing: Space.md,
                mainAxisExtent: width * 1.3 + MediaQuery.textScalerOf(context).scale(62) + Space.xxl,
              ),
              itemCount: count,
              itemBuilder: card,
            ),
          );
        },
      );
}

/// "Office, Dec 26, 2026".
String lookDetails(SavedLook look) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final day = look.createdAt.toLocal();
  final date = '${months[day.month - 1]} ${day.day}, ${day.year}';
  final saved = look.occasion ?? '';
  final occasion = Occasion.values.where((o) => o.name == saved).firstOrNull?.label ?? saved;
  return occasion.isEmpty ? date : '$occasion, $date';
}

class _LookCard extends StatelessWidget {
  final SavedLook look;
  final VoidCallback onTap;
  const _LookCard(this.look, {required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        semanticLabel: '${look.name}, ${lookDetails(look)}',
        focusRadius: BorderRadius.circular(Radii.lg),
        child: Panel(
          padding: const EdgeInsets.all(Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(Radii.lg - Space.sm),
                  ),
                  child: _LookPicture(look),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(look.name,
                        style: AppText.callout(weight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(lookDetails(look), style: AppText.footnote(), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// The look on the model, or side by side when the model can't wear any of it.
class _LookPicture extends StatelessWidget {
  final SavedLook look;
  final TurnController? turn;
  const _LookPicture(this.look, {this.turn});

  @override
  Widget build(BuildContext context) => DressedModel.worn(look.pieces).isNotEmpty
      ? DressedModel(items: look.pieces, turn: turn)
      : Row(children: [for (final p in look.pieces.take(3)) Expanded(child: GarmentView(item: p))]);
}

/// One look up close. Resolves to true to delete it.
class _LookSheet extends StatefulWidget {
  final SavedLook look;
  const _LookSheet(this.look);

  @override
  State<_LookSheet> createState() => _LookSheetState();
}

class _LookSheetState extends State<_LookSheet> with TickerProviderStateMixin {
  late final _turn = TurnController(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn.still = MediaQuery.maybeDisableAnimationsOf(context) == true;
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final turns = DressedModel.worn(look.pieces).isNotEmpty;
    Widget inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xxl), child: child);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            image: true,
            label: 'The look on a model',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: turns ? (d) => _turn.drag(d.delta.dx) : null,
              onHorizontalDragEnd: turns ? (d) => _turn.fling(d.primaryVelocity ?? 0) : null,
              child: SizedBox(
                height: (MediaQuery.sizeOf(context).height * 0.42).clamp(220.0, 460.0),
                width: double.infinity,
                child: _LookPicture(look, turn: _turn),
              ),
            ),
          ),
          if (turns) ...[
            const SizedBox(height: Space.md),
            const Center(child: HintPill('Drag to turn', icon: CupertinoIcons.arrow_2_circlepath)),
          ],
          const SizedBox(height: Space.xxl),
          inset(Heading(look.name, eyebrow: 'Saved look', text: lookDetails(look))),
          const SizedBox(height: Space.xl),
          PieceStrip(items: look.pieces),
          const SizedBox(height: Space.xxl),
          inset(AppButton(label: 'Done', onPressed: () => Navigator.pop(context))),
          const SizedBox(height: Space.sm),
          inset(AppButton(
            label: 'Delete look',
            variant: ButtonVariant.destructive,
            onPressed: () => Navigator.pop(context, true),
          )),
        ],
      ),
    );
  }
}
