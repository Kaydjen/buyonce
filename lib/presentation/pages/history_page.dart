import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/amount.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_scroll_edges.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/history/history_days.dart';
import '../view_models/history/history_view_model.dart';
import '../view_models/session/session.dart';
import '../view_models/users/user_names_view_model.dart';
import '../widgets/amount_text.dart';
import '../widgets/money_text.dart';
import 'page_shell.dart';

/// "2 pcs", "500 g", "2 × 1.5 kg".
String historyAmount(BuildContext context, Amount amount) =>
    amount.count > 1 && measureText(context, amount).isEmpty
    ? context.l10n.piecesShort(amount.count)
    : amountText(context, amount);

/// What was bought, by day. Your own purchases carry no name; other members' do.
class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final history = ref.watch(historyViewModelProvider);
    final me = ref.watch(currentUserIdProvider);
    final activeId = ref.watch(activeGroupIdProvider);
    final offset =
        ref
            .watch(groupsViewModelProvider)
            .value
            ?.where((g) => g.id == activeId)
            .firstOrNull
            ?.utcOffset ??
        DateTime.now().timeZoneOffset;
    return PageShell(
      title: l10n.history,
      body: switch (history) {
        AsyncData(:final value) when value.isEmpty => PageMessage(
          l10n.noPurchasesYet,
        ),
        AsyncData(:final value) => _Days(
          days: groupByDay(
            value,
            offset,
            DateTime.now(),
            locale: Localizations.localeOf(context).toString(),
            today: l10n.today,
            yesterday: l10n.yesterday,
          ),
          me: me,
          offset: offset,
        ),
        AsyncError() => PageMessage(
          l10n.failedToLoad,
          action: KitButton(
            label: l10n.retry,
            style: KitButtonStyle.card,
            onTap: () => ref.invalidate(historyViewModelProvider),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Days extends StatelessWidget {
  const _Days({required this.days, required this.me, required this.offset});

  final List<HistoryDay> days;
  final String me;
  final Duration offset;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitScrollEdges(
      surface: kit.ground,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (context, index) {
          final day = days[index];
          return KitCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 15, 20, 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: kit.borderSoft)),
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(day.label, style: kit.panelTitle),
                  ),
                ),
                for (var i = 0; i < day.purchases.length; i++) ...[
                  if (i > 0) _line(kit),
                  _PurchaseRow(
                    purchase: day.purchases[i],
                    own: day.purchases[i].userId == me,
                    offset: offset,
                  ),
                ],
                for (final trip in day.trips) _TripFooter(trip: trip),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _line(KitTokens kit) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: ColoredBox(color: kit.divider, child: const SizedBox(height: 1)),
  );
}

class _PurchaseRow extends ConsumerWidget {
  const _PurchaseRow({
    required this.purchase,
    required this.own,
    required this.offset,
  });

  final Purchase purchase;
  final bool own;
  final Duration offset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final amount = historyAmount(context, purchase.amount);
    final time = timeLabel(purchase.markedAt, offset);
    final stamp = own
        ? time
        : '${context.l10n.userLabel(ref.watch(userNameProvider(purchase.userId)))} · $time';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(purchase.productName, style: kit.rowTitle),
                if (amount.isNotEmpty) Text(amount, style: kit.note),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (purchase.price case final price?)
                  Text(
                    moneyText(context, price),
                    textAlign: TextAlign.end,
                    style: kit.panelRow,
                  ),
                Text(stamp, textAlign: TextAlign.end, style: kit.note),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the trip was, what it came to and what it saved. Shown only for facts that
/// are known: a total needs a price on every line.
class _TripFooter extends StatelessWidget {
  const _TripFooter({required this.trip});

  final TripSummary trip;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 13, 20, 14),
      decoration: BoxDecoration(
        color: kit.panel,
        border: Border(top: BorderSide(color: kit.borderSoft)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trip.store != null || trip.total != null)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  trip.store ?? context.l10n.historyTotal,
                  style: kit.fieldValue,
                ),
                if (trip.total case final total?)
                  Text(moneyText(context, total), style: kit.fieldValue),
              ],
            ),
          if (trip.saved case final saved?)
            Text(
              context.l10n.historySaved(moneyText(context, saved)),
              style: kit.note,
            ),
        ],
      ),
    );
  }
}
