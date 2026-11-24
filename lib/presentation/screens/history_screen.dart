import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_tokens.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/l10n.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/history/history_days.dart';
import '../view_models/history/history_view_model.dart';
import '../view_models/session/session.dart';
import '../view_models/users/user_names_view_model.dart';
import '../widgets/edge_fade.dart';
import '../widgets/amount_text.dart';
import '../widgets/load_failed.dart';
import '../widgets/money_text.dart';
import '../widgets/titled_card.dart';

/// What was bought, by day and with the time of the mark. Your own purchases carry no
/// name; other members' purchases do.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.history)),
      body: switch (history) {
        AsyncData(:final value) when value.isEmpty => Center(
          child: Text(
            context.l10n.noPurchasesYet,
            style: TextStyle(color: context.tokens.muted),
          ),
        ),
        AsyncData(:final value) => EdgeFade(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.tokens.gutter,
              context.tokens.listTopPadding,
              context.tokens.gutter,
              24,
            ),
            children: [
              for (final day in groupByDay(
                value,
                offset,
                DateTime.now(),
                locale: Localizations.localeOf(context).toString(),
                today: context.l10n.today,
                yesterday: context.l10n.yesterday,
              )) ...[
                TitledCard(
                  title: day.label,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Column(
                    children: [
                      for (final p in day.purchases)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.productName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge,
                                    ),
                                    if (amountText(
                                      context,
                                      p.amount,
                                    ).isNotEmpty)
                                      Text(
                                        amountText(context, p.amount),
                                        style: TextStyle(
                                          color: context.tokens.muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width * 0.5,
                                ),
                                child: Text(
                                  [
                                    if (p.price != null)
                                      moneyText(context, p.price!),
                                    p.userId == me
                                        ? timeLabel(p.markedAt, offset)
                                        : '${ref.watch(userNameProvider(p.userId))}  '
                                              '${timeLabel(p.markedAt, offset)}',
                                  ].join('  '),
                                  textAlign: TextAlign.end,
                                  style: TextStyle(color: context.tokens.muted),
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (final trip in day.trips) _TripFooter(trip: trip),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ],
          ),
        ),
        AsyncError() => LoadFailed(
          onRetry: () => ref.invalidate(historyViewModelProvider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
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
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.titleMedium;
    final muted = TextStyle(color: tokens.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trip.store != null || trip.total != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    trip.store ?? context.l10n.historyTotal,
                    style: style,
                  ),
                ),
                if (trip.total != null) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                    ),
                    child: Text(
                      moneyText(context, trip.total!),
                      textAlign: TextAlign.end,
                      style: style,
                    ),
                  ),
                ],
              ],
            ),
          if (trip.saved != null)
            Text(
              context.l10n.historySaved(moneyText(context, trip.saved!)),
              style: muted,
            ),
        ],
      ),
    );
  }
}
