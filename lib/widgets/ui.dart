import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Space the floating tab bar needs at the bottom of every scroll view.
/// Also clears the on-screen keyboard so focused fields can scroll into view.
double navClearance(BuildContext context) {
  final nav = 104 + MediaQuery.paddingOf(context).bottom;
  final keyboard = MediaQuery.viewInsetsOf(context).bottom + Space.xl;
  return nav > keyboard ? nav : keyboard;
}

/// Readable content width on iPad / large windows.
const double kMaxContentWidth = 680;

/// Centers and caps content width; a no-op on phones.
class ContentWidth extends StatelessWidget {
  final Widget child;
  const ContentWidth({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: kMaxContentWidth), child: child),
      );
}

// ─── Panels ───────────────────────────────────────────────────────────────────

/// A white card on the showroom wall.
///
/// Turn [floating] on for things content scrolls under (tab bar, buttons over a
/// photo): frosted, with a deeper shadow. With Increase Contrast on it is solid.
class Panel extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool floating;

  const Panel({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(Radii.lg)),
    this.padding = EdgeInsets.zero,
    this.floating = false,
  });

  @override
  Widget build(BuildContext context) {
    final frosted = floating && !MediaQuery.highContrastOf(context);
    final pane = ColoredBox(
      color: frosted ? AppColors.surfaceDense : AppColors.surface,
      child: Padding(padding: padding, child: child),
    );
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: floating ? Shadows.float : Shadows.card),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: frosted ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: pane) : pane,
      ),
    );
  }
}

// ─── Press feedback ───────────────────────────────────────────────────────────

/// Any tappable thing. Scales to 0.97 on touch-down (not on release), gives a
/// light haptic on commit, is announced once as a button, and can be reached
/// and activated with a keyboard (focus ring + Enter/Space).
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  /// When set, replaces the child's text for assistive tech (no double reading).
  final String? semanticLabel;
  final bool? selected;
  final String? longPressHint;
  final BorderRadius focusRadius;
  final bool fades; // when it can't be tapped

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.haptic = true,
    this.semanticLabel,
    this.selected,
    this.longPressHint,
    this.focusRadius = const BorderRadius.all(Radius.circular(Radii.md)),
    this.fades = true,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _focused = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  void _activate() {
    if (widget.onTap == null) return;
    if (widget.haptic) HapticFeedback.lightImpact();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      onTap: widget.onTap == null ? null : _activate,
      onLongPress: widget.onLongPress,
      onLongPressHint: widget.longPressHint,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            _activate();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: enabled ? (_) => _set(true) : null,
          onTapUp: enabled ? (_) => _set(false) : null,
          onTapCancel: () => _set(false),
          onTap: widget.onTap == null ? null : _activate,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  _set(false);
                  HapticFeedback.mediumImpact();
                  widget.onLongPress!();
                },
          child: AnimatedScale(
            scale: _down ? widget.scale : 1,
            duration: Motion.of(context, Motion.press),
            curve: Motion.out,
            child: AnimatedOpacity(
              opacity: enabled || !widget.fades ? 1 : 0.45,
              duration: Motion.of(context, Motion.quick),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: widget.focusRadius,
                  border: _focused ? Border.all(color: AppColors.accent, width: 2) : null,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Buttons ──────────────────────────────────────────────────────────────────

/// [primary] is the one black pill on a screen; it turns [done] once its job is
/// finished. [secondary] is white, for the wall; [tinted] is for white cards.
enum ButtonVariant { primary, secondary, tinted, done, destructive }

class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final IconData? icon;
  final Widget? mark; // another company's logo, in place of the icon
  final bool loading;
  final bool expand;
  final double height;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.icon,
    this.mark,
    this.loading = false,
    this.expand = true,
    this.height = 52,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (variant) {
      ButtonVariant.primary => (AppColors.ink, AppColors.onInk),
      ButtonVariant.secondary => (AppColors.surface, AppColors.ink),
      ButtonVariant.tinted => (AppColors.surfaceMuted, AppColors.ink),
      ButtonVariant.done => (AppColors.accent, AppColors.onInk),
      ButtonVariant.destructive => (AppColors.dangerSoft, AppColors.danger),
    };
    final shape = BorderRadius.circular(Radii.pill);

    final content = AnimatedSwitcher(
      duration: Motion.of(context, Motion.quick),
      switchInCurve: Motion.out,
      child: loading
          ? CupertinoActivityIndicator(key: const ValueKey('l'), color: fg)
          : Row(
              key: ValueKey(label),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (mark != null) ...[mark!, const SizedBox(width: 10)],
                if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
                Flexible(
                  child: Text(label,
                      style: AppText.headline(color: fg),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
    );

    final box = AnimatedContainer(
      duration: Motion.of(context, Motion.base),
      curve: Motion.out,
      constraints: BoxConstraints(minHeight: height),
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: Space.sm),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: shape,
        boxShadow: variant == ButtonVariant.secondary ? Shadows.card : null,
      ),
      child: content,
    );

    return Pressable(
      onTap: loading ? null : onPressed,
      semanticLabel: loading ? '$label, in progress' : label,
      focusRadius: shape,
      fades: variant != ButtonVariant.done, // "Saved" is news, to be read
      child: box,
    );
  }
}

/// Round white button with one icon (44pt, in the 48 that Android asks for). Set
/// [selected] on a toggle: a heart stays orange while its piece is a favorite.
class IconCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final bool? selected;
  final bool filled; // black, for the one action of a card
  final double size;
  final Alignment within; // where it sits in the 48: against the edge of a page, in line with it

  const IconCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.selected,
    this.filled = false,
    this.size = 44,
    this.within = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final mark = AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.pop,
      switchOutCurve: Motion.out,
      transitionBuilder: (child, t) => ScaleTransition(scale: t, child: child),
      child: Icon(
        icon,
        key: ValueKey(icon),
        size: size * 0.43,
        color: filled ? AppColors.onInk : (selected == true ? AppColors.accent : AppColors.ink),
      ),
    );
    final round = BorderRadius.circular(Radii.pill);
    return Pressable(
      onTap: onPressed,
      scale: 0.92,
      selected: selected,
      semanticLabel: semanticLabel,
      focusRadius: round,
      child: SizedBox.square(
        dimension: math.max(48, size),
        child: Align(
          alignment: within,
          child: SizedBox.square(
            dimension: size,
            child: filled
                ? DecoratedBox(
                    decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
                    child: Center(child: mark),
                  )
                : Panel(floating: true, borderRadius: round, child: Center(child: mark)),
          ),
        ),
      ),
    );
  }
}

