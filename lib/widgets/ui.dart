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

// ─── Liquid Glass ─────────────────────────────────────────────────────────────

/// A translucent, refractive surface. Content behind it is blurred and
/// saturated; a bright rim and a soft top highlight read as light catching the
/// edge of the material. With Increase Contrast on, it turns near-solid.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final double blur;

  /// `onDark` = sitting over a sky/photo; uses a smoky tint so white text on it
  /// keeps >= 4.5:1, and a white rim.
  final bool onDark;
  final bool shadow;

  const Glass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(Radii.lg)),
    this.padding = EdgeInsets.zero,
    this.blur = 24,
    this.onDark = false,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final fill = highContrast
        ? (onDark ? const Color(0xE6202632) : const Color(0xF7FFFFFF))
        : (onDark ? Colors.black.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.68));
    final rim = onDark ? Colors.white.withValues(alpha: 0.32) : Colors.white.withValues(alpha: 0.9);
    final outerHairline = onDark ? Colors.black.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.07);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: outerHairline, width: 0.5),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: onDark ? 0.18 : 0.08),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: borderRadius,
              border: Border.all(color: rim, width: 0.75),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Colors.white.withValues(alpha: onDark ? 0.14 : 0.35), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: child,
          ),
        ),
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

enum ButtonVariant { primary, secondary, tinted, destructive, glass }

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
      ButtonVariant.primary => (AppColors.ink, Colors.white, null),
      ButtonVariant.secondary => (AppColors.surface, AppColors.ink, AppColors.hairline),
      ButtonVariant.tinted => (AppColors.accentSoft, AppColors.accent, null),
      ButtonVariant.destructive => (const Color(0xFFF9E3E1), AppColors.danger, null),
      ButtonVariant.glass => (Colors.white.withValues(alpha: 0.2), Colors.white, Colors.white.withValues(alpha: 0.35)),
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
      child: variant == ButtonVariant.glass
          ? ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: box),
            )
          : box,
    );
  }
}

/// Circular icon button for toolbars (44pt hit target).
class IconCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final bool onDark;
  final bool filled;

  const IconCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.onDark = false,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : (onDark ? Colors.white : AppColors.ink);
    final inner = SizedBox(
      width: 44,
      height: 44,
      child: Center(child: Icon(icon, size: 20, color: fg)),
    );
    return Pressable(
      onTap: onPressed,
      scale: 0.92,
      semanticLabel: semanticLabel,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: filled
          ? DecoratedBox(
              decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
              child: inner,
            )
          : Glass(
              onDark: onDark,
              borderRadius: BorderRadius.circular(Radii.pill),
              blur: 18,
              shadow: false,
              child: inner,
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
    final card = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.hairline, width: 0.5),
        boxShadow: const [
          BoxShadow(color: Color(0x08000000), blurRadius: 2, offset: Offset(0, 1)),
          BoxShadow(color: Color(0x0A000000), blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: child,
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
        crossAxisAlignment: CrossAxisAlignment.end,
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
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: AppColors.hairline, width: 0.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: rows),
      ),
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
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: selected ? AppColors.ink : AppColors.hairline),
        ),
        child: Text(
          label,
          style: AppText.subhead(color: selected ? Colors.white : AppColors.ink, weight: FontWeight.w600),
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
                child: ChoicePill(
                  label: o,
                  selected: o == value,
                  onTap: () {
                    if (o == value) return;
                    HapticFeedback.selectionClick();
                    onChanged(o);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Leading tinted icon tile used in grouped rows.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  const IconTile(this.icon, {super.key, this.color = AppColors.accent});

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.tile)),
        child: Icon(icon, size: 17, color: Colors.white),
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
        activeTrackColor: AppColors.success,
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
        thumbColor: AppColors.surface,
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
          color: color.withValues(alpha: 0.08),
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
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;

  const LargeTitlePage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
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
      value: SystemUiOverlayStyle.dark,
      child: Stack(
        children: [
          ContentWidth(
            child: CustomScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              if (widget.onRefresh != null)
                CupertinoSliverRefreshControl(onRefresh: widget.onRefresh!),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Space.gutter, top + 14, Space.md, Space.sm),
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
                          color: AppColors.canvas.withValues(alpha: 0.72),
                          border: Border(
                            bottom: BorderSide(color: Colors.black.withValues(alpha: 0.06), width: 0.5),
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
          color: AppColors.canvas,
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
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFD9774F), AppColors.accent],
          ),
        ),
        child: Text(_initials,
            style: AppText.title3(color: Colors.white).copyWith(fontSize: size * 0.36)),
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
          color: Color.lerp(AppColors.surfaceMuted, const Color(0xFFF6F4F0), reduce ? 0 : _c.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}
