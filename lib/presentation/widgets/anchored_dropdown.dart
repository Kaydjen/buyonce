import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import 'card_action.dart';
import 'card_sheet.dart';

/// One option of an [AnchoredDropdown].
class AnchoredDropdownItem<T> {
  const AnchoredDropdownItem(this.value, this.label, {this.key});

  final T value;
  final String label;
  final Key? key;
}

/// A compact dropdown button that opens a floating [SheetCard] anchored to itself,
/// automatically flipping above when there is more room above than below.
class AnchoredDropdown<T> extends StatelessWidget {
  const AnchoredDropdown({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<AnchoredDropdownItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final media = MediaQuery.of(context);
    final size = media.size;
    final padding = media.padding;
    final t = context.tokens;

    final spaceBelow = (size.height - padding.bottom - 8) - rect.bottom;
    final spaceAbove = rect.top - (padding.top + 8);
    final openUp = spaceAbove > spaceBelow;

    final popupWidth = math.min(
      math.max(rect.width, 180.0),
      size.width - 2 * t.gutter,
    );
    final left = rect.left
        .clamp(t.gutter, math.max(t.gutter, size.width - t.gutter - popupWidth))
        .toDouble();
    final maxHeight = math.max(120.0, (openUp ? spaceAbove : spaceBelow) - 6);

    final picked = await showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: t.background.withValues(alpha: 0.8),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, animation, _) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return Stack(
          children: [
            Positioned(
              left: left,
              top: openUp ? null : rect.bottom + 6,
              bottom: openUp ? size.height - rect.top + 6 : null,
              width: popupWidth,
              child: FadeTransition(
                opacity: curved,
                child: ScaleTransition(
                  alignment: openUp
                      ? Alignment.bottomCenter
                      : Alignment.topCenter,
                  scale: Tween(begin: 0.85, end: 1.0).animate(curved),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxHeight),
                      child: SingleChildScrollView(
                        child: SheetCard(
                          key: const Key('anchoredDropdownMenu'),
                          children: [
                            for (final item in items)
                              ListTile(
                                key: item.key,
                                title: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: item.value == selected
                                    ? const Icon(Icons.check)
                                    : null,
                                onTap: () =>
                                    Navigator.of(dialogContext).pop(item.value),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, _, _, child) => child,
    );

    if (picked != null && picked != selected) {
      onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = BorderRadius.circular(t.radiusButton);
    final selectedLabel = items
        .firstWhere((item) => item.value == selected, orElse: () => items.first)
        .label;

    return Semantics(
      button: true,
      child: DecoratedBox(
        decoration: t.cardButtons
            ? cardPlateLook(t, BoxShape.rectangle)
            : BoxDecoration(
                color: t.surface,
                borderRadius: radius,
                border: Border.all(color: t.line, width: t.lineWidth),
              ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: radius,
            onTap: () => _open(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        selectedLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.weighted(
                          Theme.of(context).textTheme.labelLarge!
                              .copyWith(color: t.text),
                          t.titleWeight,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.keyboard_arrow_down, size: 18, color: t.muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