/// A small floating white pill with words, on the wall or over a piece.
class HintPill extends StatelessWidget {
  final String text;
  final IconData? icon;
  final IconData? trailing;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// A figure after the words, in orange.
  final String? count;
  const HintPill(this.text, {super.key, this.icon, this.trailing, this.onTap, this.semanticLabel, this.count});

  @override
  Widget build(BuildContext context) {
    final pill = Panel(
      floating: true,
      borderRadius: BorderRadius.circular(Radii.pill),
      padding: EdgeInsets.symmetric(horizontal: Space.md + 2, vertical: onTap == null ? 7 : 11),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: AppColors.ink), const SizedBox(width: 6)],
          Flexible(
            child: Text(text,
                style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(count!, style: AppText.footnote(color: AppColors.accent, weight: FontWeight.w700)),
          ],
          if (trailing != null) ...[const SizedBox(width: 6), Icon(trailing, size: 14, color: AppColors.ink)],
        ],
      ),
    );
    return onTap == null
        ? pill
        : Pressable(
            onTap: onTap,
            semanticLabel: semanticLabel,
            focusRadius: BorderRadius.circular(Radii.pill),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(widthFactor: 1, heightFactor: 1, child: pill),
            ),
          );
  }
}

/// Dots under something you swipe through; the current one is an orange dash.
class PageDots extends StatelessWidget {
  final int count, index;
  const PageDots({super.key, required this.count, required this.index});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: Motion.of(context, Motion.base),
                curve: Motion.out,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == index ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == index ? AppColors.glow : AppColors.inkTertiary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      );
}

/// Orange capitals, a bold heading and a line of grey: how a page or a part of
/// one introduces itself.
class Heading extends StatelessWidget {
  final String? eyebrow;
  final String title;
  final String? text;
  final TextStyle? style;
  final bool centered;
  const Heading(this.title, {super.key, this.eyebrow, this.text, this.style, this.centered = false});

