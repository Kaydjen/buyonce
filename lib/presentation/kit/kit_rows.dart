import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

/// A white card with the kit's rim and shadow.
class KitCard extends StatelessWidget {
  const KitCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = KitRadius.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: kit.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: kit.cardBorder),
        boxShadow: kit.cardShadow,
      ),
      child: child,
    );
  }
}

/// A short value on a grey lozenge; [empty] greys a placeholder.
class KitPill extends StatelessWidget {
  const KitPill(this.text, {super.key, this.empty = false});

  final String text;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: kit.chip,
        borderRadius: BorderRadius.circular(KitRadius.pill),
        border: Border.all(color: kit.border),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: empty ? kit.pillText.copyWith(color: kit.muted) : kit.pillText,
      ),
    );
  }
}

/// A raised row that opens an editor: title, the current value, a chevron.
/// With [stacked] the value stands under a small title instead of in a pill.
class KitValueRow extends StatelessWidget {
  const KitValueRow({
    super.key,
    required this.title,
    required this.value,
    required this.onTap,
    this.empty = false,
    this.stacked = false,
  });

  final String title;
  final String value;
  final VoidCallback? onTap;
  final bool empty;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      onTap: onTap,
      scale: 0.985,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: KitSize.fab),
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        decoration: BoxDecoration(
          color: pressed ? kit.pressedRaised : kit.raised,
          borderRadius: BorderRadius.circular(KitRadius.rows),
          border: Border.all(color: kit.border),
          boxShadow: kit.valueShadow,
        ),
        child: Row(
          children: [
            if (stacked)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: kit.fieldLabel),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: empty
                          ? kit.fieldValue.copyWith(color: kit.muted)
                          : kit.fieldValue,
                    ),
                  ],
                ),
              )
            else ...[
              Expanded(child: Text(title, style: kit.valueTitle)),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: KitPill(value, empty: empty),
              ),
            ],
            const SizedBox(width: 8),
            KitIcon(KitIcons.chevron, size: 16, color: kit.faint),
          ],
        ),
      ),
    );
  }
}
