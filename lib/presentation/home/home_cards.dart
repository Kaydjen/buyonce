import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/product.dart';
import '../../l10n/l10n.dart';
import '../capture/amount_card.dart';
import '../kit/deck/card_deck.dart';
import 'home_layout.dart';

/// What the rows and headings of the cards can do.
class HomeCardActions {
  const HomeCardActions({
    required this.onAmount,
    required this.onPhoto,
    required this.onHideBought,
  });

  final void Function(Product product) onAmount;
  final void Function(Product product) onPhoto;
  final VoidCallback onHideBought;
}

DeckRow _row(
  BuildContext context,
  HomeRow row,
  String group,
  HomeCardActions actions,
) {
  final l10n = context.l10n;
  final product = row.product;
  final amount = amountLabel(l10n, row.amount);
  return DeckRow(
    id: product.id,
    group: group,
    canSwipe: !row.locked,
    canLift: !row.locked,
    builder: (_) => KitDeckRow(
      title: product.name,
      amount: amount.isEmpty ? null : amount,
      onAmountTap: row.locked ? null : () => actions.onAmount(product),
      hasPhoto: product.hasPhoto,
      photoLabel: l10n.photoTooltip,
      onPhotoTap: product.hasPhoto ? () => actions.onPhoto(product) : null,
      checked: row.marked,
      checkedLabel: l10n.rowMarked,
      locked: row.locked,
    ),
  );
}

List<DeckEntry> allProductEntries(
  BuildContext context,
  HomeLayout layout,
  HomeCardActions actions,
) => [for (final row in layout.all) _row(context, row, 'all', actions)];

/// The name in bold, the rest of the sentence after it; a colon stays with the name.
(String?, String) _split(String sentence, String name) {
  if (!sentence.startsWith(name)) return (null, sentence);
  final rest = sentence.substring(name.length);
  return rest.startsWith(':')
      ? ('$name:', rest.substring(1).trim())
      : (name, rest.trim());
}

List<DeckEntry> planEntries(
  BuildContext context,
  HomeLayout layout,
  String Function(String userId) nameOf,
  HomeCardActions actions,
) {
  final l10n = context.l10n;
  final entries = <DeckEntry>[];
  DeckHeading heading(
    String id,
    String sentence, {
    String name = '',
    String? body,
    String? action,
    VoidCallback? onAction,
  }) {
    final first = entries.isEmpty;
    final (bold, rest) = name.isEmpty
        ? (null, sentence)
        : _split(sentence, name);
    return DeckHeading(
      id: id,
      builder: (_) => KitGroupHeading(
        name: bold,
        title: rest,
        body: body,
        actionLabel: action,
        onAction: onAction,
        first: first,
      ),
    );
  }

  for (final strip in layout.strips) {
    final bought = strip.kind == StripKind.bought;
    final name = strip.kind == StripKind.mine ? '' : nameOf(strip.userId);
    entries.add(
      heading(
        'strip:${strip.kind.name}:${strip.userId}',
        switch (strip.kind) {
          StripKind.bought => l10n.stripBought(name),
          StripKind.marked => l10n.stripMarked(name),
          StripKind.mine => l10n.stripYouMarked,
        },
        name: name,
        body: strip.names.join(', '),
        action: bought ? l10n.hide : null,
        onAction: bought ? actions.onHideBought : null,
      ),
    );
  }
  for (final group in layout.groups) {
    if (layout.grouped) {
      final names = group.userIds.map(nameOf).join(', ');
      final sentence = switch (group.kind) {
        PlanGroupKind.asks => l10n.groupAsksToBuy(group.userIds.length, names),
        PlanGroupKind.asksOnSale => l10n.groupAsksOnSale(
          group.userIds.length,
          names,
        ),
        PlanGroupKind.own => l10n.groupOwnText(names, group.text!),
        PlanGroupKind.missed => l10n.groupDidNotBuy(names),
        PlanGroupKind.willBuy => l10n.groupWillBuy(names),
        PlanGroupKind.youWillBuy => l10n.groupYouWillBuy,
        PlanGroupKind.stillToBuy => l10n.groupStillToBuy,
      };
      entries.add(heading('group:${group.key}', sentence, name: names));
    }
    for (final row in group.rows) {
      entries.add(_row(context, row, group.key, actions));
    }
  }
  return entries;
}

/// The one muted line of a card with nothing to list.
class HomeEmpty extends StatelessWidget {
  const HomeEmpty(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: context.kit.sign),
          if (action case final action?) ...[
            const SizedBox(height: 12),
            action,
          ],
        ],
      ),
    ),
  );
}
