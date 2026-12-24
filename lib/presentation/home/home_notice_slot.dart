import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../kit/deck/card_deck.dart';
import '../kit/kit_notice.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/users/user_names_view_model.dart';
import 'home_layout.dart';
import 'home_notice.dart';
import 'plan_seen.dart';

/// Above the bottom row: the app's own short messages; without one, over `All
/// products`, the note of news in the plan.
class HomeNoticeSlot extends ConsumerWidget {
  const HomeNoticeSlot({super.key, required this.controller});

  final DeckController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(homeNoticeProvider);
    final async = ref.watch(listViewModelProvider);
    final state = async.isLoading ? null : async.value;
    final groupId = ref.watch(activeGroupIdProvider);
    final list = state == null ? null : '${state.userId}.$groupId';
    final seen = ref.watch(planSeenProvider.select((all) => all[list]));
    final names = ref.watch(userNamesProvider).value ?? const {};
    // Turning to the other card rebuilds this slot only.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final onPlan = controller.side == DeckSide.right;
        if (list != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            final seenNotifier = ref.read(planSeenProvider.notifier);
            seenNotifier.load(list);
            // A page over the screen hides the plan.
            if (onPlan && (ModalRoute.isCurrentOf(context) ?? true)) {
              seenNotifier.see(list, {
                for (final e in newsEvents(state!)) e.key,
              });
            }
          });
        }
        KitNotice? notice;
        if (own != null) {
          notice = KitNotice(
            text: own.text,
            actionLabel: own.actionLabel,
            onAction: own.actionLabel == null
                ? null
                : ref.read(homeNoticeProvider.notifier).act,
          );
        } else if (!onPlan && state != null && seen != null) {
          final news = homeNews(state, seen);
          if (news != null) {
            notice = _newsNote(context, news, names);
          }
        }
        return Stack(children: [KitNoticeSlot(notice: notice)]);
      },
    );
  }

  KitNotice _newsNote(
    BuildContext context,
    HomeNews news,
    Map<String, String> names,
  ) {
    final l10n = context.l10n;
    final who = [for (final id in news.userIds) names[id] ?? ''].join(', ');
    return KitNotice(
      text: switch (news.kind) {
        NewsKind.asks => l10n.groupAsksToBuy(news.userIds.length, who),
        NewsKind.asksOnSale => l10n.groupAsksOnSale(news.userIds.length, who),
        NewsKind.own => l10n.groupOwnText(who, news.text ?? ''),
        NewsKind.missed => l10n.groupDidNotBuy(who),
        NewsKind.willBuy => l10n.groupWillBuy(who),
        NewsKind.bought => l10n.stripBought(who),
      },
      subtitle: news.names.join(', '),
      onTap: () => controller.animateTo(DeckSide.right),
    );
  }
}
