import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/theme/kit_tokens.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../view_models/capture/result_sheet_view_model.dart';
import 'amount_card.dart';

/// One product of the result sheet: the name, "New", the printed line and the
/// amount. A swipe to the left skips it, to the right selects it; a tap opens its
/// card. A locked row and one with an open question are not swiped.
class SheetRowTile extends StatefulWidget {
  const SheetRowTile({
    super.key,
    required this.view,
    required this.onTap,
    required this.onSelect,
    required this.onAnswer,
    this.partner,
    this.toCatalog = false,
  });

  final SheetRowView view;
  final VoidCallback onTap;
  final ValueChanged<bool> onSelect;
  final ValueChanged<bool> onAnswer;

  /// The name of the partner who has marked the product.
  final String? partner;
  final bool toCatalog;

  @override
  State<SheetRowTile> createState() => _SheetRowTileState();
}

class _SheetRowTileState extends State<SheetRowTile> {
  static const _threshold = 72.0;

  double _drag = 0;

  bool get _locked => widget.view.lockedBy != null;
  bool get _swipes => !_locked && !widget.view.line.asking;

  /// The one direction that changes something.
  double get _sign => widget.view.selected ? -1 : 1;

  void _end() {
    final far = _drag.abs() >= _threshold;
    setState(() => _drag = 0);
    if (far) widget.onSelect(!widget.view.selected);
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    final view = widget.view;
    final line = view.line;
    final amount = amountLabel(l10n, line.amount);
    final printed = line.source.printed;
    final note = _locked
        ? l10n.markedBy(widget.partner ?? '')
        : widget.toCatalog && view.inList && !view.selected
        ? l10n.inTheList
        : null;
    // Larger text puts the amount under the name, which then has the whole row.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: line.name,
                    children: [
                      if (view.isNew && !line.asking)
                        TextSpan(text: '  ${l10n.newMark}', style: kit.note),
                    ],
                  ),
                  style: _locked
                      ? kit.rowTitle.copyWith(color: kit.lockedText)
                      : kit.rowTitle,
                ),
              ),
              if (amount.isNotEmpty && !stacked) ...[
                const SizedBox(width: 8),
                Text(amount, style: kit.amount),
              ],
            ],
          ),
          if (amount.isNotEmpty && stacked) Text(amount, style: kit.amount),
          if (printed != null && printed.isNotEmpty)
            Text(
              printed,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: kit.note,
            ),
          if (note != null) Text(note, style: kit.note),
          if (line.asking && !_locked)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(
                    l10n.receiptIsThisYour(line.source.match!),
                    style: kit.body,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      KitButton(
                        label: l10n.answerNo,
                        style: KitButtonStyle.card,
                        onTap: () => widget.onAnswer(false),
                      ),
                      KitButton(
                        label: l10n.receiptYes,
                        style: KitButtonStyle.card,
                        onTap: () => widget.onAnswer(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final row = Semantics(
      container: true,
      button: !_locked,
      customSemanticsActions: _swipes
          ? {
              CustomSemanticsAction(
                label: view.selected ? l10n.skip : l10n.selectProduct,
              ): () =>
                  widget.onSelect(!view.selected),
            }
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _locked ? null : widget.onTap,
        onHorizontalDragUpdate: _swipes
            ? (d) => setState(() {
                final next = (_drag + d.delta.dx) * _sign;
                _drag = next < 0 ? 0 : next * _sign;
              })
            : null,
        onHorizontalDragEnd: _swipes ? (_) => _end() : null,
        onHorizontalDragCancel: _swipes
            ? () => setState(() => _drag = 0)
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KitSize.row),
          child: Align(heightFactor: 1, child: content),
        ),
      ),
    );
    return Transform.translate(offset: Offset(_drag, 0), child: row);
  }
}
