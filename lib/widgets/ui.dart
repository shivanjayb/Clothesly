import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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

// ─── Glass ────────────────────────────────────────────────────────────────────

/// A smoky pane with a light rim, brightest along its top edge.
///
/// The window behind is already fogged, so panes that sit on it need no blur of
/// their own. Turn [blur] on only for chrome that content scrolls under (tab
/// bar, collapsed title bar) or that covers a photo. With Increase Contrast on,
/// the pane turns solid.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool blur;

  const Glass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(Radii.lg)),
    this.padding = EdgeInsets.zero,
    this.blur = false,
  });

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final pane = CustomPaint(
      foregroundPainter: _RimPainter(borderRadius),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(color: solid ? AppColors.solid : (blur ? AppColors.surfaceDense : AppColors.surface), borderRadius: borderRadius),
        child: child,
      ),
    );
    if (!blur || solid) return pane;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: pane),
    );
  }
}

/// Light catching the cut edge of the glass.
class _RimPainter extends CustomPainter {
  final BorderRadius radius;
  const _RimPainter(this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      radius.toRRect(rect).deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.24),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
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
              opacity: enabled ? 1 : 0.45,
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

enum ButtonVariant { primary, secondary, tinted, onLabel }

class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final double height;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = 52,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (variant) {
      ButtonVariant.primary => (AppColors.ink, AppColors.onInk, null),
      ButtonVariant.secondary => (AppColors.surface, AppColors.ink, AppColors.hairline),
      ButtonVariant.tinted => (AppColors.accentSoft, AppColors.accent, null),
      ButtonVariant.onLabel => (AppColors.onLabel, AppColors.label, null),
    };

    final content = AnimatedSwitcher(
      duration: Motion.of(context, Motion.quick),
      switchInCurve: Motion.out,
      child: loading
          ? CupertinoActivityIndicator(key: const ValueKey('l'), color: fg)
          : Row(
              key: ValueKey(label),
              mainAxisSize: MainAxisSize.min,
              children: [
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

    final box = Container(
      constraints: BoxConstraints(minHeight: height),
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: Space.sm),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: border == null ? null : Border.all(color: border, width: 1),
      ),
      child: content,
    );

    return Pressable(
      onTap: loading ? null : onPressed,
      semanticLabel: loading ? '$label, in progress' : label,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: box,
    );
  }
}

/// Small glass capsule with one icon, for toolbars (at least 44pt).
/// Set [overPhoto] where a picture is behind it instead of the window.
class IconCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final bool overPhoto;

  const IconCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.overPhoto = false,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onPressed,
      scale: 0.92,
      semanticLabel: semanticLabel,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: Glass(
        blur: overPhoto,
        borderRadius: BorderRadius.circular(Radii.pill),
        child: SizedBox(
          width: overPhoto ? 44 : 56,
          height: 44,
          child: Center(child: Icon(icon, size: 20, color: AppColors.ink)),
        ),
      ),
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
      child: Glass(borderRadius: BorderRadius.circular(radius), padding: padding, child: child),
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
    this.padding = const EdgeInsets.fromLTRB(Space.gutter, Space.xxl, Space.gutter, Space.md),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: AppText.title3()))),
          if (action != null)
            Pressable(
              onTap: onAction,
              semanticLabel: action,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.md, horizontal: Space.xs),
                  child: Text(action!, style: AppText.callout(color: AppColors.accent, weight: FontWeight.w600)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Overline header + footer frame around any grouped content (settings style).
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
              child: Semantics(header: true, child: Text(header!.toUpperCase(), style: AppText.overline())),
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
        rows.add(const Padding(padding: EdgeInsets.only(left: 56), child: Divider()));
      }
    }
    return InsetSection(
      header: header,
      footer: footer,
      gutter: gutter,
      topGap: topGap,
      child: Glass(child: Column(children: rows)),
    );
  }
}

