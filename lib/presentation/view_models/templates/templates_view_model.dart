import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../data/repositories/settings_repository.dart';
import '../../../domain/models/plan.dart';
import '../groups/groups_view_model.dart';
import '../list/list_view_model.dart';

/// Whether [plan] holds exactly the products [ids].
bool sameProducts(Plan plan, Set<String> ids) =>
    plan.productIds.length == ids.length &&
    plan.productIds.toSet().containsAll(ids);

/// The templates among [plans] in the user's [order]; those the order does not know
/// (made elsewhere) come first, the newest on top.
List<Plan> orderTemplates(List<Plan> plans, List<String> order) {
  final templates = plans.where((p) => p.pinned).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final byId = {for (final p in templates) p.id: p};
  final known = order.toSet();
  return [
    for (final p in templates)
      if (!known.contains(p.id)) p,
    for (final id in order) ?byId[id],
  ];
}

/// The purchases a template can be made from: the newest first, without the one that
/// is the current plan.
List<Plan> recentPurchases(
  List<Plan> plans,
  Set<String> current, {
  int limit = 10,
}) =>
    (plans.where((p) => !sameProducts(p, current)).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
        .take(limit)
        .toList();

/// "Today", "Yesterday" or "12 Dec" in the group's zone.
String purchaseDayLabel(
  DateTime at,
  Duration utcOffset,
  DateTime now, {
  required String locale,
  required String today,
  required String yesterday,
}) {
  DateTime dayOf(DateTime time) {
    final t = time.toUtc().add(utcOffset);
    return DateTime.utc(t.year, t.month, t.day);
  }

  final day = dayOf(at);
  return switch (dayOf(now).difference(day).inDays) {
    0 => today,
    1 => yesterday,
    _ => DateFormat('d MMM', locale).format(day),
  };
}

@immutable
class TemplatesState {
  const TemplatesState({
    this.order = const [],
    this.deleted,
    this.deletedAt = 0,
  });

  final List<String> order;

  /// The template deleted a moment ago: its row offers Undo, at [deletedAt].
  final Plan? deleted;
  final int deletedAt;
}

/// The order of the templates (kept on this phone) and the offer to take a delete
/// back.
class TemplatesViewModel extends Notifier<TemplatesState> {
  static const undoTime = Duration(milliseconds: 4500);

  Timer? _timer;
  String? _groupId;

  @override
  TemplatesState build() {
    ref.onDispose(() => _timer?.cancel());
    final groupId = ref.watch(activeGroupIdProvider);
    _groupId = groupId;
    if (groupId != null) _load(groupId);
    return const TemplatesState();
  }

  Future<void> _load(String groupId) async {
    final order = await ref
        .read(settingsRepositoryProvider)
        .loadTemplateOrder(groupId);
    if (!ref.mounted || _groupId != groupId) return;
    state = TemplatesState(
      order: order,
      deleted: state.deleted,
      deletedAt: state.deletedAt,
    );
  }

  Future<void> _keepOrder(List<String> order) async {
    state = TemplatesState(
      order: order,
      deleted: state.deleted,
      deletedAt: state.deletedAt,
    );
    final groupId = _groupId;
    if (groupId == null) return;
    await ref
        .read(settingsRepositoryProvider)
        .saveTemplateOrder(groupId, order);
  }

  /// The ids of the listed templates after a drag.
  Future<void> reorder(List<String> ids) {
    final next = [...ids];
    // A row waiting for Undo keeps its place.
    if (state.deleted case final gone?) {
      next.insert(state.deletedAt.clamp(0, next.length), gone.id);
    }
    return _keepOrder(next);
  }

  /// [shown] are the ids listed before the delete.
  Future<void> delete(Plan plan, List<String> shown) async {
    _timer?.cancel();
    final at = shown.indexOf(plan.id);
    state = TemplatesState(order: shown, deleted: plan, deletedAt: at);
    _timer = Timer(undoTime, _forget);
    final list = ref.read(listViewModelProvider.notifier);
    await _keepOrder(shown);
    await list.deletePlan(plan);
  }

  void _forget() => state = TemplatesState(order: state.order);

  Future<void> undo() async {
    final plan = state.deleted;
    if (plan == null) return;
    _timer?.cancel();
    final list = ref.read(listViewModelProvider.notifier);
    _forget();
    await list.restorePlan(plan);
  }

  /// Makes [productIds] a template on top of [shown], the ids listed now. Returns its
  /// id, or null when it could not be saved.
  Future<String?> add(List<String> productIds, List<String> shown) async {
    final id = await ref
        .read(listViewModelProvider.notifier)
        .saveTemplate(productIds);
    if (id == null || !ref.mounted) return null;
    await _keepOrder([
      id,
      for (final other in shown)
        if (other != id) other,
    ]);
    return id;
  }
}

final templatesViewModelProvider =
    NotifierProvider.autoDispose<TemplatesViewModel, TemplatesState>(
      TemplatesViewModel.new,
    );
