import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'deck/deck_models.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

class KitMenuItem<T> {
  const KitMenuItem({
    required this.value,
    required this.icon,
    required this.label,
  });

  final T value;
  final KitIcons icon;
  final String label;
}

/// The floating card of actions above a row, at the finger. Returns the chosen
/// value, or null; a tap outside only closes it.
Future<T?> showKitRowMenu<T>(
  BuildContext context, {
  required RowMenuAnchor anchor,
  required List<KitMenuItem<T>> items,
}) => Navigator.of(context).push(
  _KitRowMenuRoute<T>(
    anchor: anchor,
    items: items,
    dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  ),
);

class _KitRowMenuRoute<T> extends PopupRoute<T> {
  _KitRowMenuRoute({
    required this.anchor,
    required this.items,
    required this.dismissLabel,
  });

  /// The finger that opened the menu is still settling: taps outside are ignored
  /// this long.
  static const _guard = Duration(milliseconds: 300);

  final RowMenuAnchor anchor;
  final List<KitMenuItem<T>> items;
  final String dismissLabel;
  final _since = Stopwatch()..start();

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String get barrierLabel => dismissLabel;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final kit = context.kit;
    final media = MediaQuery.of(context);
    // Where this route lies on the screen: the anchor is in global coordinates.
    final box = Navigator.of(context).context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;
    final x = anchor.x - origin.dx;
    final rowTop = anchor.rowTop - origin.dy;

    final scale = media.textScaler.scale(1).clamp(1.0, 1.5);
    final itemWidth = math.min(
      math.max(62.0 * (1 + (scale - 1) * 0.6), _widestLabel(context) + 18),
      (size.width - 20 - 14 - 5 * (items.length - 1)) / items.length,
    );
    final width = items.length * itemWidth + 5 * (items.length - 1) + 14;
    final left = (x - width / 2)
        .clamp(10.0, math.max(10.0, size.width - width - 10))
        .toDouble();
    final pivot = Alignment(
      ((x - left) / width * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      1,
    );
    final move = animation.drive(
      CurveTween(curve: const Cubic(0.22, 1, 0.36, 1)),
    );

    final card = Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: kit.panel,
        borderRadius: BorderRadius.circular(KitRadius.menu),
        border: Border.all(color: kit.cardBorder),
        boxShadow: kit.floatShadow,
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, item) in items.indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              SizedBox(width: itemWidth, child: _button(context, item)),
            ],
          ],
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: dismissLabel,
            button: true,
            onTap: () => Navigator.of(context).pop(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () {
                if (_since.elapsed >= _guard) Navigator.of(context).pop();
              },
            ),
          ),
        ),
        // Above the row, and never above the top of the screen.
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _Above(
              left: left,
              bottom: rowTop - 8,
              minTop: math.max(10, media.padding.top),
            ),
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: const Interval(0, 190 / 240),
              ),
              child: AnimatedBuilder(
                animation: move,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, 10 * (1 - move.value)),
                  child: Transform.scale(
                    scale: 0.92 + 0.08 * move.value,
                    alignment: pivot,
                    child: child,
                  ),
                ),
                child: Semantics(
                  scopesRoute: true,
                  explicitChildNodes: true,
                  child: Material(type: MaterialType.transparency, child: card),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  double _widestLabel(BuildContext context) {
    var widest = 0.0;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: context.kit.menuLabel),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  Widget _button(BuildContext context, KitMenuItem<T> item) {
    final kit = context.kit;
    return KitPressable(
      scale: 0.95,
      onTap: () => Navigator.of(context).pop(item.value),
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
        decoration: BoxDecoration(
          color: pressed ? kit.chip : kit.raised,
          borderRadius: BorderRadius.circular(KitRadius.menuButton),
          border: Border.all(color: kit.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KitIcon(item.icon, size: 22, color: kit.ink),
            const SizedBox(height: 5),
            // One line: a long word shrinks rather than breaks.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(item.label, maxLines: 1, style: kit.menuLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _Above extends SingleChildLayoutDelegate {
  const _Above({
    required this.left,
    required this.bottom,
    required this.minTop,
  });

  final double left;
  final double bottom;
  final double minTop;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(left, math.max(minTop, bottom - childSize.height));

  @override
  bool shouldRelayout(_Above old) =>
      old.left != left || old.bottom != bottom || old.minTop != minTop;
}
