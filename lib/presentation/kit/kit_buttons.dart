import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_icons.dart';

/// The press feedback of the kit: the shape shrinks a little and may change its
/// plate. [builder] draws the shape for the given press state.
class KitPressable extends StatefulWidget {
  const KitPressable({
    super.key,
    required this.builder,
    this.onTap,
    this.label,
    this.scale = 0.96,
    this.selected,
  });

  final Widget Function(BuildContext context, bool pressed) builder;
  final VoidCallback? onTap;

  /// Semantics label; without one the texts inside are read.
  final String? label;

  final double scale;
  final bool? selected;

  @override
  State<KitPressable> createState() => _KitPressableState();
}

class _KitPressableState extends State<KitPressable> {
  var _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final detector = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: enabled ? (_) => _press(true) : null,
      onTapUp: enabled ? (_) => _press(false) : null,
      onTapCancel: enabled ? () => _press(false) : null,
      excludeFromSemantics: true,
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: widget.builder(context, _pressed),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        container: true,
        button: true,
        enabled: enabled,
        selected: widget.selected,
        label: widget.label,
        onTap: widget.onTap,
        child: widget.label == null
            ? detector
            : ExcludeSemantics(child: detector),
      ),
    );
  }
}

/// A square of [extent] with an icon: a quiet tile, a raised white one, or the
/// large round square of the bottom row.
class KitTile extends StatelessWidget {
  const KitTile({
    super.key,
    required this.child,
    required this.label,
    this.onTap,
    this.raised = false,
    this.dot = false,
    this.dimmed = false,
  }) : extent = KitSize.tile,
       radius = KitRadius.tile,
       _fab = false;

  const KitTile.fab({
    super.key,
    required this.child,
    required this.label,
    this.onTap,
    this.dot = false,
    this.dimmed = false,
  }) : extent = KitSize.fab,
       radius = KitRadius.fab,
       raised = true,
       _fab = true;

  /// Usually a [KitIcon].
  final Widget child;
  final String label;
  final VoidCallback? onTap;

  /// White with a shadow, instead of the flat quiet plate.
  final bool raised;

  /// The small accent mark in the top right corner.
  final bool dot;

  /// Faded while something else owns the row (voice recording).
  final bool dimmed;

  final double extent;
  final double radius;
  final bool _fab;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Opacity(
      opacity: dimmed ? 0.35 : 1,
      child: KitPressable(
        onTap: onTap,
        label: label,
        scale: _fab ? 0.94 : 0.93,
        builder: (context, pressed) => Container(
          width: extent,
          height: extent,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: raised || pressed ? kit.raised : kit.soft,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: raised ? kit.cardBorder : kit.borderSoft),
            boxShadow: _fab ? kit.fabShadow : (raised ? kit.valueShadow : null),
          ),
          child: Stack(
            children: [
              Center(
                child: IconTheme.merge(
                  data: IconThemeData(color: kit.ink),
                  child: child,
                ),
              ),
              if (dot)
                const Positioned(top: 6, right: 6, child: KitDot(size: 8)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The accent mark: the only use of the accent besides an active icon.
class KitDot extends StatelessWidget {
  const KitDot({super.key, this.size = 7, this.label});

  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.kit.accent,
        shape: BoxShape.circle,
      ),
    ),
  );
}

enum KitButtonStyle {
  /// Text only (dialog actions).
  plain,

  /// Text only and quieter (a destructive side action).
  quiet,

  /// White and raised (the confirming dialog action).
  raised,

  /// A white card button of a panel.
  card,

  /// A small quiet button of a panel.
  ghost,

  /// The wide main button of a panel.
  large,
}

class KitButton extends StatelessWidget {
  const KitButton({
    super.key,
    required this.label,
    required this.onTap,
    this.style = KitButtonStyle.plain,
    this.icon,
    this.dot = false,
    this.tight = false,
  });

  final String label;
  final VoidCallback? onTap;
  final KitButtonStyle style;
  final KitIcons? icon;

  /// Less room at the sides, for a row with many buttons.
  final bool tight;

  /// An unread mark at the end of the text. It takes no width: a label that fits
  /// without it fits with it.
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final (text, radius, padding, minHeight, iconSize) = switch (style) {
      KitButtonStyle.plain => (
        kit.dialogButton,
        KitRadius.dialogButton,
        const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        KitSize.target,
        18.0,
      ),
      KitButtonStyle.quiet => (
        kit.dialogButton.copyWith(color: kit.muted),
        KitRadius.dialogButton,
        const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        KitSize.target,
        18.0,
      ),
      KitButtonStyle.raised => (
        kit.confirmButton,
        KitRadius.dialogButton,
        const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        KitSize.target,
        18.0,
      ),
      KitButtonStyle.card => (
        kit.panelButton,
        KitRadius.button,
        const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        KitSize.target,
        18.0,
      ),
      KitButtonStyle.ghost => (
        kit.ghostButton,
        KitRadius.ghost,
        const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        KitSize.target,
        16.0,
      ),
      KitButtonStyle.large => (
        kit.largeButton,
        KitRadius.templates,
        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        52.0,
        18.0,
      ),
    };
    final (fill, border, shadow) = switch (style) {
      KitButtonStyle.raised => (kit.raised, kit.cardBorder, kit.confirmShadow),
      KitButtonStyle.card => (kit.raised, kit.borderSoft, kit.quietShadow),
      KitButtonStyle.large => (kit.raised, kit.border, kit.templatesShadow),
      _ => (null, null, null),
    };
    return KitPressable(
      onTap: onTap,
      scale: fill == null ? 0.96 : 0.97,
      builder: (context, pressed) => Container(
        constraints: BoxConstraints(minHeight: minHeight),
        padding: tight ? padding.copyWith(left: 8, right: 8) : padding,
        decoration: BoxDecoration(
          color: pressed
              ? (fill == null ? kit.pressed : kit.pressedRaised)
              : fill,
          borderRadius: BorderRadius.circular(radius),
          border: border == null ? null : Border.all(color: border),
          boxShadow: shadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon case final icon?) ...[
              KitIcon(icon, size: iconSize, color: kit.inkSoft),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Text(label, style: text, textAlign: TextAlign.center),
                  if (dot)
                    const Positioned(top: -2, right: -8, child: KitDot()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
