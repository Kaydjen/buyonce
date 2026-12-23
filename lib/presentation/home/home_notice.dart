import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One short message above the bottom row; with [actionLabel] it carries a button
/// (Undo, Buy too).
@immutable
class HomeNotice {
  const HomeNotice(
    this.text, {
    this.actionLabel,
    this.onAction,
    this.duration = const Duration(milliseconds: 2200),
  }) : assert((actionLabel == null) == (onAction == null));

  /// How long an offer with a button stays.
  static const offerDuration = Duration(milliseconds: 4500);

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
}

/// The message shown now; null most of the time. A new one replaces the old one.
final homeNoticeProvider = NotifierProvider<HomeNotices, HomeNotice?>(
  HomeNotices.new,
);

class HomeNotices extends Notifier<HomeNotice?> {
  Timer? _timer;

  @override
  HomeNotice? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(HomeNotice notice) {
    _timer?.cancel();
    state = notice;
    _timer = Timer(notice.duration, hide);
  }

  void hide() {
    _timer?.cancel();
    _timer = null;
    state = null;
  }

  /// The button of the shown message: the message goes first, so the action may show
  /// its own.
  void act() {
    final action = state?.onAction;
    hide();
    action?.call();
  }
}