/// Selectable capsule used for filters and style choices (44pt target).
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const ChoicePill({super.key, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      scale: 0.95,
      selected: selected,
      semanticLabel: label,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.quick),
        curve: Motion.out,
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: Space.sm),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: selected ? AppColors.ink : AppColors.hairline),
        ),
        // Factors keep the pill as wide as its label, also inside a Wrap.
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            style: AppText.subhead(color: selected ? AppColors.onInk : AppColors.ink, weight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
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
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Row(
          children: [
            for (final o in options)
              Padding(
                padding: const EdgeInsets.only(right: Space.sm),
                child: Builder(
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

/// Leading icon on a small glass tile, used in grouped rows.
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

/// Sliding segmented control with the app's type.
class AppSegmented<T extends Object> extends StatelessWidget {
  final Map<T, String> segments;
  final T value;
  final ValueChanged<T> onChanged;
  const AppSegmented({super.key, required this.segments, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        backgroundColor: AppColors.surfaceMuted,
        thumbColor: AppColors.surfaceMuted,
        padding: const EdgeInsets.all(3),
        onValueChanged: (v) {
          if (v == null) return;
          HapticFeedback.selectionClick();
          onChanged(v);
        },
        children: {
          for (final e in segments.entries)
            e.key: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                e.value,
                style: AppText.subhead(
                  color: AppColors.ink,
                  weight: e.key == value ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
        },
      ),
    );
  }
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
      suffix = Semantics(
        button: true,
        label: _hidden ? 'Show password' : 'Hide password',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _hidden = !_hidden),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(_hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                size: 20, color: AppColors.inkSecondary),
          ),
        ),
      );
    }

    final error = widget.error;
    final borderColor = error != null ? AppColors.danger : (focused ? AppColors.ink : AppColors.hairline);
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
        AnimatedContainer(
          duration: Motion.of(context, Motion.quick),
          curve: Motion.out,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: borderColor, width: focused || error != null ? 1.25 : 1),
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
                    // Keep the field and its error clear of the floating tab bar when scrolled to.
                    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 140),
                    style: AppText.body(),
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      hintStyle: AppText.body(color: AppColors.inkTertiary),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                    ),
                  ),
                ),
              ),
              if (suffix != null) suffix,
            ],
          ),
        ),
        AnimatedSize(
          duration: Motion.of(context, Motion.quick),
          curve: Motion.out,
          alignment: Alignment.topLeft,
          child: error != null
              ? ExcludeSemantics(child: FieldError(error))
              : widget.helper != null
                  ? ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.only(left: Space.xs, top: Space.xs + Space.xxs),
                        child: Text(widget.helper!, style: AppText.footnote()),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Inline error line with icon, used under fields and forms.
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
          Expanded(child: Text(message, style: AppText.footnote(color: AppColors.danger))),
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
          color: isError ? AppColors.dangerSoft : AppColors.surface,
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

// ─── Large-title page with a glass scroll-edge bar ────────────────────────────

/// iOS large-title page. The big title scrolls with content; once it's gone a
/// compact glass bar fades in at the top so content is blurred under it
/// instead of a hard divider.
class LargeTitlePage extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Replaces the large title; [title] then only shows in the collapsed bar.
  final Widget? header;
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;

  const LargeTitlePage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.header,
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
            clipBehavior: Clip.none, // lines run past the column to the window's edges
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              if (widget.onRefresh != null)
                CupertinoSliverRefreshControl(onRefresh: widget.onRefresh!),
              if (widget.header != null)
                SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.only(top: top + Space.md), child: widget.header),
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
                              Text(widget.subtitle!.toUpperCase(), style: AppText.overline()),
                            Semantics(
                              header: true,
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
          // Scroll-edge glass bar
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
                          color: AppColors.canvas.withValues(alpha: 0.55),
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
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.scrim,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.of(context, const Duration(milliseconds: 380)),
      reverseDuration: Motion.of(context, const Duration(milliseconds: 240)),
      curve: Motion.drawer,
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.solid,
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
          border: Border(top: BorderSide(color: AppColors.hairline)),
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
                  color: AppColors.inkTertiary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Flexible(child: builder(ctx)),
            ],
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
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.accentSoft,
          border: Border.all(color: AppColors.hairline),
        ),
        child: Text(_initials,
            style: AppText.title3().copyWith(fontSize: size * 0.36)),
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
            AppButton(label: actionLabel!, onPressed: onAction, expand: false, height: 44),
          ],
          if (secondaryLabel != null) ...[
            const SizedBox(height: Space.sm),
            AppButton(
              label: secondaryLabel!,
              onPressed: onSecondary,
              variant: ButtonVariant.secondary,
              expand: false,
              height: 44,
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
          color: Color.lerp(AppColors.surfaceMuted, AppColors.hairline, reduce ? 0 : _c.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}