  @override
  Widget build(BuildContext context) {
    final align = centered ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        if (eyebrow != null) ...[
          Text(eyebrow!.toUpperCase(), style: AppText.eyebrow(), textAlign: align),
          const SizedBox(height: Space.xs + Space.xxs),
        ],
        // The first one names its page, which is read when the page opens.
        Semantics(header: true, namesRoute: true, child: Text(title, style: style ?? AppText.title1(), textAlign: align)),
        if (text != null) ...[
          const SizedBox(height: Space.xs + Space.xxs),
          Text(text!, style: AppText.callout(color: AppColors.inkSecondary), textAlign: align),
        ],
      ],
    );
  }
}

// ─── Surfaces ─────────────────────────────────────────────────────────────────

class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.onTap,
    this.radius = Radii.lg,
  });

  @override
  Widget build(BuildContext context) {
    final card = SizedBox(
      width: double.infinity,
      child: Panel(borderRadius: BorderRadius.circular(radius), padding: padding, child: child),
    );
    return onTap == null ? card : Pressable(onTap: onTap, scale: 0.985, child: card);
  }
}

/// Section title row: "Title ........ Action".
class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  const SectionHeader(
    this.title, {
    super.key,
    this.action,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(Space.gutter, Space.xxxl, Space.gutter, Space.md),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: AppText.title2()))),
          if (action != null)
            Pressable(
              onTap: onAction,
              semanticLabel: action,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: Space.xs),
                  child: Text(action!, style: AppText.callout(color: AppColors.accent, weight: FontWeight.w600)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small capitals above + footer below frame around any grouped content (settings style).
class InsetSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final Widget child;
  final bool gutter;

  /// Space above a header-less section (off when a [SectionHeader] precedes it).
  final bool topGap;

  const InsetSection({
    super.key,
    this.header,
    this.footer,
    required this.child,
    this.gutter = true,
    this.topGap = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter ? Space.gutter : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.xxl, Space.lg, Space.sm),
              child: Semantics(header: true, child: Text(header!.toUpperCase(), style: AppText.eyebrow(color: AppColors.inkSecondary))),
            )
          else if (topGap)
            const SizedBox(height: Space.xxl),
          child,
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
              child: Text(footer!, style: AppText.footnote()),
            ),
        ],
      ),
    );
  }
}

/// iOS inset-grouped list section. One flat surface, hairline dividers inset
/// past the leading icon tile.
class InsetGroup extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  final bool gutter;
  final bool topGap;

  const InsetGroup({
    super.key,
    this.header,
    this.footer,
    required this.children,
    this.gutter = true,
    this.topGap = true,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        final row = children[i];
        rows.add(Padding(
          padding: EdgeInsets.only(left: row is ListRow && row.leading == null ? Space.lg : 56),
          child: const Divider(),
        ));
      }
    }
    return InsetSection(
      header: header,
      footer: footer,
      gutter: gutter,
      topGap: topGap,
      child: Panel(child: Column(children: rows)),
    );
  }
}

/// Selectable capsule used for filters and style choices: 44 high, in the 48
/// that Android asks for.
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? dot; // for a color: what it looks like, before its name
  const ChoicePill({super.key, required this.label, required this.selected, required this.onTap, this.dot});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.quick),
        curve: Motion.out,
        constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
        margin: const EdgeInsets.symmetric(vertical: Space.xxs),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: Space.sm),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.pill),
          boxShadow: const [BoxShadow(color: AppColors.shadow, blurRadius: 14, offset: Offset(0, 5))],
        ),
        // Factors keep the pill as wide as its label, also inside a Wrap.
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[ColourDot(dot!, onInk: selected), const SizedBox(width: Space.sm)],
              Flexible(
                child: Text(
                  label,
                  style: AppText.subhead(color: selected ? AppColors.onInk : AppColors.ink, weight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A color as a small dot, beside its name.
class ColourDot extends StatelessWidget {
  final Color color;
  final bool onInk; // on black, where a dark one needs a light edge
  const ColourDot(this.color, {super.key, this.onInk = false});

  @override
  Widget build(BuildContext context) => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: onInk ? AppColors.onInk : AppColors.hairline),
        ),
      );
}

