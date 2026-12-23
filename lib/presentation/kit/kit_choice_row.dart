import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

/// The white card that holds the options of one choice.
class KitChoiceCard extends StatelessWidget {
  const KitChoiceCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: kit.card,
        borderRadius: BorderRadius.circular(KitRadius.rows),
        border: Border.all(color: kit.cardBorder),
        boxShadow: kit.quietShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: children,
      ),
    );
  }
}

/// One option: the chosen one stands on a grey plate with a thin check.
class KitChoiceRow extends StatelessWidget {
  const KitChoiceRow({
    super.key,
    required this.label,
    required this.checked,
    required this.onTap,
    this.unread,
    this.textScaler,
  });

  final String label;
  final bool checked;
  final VoidCallback? onTap;

  /// Semantics label of the unread dot; null shows no dot.
  final String? unread;

  /// Draws the label at its own size (the text size options).
  final TextScaler? textScaler;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      onTap: onTap,
      selected: checked,
      scale: 0.985,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: KitSize.target),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: checked ? kit.soft : (pressed ? kit.pressed : null),
          borderRadius: BorderRadius.circular(KitRadius.row),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textScaler: textScaler,
                style: checked
                    ? kit.fieldValue
                    : kit.choice.copyWith(color: kit.ink),
              ),
            ),
            if (unread case final unread?) ...[
              const SizedBox(width: 8),
              KitDot(label: unread),
            ],
            if (checked) ...[
              const SizedBox(width: 10),
              KitIcon(KitIcons.check, size: 16, stroke: 2.2, color: kit.ink),
            ],
          ],
        ),
      ),
    );
  }
}
