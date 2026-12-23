import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/sort_key.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_choice_row.dart';
import '../kit/kit_panel.dart';
import '../view_models/list/list_view_model.dart';

/// Sorts the list once. True: back to the menu.
Future<bool> showSortCard(BuildContext context) async =>
    await showKitPanel<bool>(
      context,
      side: KitPanelSide.centre,
      builder: (_) => const _SortCard(),
    ) ??
    false;

class _SortCard extends ConsumerWidget {
  const _SortCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    ref.watch(listViewModelProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitPanelHeader(
          title: l10n.sort,
          buttonLabel: l10n.backToMenu,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        KitChoiceCard(
          children: [
            for (final key in SortKey.values)
              KitChoiceRow(
                label: switch (key) {
                  SortKey.alphabet => l10n.sortAlphabetical,
                  SortKey.frequency => l10n.sortFrequent,
                  SortKey.recent => l10n.sortRecent,
                },
                // Sorting is an action, not a lasting mode: nothing is checked.
                checked: false,
                onTap: () {
                  ref.read(listViewModelProvider.notifier).sortBy(key);
                  Navigator.of(context).pop(false);
                },
              ),
          ],
        ),
      ],
    );
  }
}
