import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

enum KitPanelSide {
  /// Grows out of the bottom left corner, above the menu tile.
  corner,

  /// Full width over the bottom edge.
  centre,
}

/// Shows a floating panel over a scrim. A tap on the scrim and the system back
/// close it; the panel pops with whatever `Navigator.pop` is given.
Future<T?> showKitPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  KitPanelSide side = KitPanelSide.corner,
}) => Navigator.of(context).push(
  _KitPanelRoute<T>(
    builder: builder,
    side: side,
    scrim: context.kit.scrim,
    dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  ),
);

class _KitPanelRoute<T> extends PopupRoute<T> {
  _KitPanelRoute({
    required this.builder,
    required this.side,
    required this.scrim,
    required this.dismissLabel,
  });

  final WidgetBuilder builder;
  final KitPanelSide side;
  final Color scrim;
  final String dismissLabel;

  @override
  Color get barrierColor => scrim;

  @override
  bool get barrierDismissible => true;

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
    final corner = side == KitPanelSide.corner;
    // The corner panel grows with its labels: longer words in another language must
    // not break inside its buttons.
    final widest = media.size.width - 32;
    final width = corner
        ? BoxConstraints(
            minWidth: (widest - 32).clamp(0.0, 276.0),
            maxWidth: widest,
          )
        : BoxConstraints.tightFor(width: widest);
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 190 / 240, curve: Curves.easeOut),
    );
    final move = animation.drive(
      CurveTween(curve: const Cubic(0.22, 1, 0.36, 1)),
    );
    final from = corner ? const Offset(-20, 14) : const Offset(0, 18);
    final fromScale = corner ? 0.92 : 0.96;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        24 + media.padding.top,
        16,
        16 + media.padding.bottom + media.viewInsets.bottom,
      ),
      child: Align(
        alignment: corner ? Alignment.bottomLeft : Alignment.bottomCenter,
        child: AnimatedBuilder(
          animation: move,
          builder: (context, child) {
            final left = 1 - move.value;
            return Transform.translate(
              offset: from * left,
              child: Transform.scale(
                scale: 1 - (1 - fromScale) * left,
                alignment: corner ? Alignment.bottomLeft : Alignment.center,
                child: child,
              ),
            );
          },
          child: FadeTransition(
            opacity: fade,
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              child: Container(
                constraints: width,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: kit.panel,
                  borderRadius: BorderRadius.circular(KitRadius.panel),
                  boxShadow: kit.floatShadow,
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(KitRadius.panel),
                  border: Border.all(color: kit.cardBorder),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: corner
                        ? IntrinsicWidth(child: Builder(builder: builder))
                        : Builder(builder: builder),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The title row of a panel with its way out.
class KitPanelHeader extends StatelessWidget {
  const KitPanelHeader({
    super.key,
    required this.title,
    required this.buttonLabel,
    this.close = false,
    this.onPressed,
  });

  final String title;

  /// Semantics label of the back or close button.
  final String buttonLabel;

  /// A cross instead of the back chevron.
  final bool close;

  /// What the button does; by default it leaves the panel.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    // The visible square hangs at the top left of a larger target, so the title
    // row stays as low as the square while the finger gets 44 pixels.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KitSize.target),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 40, bottom: 10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(title, style: kit.panelTitle),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: KitPressable(
              label: buttonLabel,
              onTap: onPressed ?? () => Navigator.of(context).maybePop(),
              builder: (context, pressed) => SizedBox.square(
                dimension: KitSize.target,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pressed ? kit.pressed : null,
                      borderRadius: BorderRadius.circular(KitRadius.panelBack),
                    ),
                    child: KitIcon(
                      close ? KitIcons.close : KitIcons.back,
                      size: 19,
                      color: kit.ink,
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
