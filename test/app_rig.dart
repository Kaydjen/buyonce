import 'package:buyonce/data/services/in_memory_account_service.dart';
import 'package:buyonce/data/services/in_memory_group_service.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/data/services/in_memory_user_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/kit/kit_buttons.dart';
import 'package:buyonce/presentation/kit/kit_dialog.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app on the main screen; [seed] false starts like a release build. [signedIn]
/// keeps the account and the names of the debug data either way.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  bool seed = true,
  InMemoryAccountService? accounts,
  bool? signedIn,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inMemoryListServiceProvider.overrideWithValue(
          InMemoryListService(seed: seed),
        ),
        inMemoryGroupServiceProvider.overrideWithValue(
          InMemoryGroupService(seed: seed),
        ),
        inMemoryUserServiceProvider.overrideWithValue(
          InMemoryUserService(seed: signedIn ?? seed),
        ),
        inMemoryAccountServiceProvider.overrideWithValue(
          accounts ?? InMemoryAccountService(seed: signedIn ?? seed),
        ),
      ],
      child: const BuyOnceApp(),
    ),
  );
  await tester.pumpAndSettle();
  return containerOf(tester);
}

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) =>
    tapAndSettle(tester, find.text(text));

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

/// Opens the menu and, when given, one of its entries.
Future<void> openMenu(WidgetTester tester, [String? entry]) async {
  await tapAndSettle(tester, find.byKey(const Key('menuTile')));
  if (entry == null) return;
  await tester.ensureVisible(find.text(entry));
  await tester.pumpAndSettle();
  await tapText(tester, entry);
}

Future<void> openSettings(WidgetTester tester) => openMenu(tester, 'Settings');

/// The name of the shown group, as the menu writes it.
String shownGroup(WidgetTester tester) {
  final container = containerOf(tester);
  final id = container.read(activeGroupIdProvider);
  return container
      .read(groupsViewModelProvider)
      .requireValue
      .firstWhere((g) => g.id == id)
      .name;
}

Future<void> openGroups(WidgetTester tester) async {
  await openMenu(tester, shownGroup(tester));
}

Future<void> openGroupSettings(WidgetTester tester) async {
  await openGroups(tester);
  await tapText(tester, 'Group settings');
}

Finder get dialogField => find.descendant(
  of: find.byType(KitDialog),
  matching: find.byType(TextField),
);

/// A button of the open dialog; the same words may sit on the screen behind it.
Future<void> tapDialog(WidgetTester tester, String text) => tapAndSettle(
  tester,
  find.descendant(
    of: find.byType(KitDialog),
    matching: find.widgetWithText(KitButton, text),
  ),
);

Future<void> enterInDialog(WidgetTester tester, String text) async {
  await tester.enterText(dialogField, text);
  await tester.pumpAndSettle();
}
