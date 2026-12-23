import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_names.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_scroll_edges.dart';
import '../view_models/list/archive_view_model.dart';
import '../view_models/list/list_view_model.dart';
import 'page_shell.dart';

/// The deleted products, the latest deleted first. A tap opens the name to edit and
/// "Restore"; the product comes back not needed, on top of the list.
class ArchivePage extends ConsumerWidget {
  const ArchivePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final archived = ref.watch(archivedProductsProvider);
    final products = archived.value ?? const <Product>[];
    // Restoring checks the name against the list.
    ref.watch(listViewModelProvider);
    // The last product is restored: there is nothing left to show.
    if (archived.hasValue && products.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.of(context).pop();
        }
      });
    }
    return PageShell(
      title: context.l10n.archive,
      body: KitScrollEdges(
        surface: kit.ground,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
          child: products.isEmpty
              ? const SizedBox.shrink()
              : KitCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < products.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : Border(top: BorderSide(color: kit.divider)),
                            ),
                            child: _row(context, ref, products[i]),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, Product product) {
    final kit = context.kit;
    return KitPressable(
      key: Key('archive-${product.id}'),
      scale: 0.99,
      onTap: () => _restore(context, ref, product),
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(child: Text(product.name, style: kit.rowTitle)),
            const SizedBox(width: 12),
            Icon(Icons.undo_rounded, size: 18, color: kit.faint),
          ],
        ),
      ),
    );
  }

  Future<void> _restore(
    BuildContext context,
    WidgetRef ref,
    Product product,
  ) async {
    final l10n = context.l10n;
    final list = ref.read(listViewModelProvider.notifier);
    await showKitTextDialog(
      context,
      title: l10n.restore,
      hint: l10n.productNameHint,
      confirmLabel: l10n.restore,
      cancelLabel: l10n.cancel,
      initial: product.name,
      check: (text) async => switch (await list.restoreProduct(product, text)) {
        null => null,
        NameProblem.duplicate => l10n.nameTaken,
        NameProblem.empty => l10n.enterName,
      },
    );
  }
}
