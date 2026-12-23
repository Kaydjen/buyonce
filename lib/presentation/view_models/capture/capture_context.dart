import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/receipt_alias_repository.dart';
import '../../../domain/models/amount.dart';
import '../groups/groups_view_model.dart';
import '../list/list_view_model.dart';

/// The "New product" card a reading was started from: what is found goes to the
/// catalog only, and leaving without adding returns to the card as it was.
class NewProductDraft {
  const NewProductDraft({this.name = '', this.amount = Amount.none});

  final String name;
  final Amount amount;
}

/// The product names a reading is told, the ones that matter most first.
List<String> captureCatalog(Ref ref) {
  final list = ref.read(listViewModelProvider).value;
  if (list == null) return const [];
  final planned = [
    for (final p in list.products)
      if (p.planned) p,
  ];
  final rest = [
    for (final p in list.products)
      if (!p.planned) p,
  ]..sort((a, b) => b.usage.compareTo(a.usage));
  return [
    for (final p in [...planned, ...rest]) p.name,
  ];
}

/// What the group has confirmed before: a printed receipt line and the name of the
/// product it stood for.
Future<Map<String, String>> captureAliases(Ref ref) async {
  final groupId = ref.read(activeGroupIdProvider);
  final list = ref.read(listViewModelProvider).value;
  if (groupId == null || list == null) return const {};
  final stored = await ref.read(receiptAliasRepositoryProvider).load(groupId);
  final names = {for (final p in list.products) p.id: p.name};
  return {
    for (final e in stored.entries)
      if (names[e.value] != null) e.key: names[e.value]!,
  };
}
