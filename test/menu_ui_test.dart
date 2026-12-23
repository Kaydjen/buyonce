import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/group.dart';
import 'package:buyonce/domain/models/plan.dart';
import 'package:buyonce/presentation/home/home_notice.dart';
import 'package:buyonce/presentation/kit/kit_buttons.dart';
import 'package:buyonce/presentation/menu/menu_panel.dart';
import 'package:buyonce/presentation/menu/templates_sheet.dart';
import 'package:buyonce/presentation/pages/archive_page.dart';
import 'package:buyonce/presentation/pages/group_settings_page.dart';
import 'package:buyonce/presentation/pages/history_page.dart';
import 'package:buyonce/presentation/pages/settings_page.dart';
import 'package:buyonce/presentation/screens/list_screen.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/session/session.dart';
import 'package:buyonce/presentation/view_models/templates/templates_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'groups_ui_test.dart' show containerOf, pumpApp;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester) async {
  showMenuPanel(tester.element(find.byType(ListScreen)));
  await tester.pumpAndSettle();
}

/// The menu button that names the shown group.
Finder _groupButton(WidgetTester tester) {
  final container = containerOf(tester);
  final id = container.read(activeGroupIdProvider);
  final name = container
      .read(groupsViewModelProvider)
      .requireValue
      .firstWhere((g) => g.id == id)
      .name;
  return find.widgetWithText(KitButton, name);
}

List<Plan> _templates(WidgetTester tester) => orderTemplates(
  containerOf(tester).read(listViewModelProvider).requireValue.plans,
  const [],
);

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// The templates sheet with a second, newer template made from the recent purchase.
Future<void> _openTwoTemplates(WidgetTester tester) async {
  await pumpApp(tester);
  await _openMenu(tester);
  await _tap(tester, find.text('Templates'));
  await _tap(tester, find.text('+ Add template'));
  await _tap(tester, find.textContaining('Bread, Eggs, Cheese'));
}

