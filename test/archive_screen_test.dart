import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_rig.dart';

Future<Product> _product(WidgetTester tester, String name) async {
  final repo = containerOf(tester).read(listRepositoryProvider);
  return ((await repo.getProducts()) as Ok<List<Product>>).value.firstWhere(
    (p) => p.name == name,
  );
}

Future<void> _delete(WidgetTester tester, String name) async {
  final product = await _product(tester, name);
  await containerOf(tester)
      .read(listViewModelProvider.notifier)
      .deleteProduct(product);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the archive lists the latest deleted first', (tester) async {
    await pumpApp(tester);
    await openMenu(tester);
    expect(find.text('Archive'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await _delete(tester, 'Bread');
    await tester.pump(const Duration(milliseconds: 20));
    await _delete(tester, 'Eggs');
    await openMenu(tester, 'Archive');
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Eggs'), lessThan(top('Bread')));
  });

  testWidgets(
    'a tap asks for the name; Restore brings the product to the top, not needed',
    (tester) async {
      await pumpApp(tester);
      await _delete(tester, 'Milk'); // a needed product
      await _delete(tester, 'Bread');
      await openMenu(tester, 'Archive');
      await tapText(tester, 'Bread');
      expect(tester.widget<TextField>(dialogField).controller!.text, 'Bread');

      await enterInDialog(tester, 'Rye bread');
      await tapDialog(tester, 'Restore');
      expect(dialogField, findsNothing);
      // Still in the archive: Milk is left, Bread is gone from it.
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Bread'), findsNothing);
      expect(find.text('Rye bread'), findsNothing);

      final restored = await _product(tester, 'Rye bread');
      final eggs = await _product(tester, 'Eggs');
      expect(restored.planned, isFalse);
      expect(restored.position, lessThan(eggs.position), reason: 'on top');
    },
  );

  testWidgets('a name a product of the list has is refused', (tester) async {
    await pumpApp(tester);
    await _delete(tester, 'Bread');
    await openMenu(tester, 'Archive');
    await tapText(tester, 'Bread');
    await enterInDialog(tester, 'eggs');
    await tapDialog(tester, 'Restore');
    expect(find.text('Already in the list'), findsOneWidget);
    expect(dialogField, findsOneWidget);
  });

  testWidgets('restoring the last product closes the archive', (tester) async {
    await pumpApp(tester);
    await _delete(tester, 'Bread');
    await openMenu(tester, 'Archive');
    await tapText(tester, 'Bread');
    await tapDialog(tester, 'Restore');
    expect(find.byKey(const Key('menuTile')), findsOneWidget);
  });
}