/// Horizontal, scrollable row of [ChoicePill]s that grows with text size.
class ChoiceRow extends StatelessWidget {
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;
  final String semanticLabel;
  const ChoiceRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      container: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        clipBehavior: Clip.none, // the pills' shadows
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Row(
          children: [
            for (final o in options)
              Padding(
                padding: const EdgeInsets.only(right: Space.sm),
                child: _StartsInView(
                  when: o == value,
                  builder: (pill) => ChoicePill(
                    label: o,
                    selected: o == value,
                    onTap: () {
                      if (o == value) return;
                      HapticFeedback.selectionClick();
                      onChanged(o);
                      // A pill cut off at the edge slides into view once chosen.
                      Scrollable.ensureVisible(pill,
                          alignment: 0.5, duration: Motion.of(context, Motion.base), curve: Motion.out);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Scrolls the row it is in, and nothing else, so that it can be seen when the
/// page opens.
class _StartsInView extends StatefulWidget {
  final bool when;
  final WidgetBuilder builder;
  const _StartsInView({required this.when, required this.builder});

  @override
  State<_StartsInView> createState() => _StartsInViewState();
}

class _StartsInViewState extends State<_StartsInView> {
  @override
  void initState() {
    super.initState();
    if (!widget.when) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = Scrollable.of(context).position, pill = context.findRenderObject()!;
      row.ensureVisible(pill, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
  }

  @override
  Widget build(BuildContext context) => Builder(builder: widget.builder);
}

/// Leading icon on a small tile, used in grouped rows.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  const IconTile(this.icon, {super.key, this.color = AppColors.ink});

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.tile)),
        child: Icon(icon, size: 17, color: color),
      );
}

class ListRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color titleColor;
  final bool? selected;

  const ListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.titleColor = AppColors.ink,
    this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 10),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: Space.md + 2)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: AppText.body(color: titleColor)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: AppText.footnote()),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: Space.md), trailing!],
          ],
        ),
      ),
    );
    if (onTap != null) {
      return Pressable(
        onTap: onTap,
        scale: 0.99,
        selected: selected,
        semanticLabel: subtitle == null ? title : '$title, $subtitle',
        focusRadius: BorderRadius.zero,
        child: row,
      );
    }
    // Title + trailing control (e.g. a switch) announce as one element.
    return trailing == null ? row : MergeSemantics(child: row);
  }
}

class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const AppSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => CupertinoSwitch(
        value: value,
        activeTrackColor: AppColors.successTrack,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onChanged(v);
        },
      );
}

// ─── Inputs ───────────────────────────────────────────────────────────────────

