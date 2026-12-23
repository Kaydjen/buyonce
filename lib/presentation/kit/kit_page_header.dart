import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

/// The top of a full screen: a back tile and the title. It leaves the status bar
/// to the caller's `SafeArea`.
class KitPageHeader extends StatelessWidget {
  const KitPageHeader({
    super.key,
    required this.title,
    required this.backLabel,
    this.onBack,
    this.trailing,
  });

  final String title;
  final String backLabel;

  /// By default the route is left.
  final VoidCallback? onBack;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Padding(
      // The 44 px target around the 40 px tile takes 2 px of the padding.
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
      child: Row(
        children: [
          KitPressable(
            label: backLabel,
            scale: 0.94,
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
            builder: (context, pressed) => SizedBox.square(
              dimension: KitSize.target,
              child: Center(
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: pressed ? kit.pressedRaised : kit.raised,
                    borderRadius: BorderRadius.circular(KitRadius.back),
                    border: Border.all(color: kit.cardBorder),
                    boxShadow: kit.backShadow,
                  ),
                  child: KitIcon(
                    KitIcons.back,
                    size: 20,
                    stroke: 2.1,
                    color: kit.ink,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: kit.pageTitle),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