const _newer = 'Bread, Eggs, Cheese';
const _older = 'Milk, Frozen vegetables, Salad, Buns';

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  group('templates order', () {
    Plan plan(String id, int age, {bool pinned = true}) => Plan(
      id: id,
      groupId: 'g',
      productIds: [id],
      createdAt: DateTime(2026, 1, 20 - age),
      pinned: pinned,
    );

    test('unknown ids come first, then the kept order', () {
      final plans = [plan('a', 3), plan('b', 2), plan('c', 1, pinned: false)];
      expect(
        [
          for (final p in orderTemplates(plans, ['a', 'gone'])) p.id,
        ],
        ['b', 'a'],
      );
    });

    test('the current plan is not a recent purchase', () {
      final plans = [plan('a', 2), plan('b', 1), plan('c', 3)];
      expect(
        [
          for (final p in recentPurchases(plans, {'b'})) p.id,
        ],
        ['a', 'c'],
      );
    });
  });

  testWidgets('every menu entry opens', (tester) async {
    await pumpApp(tester);

    for (final (entry, shown) in [
      ('Templates', _older),
      ('Sort', 'Alphabetical'),
    ]) {
      await _openMenu(tester);
      await _tap(tester, find.text(entry));
      expect(find.text(shown), findsOneWidget, reason: entry);
      // One tap back to the menu.
      await _tap(
        tester,
        find.byWidgetPredicate(
          (w) => w is KitPressable && w.label == 'Back to menu',
        ),
      );
      expect(find.text('History'), findsOneWidget, reason: entry);
      await _back(tester);
    }

    for (final (entry, page) in [
      ('Settings', SettingsPage),
      ('History', HistoryPage),
    ]) {
      await _openMenu(tester);
      await _tap(tester, find.text(entry));
      expect(find.byType(page), findsOneWidget, reason: entry);
      await _back(tester);
    }

    // The Archive is offered only while something is deleted.
    await _openMenu(tester);
    expect(find.text('Archive'), findsNothing);
    await _back(tester);
    final container = containerOf(tester);
    final product = container
        .read(listViewModelProvider)
        .requireValue
        .products
        .first;
    await container.read(listViewModelProvider.notifier).deleteProduct(product);
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await _openMenu(tester);
    await _tap(tester, find.text('Archive'));
    expect(find.byType(ArchivePage), findsOneWidget);
    expect(find.byKey(Key('archive-${product.id}')), findsOneWidget);
  });

  testWidgets('the Groups card switches the group and opens its settings', (
    tester,
  ) async {
    await pumpApp(tester);
    final container = containerOf(tester);

    container
        .read(selectedGroupIdProvider.notifier)
        .select(personalGroupId('me'));
    await tester.pumpAndSettle();
    await _openMenu(tester);
    await _tap(tester, _groupButton(tester));
    expect(find.text('New group'), findsOneWidget);
    expect(find.text('Join group'), findsOneWidget);
    expect(find.text('Group settings'), findsNothing);
    await _tap(tester, find.text('Work'));
    expect(container.read(activeGroupIdProvider), 'work');

    await _openMenu(tester);
    await _tap(tester, _groupButton(tester));
    await _tap(tester, find.text('Group settings'));
    expect(find.byType(GroupSettingsPage), findsOneWidget);
    expect(find.text('WORK0001'), findsOneWidget);
    for (final key in ['renameGroup', 'deleteGroup', 'leaveGroup']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(const Key('remove-partner')), findsOneWidget);
  });

  testWidgets('a tap on a template adds its products to the plan', (
    tester,
  ) async {
    // The older template is in the plan already, so the newer one is tapped.
    await _openTwoTemplates(tester);
    final container = containerOf(tester);
    final before = container
        .read(listViewModelProvider)
        .requireValue
        .toBuy
        .length;

    await tester.tap(find.text(_newer));
    await tester.pump(const Duration(milliseconds: 500));

    final added =
        container.read(listViewModelProvider).requireValue.toBuy.length -
        before;
    expect(added, greaterThan(0));
    expect(container.read(homeNoticeProvider)?.text, 'Added: $added');
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a purchase becomes a template on top, once', (tester) async {
    await _openTwoTemplates(tester);
    expect(_templates(tester), hasLength(2));
    expect(_top(tester, _newer), lessThan(_top(tester, _older)));

    await _tap(tester, find.text('+ Add template'));
    expect(find.textContaining('In templates'), findsWidgets);
  });

  testWidgets('holding a row drags it to a new place', (tester) async {
    await _openTwoTemplates(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_older)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveTo(tester.getCenter(find.text(_newer)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_top(tester, _older), lessThan(_top(tester, _newer)));

    // The order is kept for the next visit.
    await _back(tester);
    showTemplatesSheet(tester.element(find.byType(ListScreen)));
    await tester.pumpAndSettle();
    expect(_top(tester, _older), lessThan(_top(tester, _newer)));
  });

  testWidgets('a swipe deletes and Undo puts the row back', (tester) async {
    await _openTwoTemplates(tester);

    await tester.drag(find.text(_newer), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text(_newer), findsNothing);
    expect(_templates(tester), hasLength(1));

    await _tap(tester, find.text('Undo'));
    expect(_templates(tester), hasLength(2));
    expect(_top(tester, _newer), lessThan(_top(tester, _older)));
  });

  testWidgets('dropping a row on Delete removes it; Undo lasts 4.5 s', (
    tester,
  ) async {
    await _openTwoTemplates(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_older)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('deleteZone'))));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_templates(tester), hasLength(1));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 4600));
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('Settings lists every setting; Google is not offered', (
    tester,
  ) async {
    await pumpApp(tester);
    await _openMenu(tester);
    await _tap(tester, find.text('Settings'));

    for (final key in [
      'autoSendSwitch',
      'autoSendPeriod',
      'themeTile',
      'languageTile',
      'textSizeTile',
      'aiTile',
      'accountName',
      'signOut',
      'deleteAccount',
      'debugShowLogin',
      'versionRow',
      'licensesRow',
      'styleRow',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }

    await tester.ensureVisible(find.byKey(const Key('aiTile')));
    await _tap(tester, find.byKey(const Key('aiTile')));
    expect(find.text('Groq'), findsWidgets);
    expect(find.text('Cloudflare'), findsWidgets);
    expect(find.text(AiProvider.google.displayName), findsNothing);
    expect(find.byKey(const Key('aiModelRow')), findsOneWidget);
    expect(find.byKey(const Key('apiKeyRow')), findsOneWidget);
    await _tap(tester, find.text('Cloudflare').last);
    expect(find.byKey(const Key('accountIdRow')), findsOneWidget);
  });

  testWidgets('pages and panels fit a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester);
    containerOf(tester).read(selectedGroupIdProvider.notifier).select('work');
    await tester.pumpAndSettle();

    for (final entry in ['Templates', 'Sort']) {
      await _openMenu(tester);
      await _tap(tester, find.text(entry));
      await _back(tester);
    }
    await _openMenu(tester);
    await _tap(tester, _groupButton(tester));
    await tester.ensureVisible(find.text('Group settings'));
    await _tap(tester, find.text('Group settings'));
    expect(find.byType(GroupSettingsPage), findsOneWidget);
    await _back(tester);
    for (final entry in ['Settings', 'History']) {
      await _openMenu(tester);
      await tester.ensureVisible(find.text(entry));
      await _tap(tester, find.text(entry));
      if (entry == 'Settings') {
        for (final key in [
          'themeTile',
          'languageTile',
          'textSizeTile',
          'aiTile',
        ]) {
          await tester.ensureVisible(find.byKey(Key(key)));
          await _tap(tester, find.byKey(Key(key)));
          await _back(tester);
        }
      }
      await _back(tester);
    }
  });
}
