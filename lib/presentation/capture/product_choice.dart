import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_switches.dart';
import '../view_models/capture/result_sheet_view_model.dart';
import 'amount_card.dart';

/// The names a product can have, "Enter my own" under them, and its amount; used by
/// the sheet of one product and by the card of a row.
class ProductChoice extends StatelessWidget {
  const ProductChoice({
    super.key,
    required this.view,
    required this.isNew,
    required this.model,
  });

  final SheetRowView view;

  /// Whether a name is not a product of the list yet.
  final bool Function(String name) isNew;
  final ResultSheetViewModel model;

  Future<void> _enterName(BuildContext context) async {
    final l10n = context.l10n;
    await showKitTextDialog(
      context,
      title: l10n.enterMyOwn,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
      check: (text) {
        if (text.isEmpty) return l10n.enterName;
        return model.enterName(view.index, text) ? null : l10n.nameTaken;
      },
    );
  }

  Future<void> _editAmount(BuildContext context) async {
    final amount = await showAmountCard(context, initial: view.line.amount);
    if (amount != null) model.setAmount(view.index, amount);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final line = view.line;
    final amount = amountLabel(l10n, line.amount);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitTrackSwitch<String>(
          axis: Axis.vertical,
          segments: [
            for (final name in line.names)
              KitSegment(
                value: name,
                label: name,
                note: isNew(name) ? l10n.newMark : null,
              ),
          ],
          selected: line.asking ? null : line.name,
          onChanged: (name) => model.choose(view.index, name),
          quietLabel: l10n.enterMyOwn,
          onQuiet: () => _enterName(context),
        ),
        const SizedBox(height: 10),
        KitValueRow(
          title: l10n.amount,
          value: amount.isEmpty ? l10n.notSet : amount,
          empty: amount.isEmpty,
          stacked: MediaQuery.textScalerOf(context).scale(10) > 13,
          onTap: () => _editAmount(context),
        ),
      ],
    );
  }
}
