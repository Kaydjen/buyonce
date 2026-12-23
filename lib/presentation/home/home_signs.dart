import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../kit/deck/card_deck.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/list/sync_state.dart';

/// Right of a card title: the time left until my marks are sent by themselves,
/// and no connection.
class HomeSigns extends ConsumerStatefulWidget {
  const HomeSigns({super.key});

  @override
  ConsumerState<HomeSigns> createState() => _HomeSignsState();
}

class _HomeSignsState extends ConsumerState<HomeSigns> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final at = ref.watch(
      listViewModelProvider.select(
        (a) => (a.value?.hasUnsent ?? false) ? a.value!.autoSendAt : null,
      ),
    );
    if (at == null) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
    final left = at?.difference(DateTime.now());
    final String? timer;
    if (left == null || left.isNegative) {
      timer = null;
    } else if (left.inSeconds < 60) {
      timer = l10n.secondsShort(left.inSeconds);
    } else {
      // Rounded up: a fresh hour reads as 60 minutes, not 59.
      timer = l10n.minutesShort((left.inSeconds / 60).ceil());
    }
    return KitCardSigns(
      timer: timer,
      timerLabel: l10n.autoSend,
      offline: ref.watch(offlineProvider),
      offlineLabel: l10n.offline,
    );
  }
}