class AppTextField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool obscure;
  final bool showVisibilityToggle;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final String? helper;
  final Widget? suffix;
  final TextCapitalization capitalization;

  /// Inline error under this field. Announced to assistive tech when it appears.
  final String? error;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;

  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.obscure = false,
    this.showVisibilityToggle = false,
    this.keyboardType,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.helper,
    this.suffix,
    this.capitalization = TextCapitalization.none,
    this.error,
    this.onChanged,
    this.focusNode,
  });

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _hidden = widget.obscure;
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void didUpdateWidget(AppTextField old) {
    super.didUpdateWidget(old);
    if (widget.error != null && widget.error != old.error) {
      SemanticsService.sendAnnouncement(View.of(context), '${widget.label}: ${widget.error}', TextDirection.ltr);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    Widget? suffix = widget.suffix;
    if (widget.showVisibilityToggle) {
      suffix = Pressable(
        onTap: () => setState(() => _hidden = !_hidden),
        haptic: false,
        semanticLabel: _hidden ? 'Show password' : 'Hide password',
        focusRadius: BorderRadius.circular(Radii.pill),
        child: SizedBox.square(
          dimension: 48,
          child: Icon(_hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 20, color: AppColors.inkSecondary),
        ),
      );
    }

    final error = widget.error;
    final outline = error != null ? AppColors.danger : (focused ? AppColors.ink : null);
    final shape = BorderRadius.circular(Radii.lg);
    final below = error != null
        ? ExcludeSemantics(child: FieldError(error))
        : widget.helper != null
            ? ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(left: Space.xs, top: Space.xs + Space.xxs),
                  child: Text(widget.helper!, style: AppText.footnote()),
                ),
              )
            : const SizedBox(width: double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The visible label is the field's accessible name (read once, on the field).
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(left: Space.xs, bottom: Space.xs + Space.xxs),
            child: Text(widget.label, style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.quick),
            curve: Motion.out,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: shape,
              border: Border.all(color: outline ?? AppColors.hairline, width: 1.25),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: widget.label,
                    hint: error ?? widget.helper,
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      obscureText: _hidden,
                      keyboardType: widget.keyboardType,
                      autofillHints: widget.autofillHints,
                      textInputAction: widget.textInputAction,
                      onSubmitted: widget.onSubmitted,
                      onChanged: widget.onChanged,
                      textCapitalization: widget.capitalization,
                      autocorrect: !widget.obscure,
                      enableSuggestions: !widget.obscure,
                      // Keep the field and its error clear of the floating tab bar, or of a
                      // keyboard the page doesn't shrink for, when scrolled to.
                      scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, math.max(140, MediaQuery.viewInsetsOf(context).bottom + 70)),
                      style: AppText.body(),
                      decoration: InputDecoration(
                        hintText: widget.hint,
                        hintStyle: AppText.body(color: AppColors.inkTertiary),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                      ),
                    ),
                  ),
                ),
                if (suffix != null) Padding(padding: const EdgeInsets.only(right: Space.xs), child: suffix),
              ],
            ),
          ),
        ),
        // Without motion there is nothing to animate, and AnimatedSize refuses to take no time.
        if (Motion.of(context, Motion.quick) == Duration.zero)
          below
        else
          AnimatedSize(duration: Motion.quick, curve: Motion.out, alignment: Alignment.topLeft, child: below),
      ],
    );
  }
}

/// Inline error line with icon, used under fields and forms. Read when it appears.
class FieldError extends StatelessWidget {
  final String message;
  const FieldError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.xs, top: Space.xs + Space.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(CupertinoIcons.exclamationmark_circle_fill, size: 15, color: AppColors.danger),
          ),
          const SizedBox(width: Space.xs + Space.xxs),
          Expanded(
            child: Semantics(liveRegion: true, child: Text(message, style: AppText.footnote(color: AppColors.danger))),
          ),
        ],
      ),
    );
  }
}

/// Form-level message (not tied to one field). Live region: read when it appears.
class FormMessage extends StatelessWidget {
  final String message;
  final bool isError;
  const FormMessage(this.message, {super.key, this.isError = true});

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppColors.danger : AppColors.success;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: isError ? AppColors.dangerSoft : AppColors.accentSoft,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(isError ? CupertinoIcons.exclamationmark_circle_fill : CupertinoIcons.checkmark_circle_fill,
                size: 18, color: color),
            const SizedBox(width: Space.sm),
            Expanded(child: Text(message, style: AppText.subhead(color: color, weight: FontWeight.w500))),
          ],
        ),
      ),
    );
  }
}

/// Error/retry card for screens whose data failed to load (never fake data).
class ErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;
  const ErrorState({super.key, required this.title, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: EmptyState(
        icon: CupertinoIcons.wifi_exclamationmark,
        title: title,
        message: message,
        actionLabel: 'Try again',
        onAction: onRetry,
      ),
    );
  }
}

// ─── Large-title page with a frosted scroll-edge bar ──────────────────────────

/// iOS large-title page. The big title scrolls with content; once it's gone a
/// compact frosted bar fades in at the top so content is blurred under it
/// instead of a hard divider.
class LargeTitlePage extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Replaces the large title; [title] then only shows in the collapsed bar.
  final Widget? header;

  /// The header starts at the very top of the screen, under the clock.
  final bool bleedHeader;
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;

  const LargeTitlePage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.header,
    this.bleedHeader = false,
    required this.slivers,
    this.onRefresh,
  });

  @override
  State<LargeTitlePage> createState() => _LargeTitlePageState();
}

