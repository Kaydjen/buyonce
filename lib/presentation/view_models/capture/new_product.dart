import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/amount.dart';
import '../../../domain/models/product_names.dart';
import '../../../domain/models/sheet.dart';
import '../list/list_view_model.dart';

enum NewProductError { noName, taken, inPlan, notSaved }

/// Adds the one product of the "New product" card to the catalog, not to the plan.
/// Null when it was added.
final addNewProductProvider = Provider(
  (ref) => (String raw, Amount amount) async {
    final products =
        ref.read(listViewModelProvider).value?.products ?? const [];
    final name = ProductNames.normalize(raw);
    if (name.isEmpty) return NewProductError.noName;
    final same = products.where((p) => ProductNames.same(p.name, name));
    if (same.isNotEmpty) {
      return same.any((p) => p.planned)
          ? NewProductError.inPlan
          : NewProductError.taken;
    }
    final result = await ref.read(listViewModelProvider.notifier).applySheet([
      SheetRow(name: name, amount: amount),
    ], target: SheetTarget.catalog);
    return result == null ? NewProductError.notSaved : null;
  },
);
