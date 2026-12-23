import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../kit/deck/card_deck.dart';
import '../view_models/list/sync_state.dart';

/// Right of a card title: no connection.
class HomeSigns extends ConsumerWidget {
  const HomeSigns({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KitCardSigns(
    offline: ref.watch(offlineProvider),
    offlineLabel: context.l10n.offline,
  );
}