class _LargeTitlePageState extends State<LargeTitlePage> {
  final _scroll = ScrollController();
  final _collapsed = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _collapsed.value = _scroll.offset > 52);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemBars,
      child: Stack(
        children: [
          ContentWidth(
            child: CustomScrollView(
            controller: _scroll,
            clipBehavior: Clip.none, // rails run past the column to the screen's edges
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              if (widget.onRefresh != null)
                CupertinoSliverRefreshControl(onRefresh: widget.onRefresh!),
              if (widget.header != null)
                SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.only(top: widget.bleedHeader ? 0 : top + Space.md), child: widget.header),
                )
              else
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Space.gutter, top + Space.md, Space.gutter, Space.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.subtitle != null)
                              Text(widget.subtitle!.toUpperCase(), style: AppText.eyebrow()),
                            Semantics(
                              header: true,
                              namesRoute: true,
                              child: Text(widget.title, style: AppText.largeTitle()),
                            ),
                          ],
                        ),
                      ),
                      ...widget.actions.map((a) => Padding(padding: const EdgeInsets.only(left: 8), child: a)),
                    ],
                  ),
                ),
              ),
              ...widget.slivers,
              SliverToBoxAdapter(child: SizedBox(height: navClearance(context))),
            ],
          ),
          ),
          // Scroll-edge bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _collapsed,
              builder: (context, collapsed, _) => IgnorePointer(
                ignoring: !collapsed,
                child: AnimatedOpacity(
                  opacity: collapsed ? 1 : 0,
                  duration: Motion.of(context, Motion.quick),
                  curve: Motion.out,
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: Container(
                        height: top + 48,
                        padding: EdgeInsets.only(top: top),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.canvas.withValues(alpha: 0.82),
                          border: Border(
                            bottom: BorderSide(color: AppColors.hairline, width: 0.5),
                          ),
                        ),
                        child: Text(widget.title, style: AppText.headline()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Sheets, avatars, empty states ────────────────────────────────────────────

/// Presents a sheet that slides up from the bottom with the iOS sheet curve.
/// [asks]: it has a [PopScope] that may want to keep it open. Flutter closes a
/// sheet that is pulled down without asking that, so here the pull asks.
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder, bool asks = false}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.scrim,
    barrierLabel: 'Close',
    enableDrag: !asks,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.of(context, const Duration(milliseconds: 380)),
      reverseDuration: Motion.of(context, const Duration(milliseconds: 240)),
      curve: Motion.drawer,
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: MediaQuery.removeViewInsets(
        context: ctx, // it already stands on the keyboard
        removeBottom: true,
        child: GestureDetector(
          excludeFromSemantics: true,
          onVerticalDragEnd: !asks ? null : (d) => d.primaryVelocity! > 300 ? Navigator.of(ctx).maybePop() : null,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.solid,
              borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppColors.inkTertiary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Flexible(child: builder(ctx)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class InitialsAvatar extends StatelessWidget {
  final String name;
  final double size;
  const InitialsAvatar({super.key, required this.name, this.size = 56});

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.ink,
        ),
        child: Text(_initials, style: AppText.title3(color: AppColors.onInk).copyWith(fontSize: size * 0.36)),
      );
}

/// Empty state that sells the next action — no illustration.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxl, horizontal: Space.lg),
      child: Column(
        children: [
          Icon(icon, size: 28, color: AppColors.inkTertiary),
          const SizedBox(height: Space.md),
          Text(title, style: AppText.headline(), textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(message, style: AppText.subhead(), textAlign: TextAlign.center),
          if (actionLabel != null) ...[
            const SizedBox(height: Space.lg),
            AppButton(label: actionLabel!, onPressed: onAction, expand: false, height: 48),
          ],
          if (secondaryLabel != null) ...[
            const SizedBox(height: Space.sm),
            AppButton(
              label: secondaryLabel!,
              onPressed: onSecondary,
              variant: ButtonVariant.tinted,
              expand: false,
              height: 48,
            ),
          ],
        ],
      ),
    );
  }
}

/// Shimmer-free skeleton block: a calm pulsing placeholder.
class SkeletonBox extends StatefulWidget {
  final double height;
  final double? width;
  final double radius;
  const SkeletonBox({super.key, required this.height, this.width, this.radius = Radii.md});

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) == true;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: Color.lerp(AppColors.surfaceMuted, AppColors.surface, reduce ? 0 : _c.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}
