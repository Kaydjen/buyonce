import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/presentation/kit/deck/card_deck.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/users/user_names_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_rig.dart';

/// 360 dp wide, the narrow end of phones; the text scale is set in Settings.
Future<ProviderContainer> pumpAt(
  WidgetTester tester,
  TextScaleChoice scale, {
  bool seed = true,
}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = await pumpApp(tester, seed: seed, signedIn: true);
  await container.read(settingsProvider.notifier).setTextScale(scale);
  await tester.pumpAndSettle();
  return container;
}

/// Closes the page, panel or dialog on top.
Future<void> closeTop(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void expectNoOverflow(WidgetTester tester, String where) =>
    expect(tester.takeException(), isNull, reason: where);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the scale choices are System, 130% and 150%', () {
    expect(TextScaleChoice.values.map((c) => c.factor), [null, 1.3, 1.5]);
  });

  for (final scale in TextScaleChoice.values) {
    testWidgets('screens, sheets and dialogs hold at ${scale.name}', (
      tester,
    ) async {
      final container = await pumpAt(tester, scale);
      final media = MediaQuery.of(tester.element(find.byType(Scaffold).first));
      expect(
        media.textScaler.scale(10),
        scale.factor == null ? 10 : 10 * scale.factor!,
      );
      expectNoOverflow(tester, 'plan');

      // A row with an amount and a partner's mark under a long name, and my
      // mark with the Send button.
      final repo = container.read(listRepositoryProvider);
      final products = (await repo.getProducts() as Ok<List<Product>>).value;
      await repo.setAmount(
        products.firstWhere((p) => p.id == 'seed4'),
        'me',
        const Amount(count: 99, millilitres: 99900),
      );
      await container
          .read(userNamesProvider.notifier)
          .setName('partner', 'MMMMMMMMMM');
      await repo.toggleMark('seed4', 'partner');
      await container.read(listViewModelProvider.notifier).refresh();
      await tester.pumpAndSettle();
      await tapText(tester, 'Buns');
      expectNoOverflow(tester, 'plan with marks');
      tester
          .widget<CardDeck>(find.byType(CardDeck))
          .controller!
          .animateTo(DeckSide.left);
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'all products');

      await openMenu(tester);
      expectNoOverflow(tester, 'menu');
      await closeTop(tester);

      await openGroups(tester);
      expectNoOverflow(tester, 'groups');
      for (final button in ['New group', 'Join group']) {
        await tapText(tester, button);
        expectNoOverflow(tester, button);
        await tapDialog(tester, 'Cancel');
      }
      await tapText(tester, 'Group settings');
      expectNoOverflow(tester, 'group settings');
      await closeTop(tester);
      await closeTop(tester);

      for (final entry in ['Templates', 'History']) {
        await openMenu(tester, entry);
        expectNoOverflow(tester, entry);
        await closeTop(tester);
        if (find
            .byKey(const Key('menuTile'))
            .hitTestable()
            .evaluate()
            .isEmpty) {
          await closeTop(tester);
        }
      }

      await openSettings(tester);
      expectNoOverflow(tester, 'settings');
      for (final key in ['autoSendPeriod', 'textSizeTile', 'aiTile']) {
        await tapKey(tester, key);
        expectNoOverflow(tester, key);
        await closeTop(tester);
      }
      await tester.ensureVisible(find.byKey(const Key('versionRow')));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'settings bottom');
    });

    testWidgets('a fresh install (personal list) holds at ${scale.name}', (
      tester,
    ) async {
      await pumpAt(tester, scale, seed: false);
      expect(find.byKey(const Key('menuTile')), findsOneWidget);
      expectNoOverflow(tester, 'fresh install');
    });
  }

  testWidgets('the setting is stored and replaces the phone font scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpAt(tester, TextScaleChoice.system);
    BuildContext ctx() => tester.element(find.byType(Scaffold).first);
    expect(MediaQuery.of(ctx()).textScaler.scale(10), closeTo(11, 0.01));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container
        .read(settingsProvider.notifier)
        .setTextScale(TextScaleChoice.large);
    await tester.pumpAndSettle();
    expect(MediaQuery.of(ctx()).textScaler.scale(10), closeTo(13, 0.01));
    expect(container.read(activeGroupIdProvider), isNotNull);
  });
}
