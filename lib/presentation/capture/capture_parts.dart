import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import '../../l10n/l10n.dart';

/// Three dots that take turns while something is being read.
class BusyDots extends StatefulWidget {
  const BusyDots({super.key, required this.color});

  final Color color;

  @override
  State<BusyDots> createState() => _BusyDotsState();
}

class _BusyDotsState extends State<BusyDots>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _turn,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Opacity(
              opacity: (_turn.value * 3).floor() % 3 == i ? 1 : 0.35,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// How long to wait for a limit, in the largest unit that reads well.
String waitLabel(AppLocalizations l10n, Duration wait) => wait.inSeconds < 60
    ? l10n.secondsShort(wait.inSeconds < 1 ? 1 : wait.inSeconds)
    : l10n.minutesShort((wait.inSeconds / 60).ceil());

/// The soft shadowed panel the capture sheets and cards float on.
BoxDecoration floatingPanel(BuildContext context, {double? radius}) {
  final kit = context.kit;
  return BoxDecoration(
    color: kit.panel,
    borderRadius: BorderRadius.circular(radius ?? KitRadius.panel),
    border: Border.all(color: kit.cardBorder),
    boxShadow: kit.dialogShadow,
  );
}
