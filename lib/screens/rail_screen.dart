import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../theme/app_theme.dart';
import '../widgets/garment3d.dart';
import '../widgets/rail.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'piece_screen.dart';

/// Everything of one type on its rail, one piece in front at a time.
class RailScreen extends StatefulWidget {
  final Closet closet;
  final String type;
  const RailScreen({super.key, required this.closet, required this.type});

  @override
  State<RailScreen> createState() => _RailScreenState();
}

class _RailScreenState extends State<RailScreen> {
  int _front = 0;

  @override
  void initState() {
    super.initState();
    widget.closet.addListener(_follow);
  }

  @override
  void dispose() {
    widget.closet.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    widget.closet.ofType(widget.type).isEmpty ? leavePage(context) : setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pieces = widget.closet.ofType(widget.type);
    if (pieces.isEmpty) return const Scaffold(backgroundColor: AppColors.canvas); // on its way out
    final front = pieces[_front.clamp(0, pieces.length - 1)];
    void open() => openPiece(context, widget.closet, front);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Showroom(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemBars,
          child: LayoutBuilder(builder: (context, box) {
            final tall = (box.maxHeight * 0.52).clamp(230.0, 600.0);
            return SingleChildScrollView(
              child: Stack(
                children: [
                  RoomStage(height: MediaQuery.paddingOf(context).top + tall + 128, child: const SizedBox.expand()),
                  Column(
                    children: [
                      PageBar(title: widget.type, subtitle: pieces.length == 1 ? '1 piece' : '${pieces.length} pieces'),
                      const SizedBox(height: Space.md),
                      _hint(front),
                      const SizedBox(height: Space.md),
                      _rail(pieces, tall, open),
                      ContentWidth(child: _about(front, pieces.length, open)),
                    ],
                  ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _hint(Map<String, dynamic> front) => AnimatedSwitcher(
        duration: Motion.of(context, Motion.quick),
        child: GarmentModel.of('${front['name'] ?? ''}', widget.type) != null
            ? const ExcludeSemantics(key: ValueKey(true), child: HintPill('Pull a piece to turn it 360°', icon: CupertinoIcons.arrow_2_circlepath))
            : const HintPill('Tap a piece to see it', key: ValueKey(false)),
      );

  Widget _rail(List<Map<String, dynamic>> pieces, double tall, VoidCallback open) => Rail(
        lineKey: pieces.map((p) => p['id']).join(','),
        count: pieces.length,
        height: tall,
        pieceWidth: (MediaQuery.sizeOf(context).width * 0.76).clamp(200.0, 420.0),
        onFocus: (i) => setState(() => _front = i),
        builder: (context, i, turn, focused, bringForward) => Pressable(
          onTap: focused ? open : bringForward,
          semanticLabel: '${pieces[i]['name']}, ${kindOf(pieces[i])}',
          selected: focused,
          child: Hero(tag: 'piece-${pieces[i]['id']}', child: GarmentView(item: pieces[i], turn: turn)),
        ),
      );

  Widget _about(Map<String, dynamic> front, int count, VoidCallback open) {
    final colour = colourOf(front);
    final style = styleNameOf(front), weather = weatherOf(front);
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, MediaQuery.paddingOf(context).bottom + Space.xl),
      child: Column(
        children: [
          AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.out,
            child: Column(
              key: ValueKey(front['id']),
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text('${front['name'] ?? ''}',
                      style: AppText.title2(), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                if (colour != null) ...[const SizedBox(height: Space.xs), ColourName(colour)],
                const SizedBox(height: Space.lg),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    HintPill(Catalog.typeOf(front)),
                    if (style.isNotEmpty) HintPill(style),
                    if (weather != null) HintPill(weather),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          // More dots than this can't be counted at a glance.
          if (count > 10)
            Text('${_front + 1} of $count', style: AppText.footnote())
          else if (count > 1)
            PageDots(count: count, index: _front.clamp(0, count - 1)),
          const SizedBox(height: Space.xl),
          Row(
            children: [
              Expanded(child: AppButton(label: 'See this piece', onPressed: open)),
              const SizedBox(width: Space.md),
              HeartButton(closet: widget.closet, item: front, size: 52),
            ],
          ),
        ],
      ),
    );
  }
}
