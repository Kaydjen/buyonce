import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/home/home_screen.dart';
import 'package:buyonce/presentation/kit/deck/card_deck.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_rig.dart' show openGroups, tapText;

Future<void> pumpApp(
  WidgetTester tester, {
  Size size = const Size(390, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
  await tester.pumpAndSettle();
}

ListRepository repoOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HomeScreen)))
        .read(listRepositoryProvider);

Future<Product> productOf(WidgetTester tester, String name) async =>
    ((await repoOf(tester).getProducts()) as Ok<List<Product>>).value
        .firstWhere((p) => p.name == name);

DeckController deckOf(WidgetTester tester) =>
    tester.widget<CardDeck>(find.byType(CardDeck)).controller!;

Future<void> turn(WidgetTester tester, DeckSide side) async {
  deckOf(tester).animateTo(side);
  await tester.pumpAndSettle();
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The app with idle trips sent after ten minutes.
Future<void> pumpIdleApp(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        autoNotifyDelayProvider.overrideWithValue(const Duration(minutes: 10)),
      ],
      child: const BuyOnceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the plan; a swipe moves a product both ways', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(deckOf(tester).side, DeckSide.right);
    expect(tester.getCenter(find.byKey(const Key('captureMic'))).dy, 750);

    await tester.drag(find.text('Milk'), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect((await productOf(tester, 'Milk')).planned, isFalse);

    await turn(tester, DeckSide.left);
    await tester.drag(find.text('Bread'), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect((await productOf(tester, 'Bread')).planned, isTrue);
  });

  testWidgets('a tap marks, and the arrow sends what is bought', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byKey(const Key('sendIdleIcon')), findsOneWidget);

    await tapAndSettle(tester, find.text('Milk'));
    expect(find.byKey(const Key('sendIcon')), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('sendTile')));
    expect(find.byKey(const Key('sendIdleIcon')), findsOneWidget);
    expect((await productOf(tester, 'Milk')).planned, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an idle trip is sent after the pause from my last mark', (
    tester,
  ) async {
    await pumpIdleApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await tester.pump(const Duration(minutes: 9));

    // A new mark restarts the countdown.
    await tapAndSettle(tester, find.text('Buns'));
    await tester.pump(const Duration(minutes: 9));
    expect(find.byKey(const Key('sendIcon')), findsOneWidget);

    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sendIdleIcon')), findsOneWidget);
    expect((await productOf(tester, 'Buns')).planned, isFalse);
  });

  testWidgets('removing the last mark stops the idle timer', (tester) async {
    await pumpIdleApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await tapAndSettle(tester, find.text('Milk'));
    await tester.pump(const Duration(minutes: 11));
    final notices = await repoOf(tester).getNotices('partner');
    expect((notices as Ok).value, isEmpty);
  });

  testWidgets('the idle trip of a group is sent while another one is shown', (
    tester,
  ) async {
    await pumpIdleApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await openGroups(tester);
    await tapText(tester, 'Mom');
    await tester.pump(const Duration(minutes: 11));
    await openGroups(tester);
    await tapText(tester, 'Home');
    expect(find.byKey(const Key('sendIdleIcon')), findsOneWidget);
    expect((await productOf(tester, 'Milk')).planned, isFalse);
  });

  testWidgets('a held row can be moved to another place', (tester) async {
    await pumpApp(tester);
    final before = await productOf(tester, 'Milk');
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Milk')),
    );
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      (await productOf(tester, 'Milk')).position,
      greaterThan(before.position),
    );
  });

  testWidgets('what the partner took is locked until Buy too', (tester) async {
    await pumpApp(tester);
    final milk = await productOf(tester, 'Milk');
    await repoOf(tester).toggleMark(milk.id, 'partner');
    await tester.pumpAndSettle();
    await turn(tester, DeckSide.left);

    final row = find.text('Milk').hitTestable();
    await tester.drag(row, const Offset(150, 0));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, row);
    expect(find.text('Buy too'), findsOneWidget);
    expect(find.byKey(const Key('sendIdleIcon')), findsOneWidget);

    await tapAndSettle(tester, find.text('Buy too'));
    expect(find.byKey(const Key('sendIcon')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the send button pops when the bell turns into the arrow', (
    tester,
  ) async {
    await pumpApp(tester);
    await turn(tester, DeckSide.left);
    await tester.drag(find.text('Bread'), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    await turn(tester, DeckSide.right);

    await tester.tap(find.text('Milk'));
    var largest = 0.0;
    var grownFrames = 0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final scale = tester
          .widget<ScaleTransition>(
            find
                .ancestor(
                  of: find.byKey(const Key('sendTile')),
                  matching: find.byType(ScaleTransition),
                )
                .first,
          )
          .scale
          .value;
      if (scale > largest) largest = scale;
      if (scale > 1.05) grownFrames++;
    }
    expect(find.byKey(const Key('sendIcon')), findsOneWidget);
    expect(largest, greaterThan(1.1));
    // Long enough to be seen.
    expect(grownFrames, greaterThan(6));
  });

  testWidgets('the plus of All products stays while the plan is in front', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(deckOf(tester).side, DeckSide.right);
    final plus = find.byType(KitCardAction);
    expect(plus, findsOneWidget);
    expect(
      find.ancestor(of: plus, matching: find.byType(Visibility)),
      findsNothing,
    );
    // On the back card it only turns the deck.
    await tester.tapAt(tester.getCenter(plus));
    await tester.pumpAndSettle();
    expect(deckOf(tester).side, DeckSide.left);
    expect(find.text('New product'), findsNothing);
  });

  testWidgets('the bell tells the group about what was added', (tester) async {
    await pumpApp(tester);
    await turn(tester, DeckSide.left);
    await tester.drag(find.text('Bread'), const Offset(150, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const Key('sendTile')));
    expect(find.text('Tell the group'), findsOneWidget);
    await tapAndSettle(tester, find.text('Send'));

    expect((await productOf(tester, 'Bread')).say!.kind, SayKind.ask);
    expect(find.byKey(const Key('bellIcon')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('news in the plan is noted over All until the plan is opened', (
    tester,
  ) async {
    await pumpApp(tester);
    await turn(tester, DeckSide.left);
    final eggs = await productOf(tester, 'Eggs');
    await repoOf(tester).setPlanned(eggs, true, 'partner');
    await repoOf(tester).tell('partner', [eggs.id], SayKind.ask);
    await tester.pumpAndSettle();
    final note = find.textContaining('asks to buy').hitTestable();
    expect(note, findsOneWidget);

    await tapAndSettle(tester, note);
    expect(deckOf(tester).side, DeckSide.right);
    await turn(tester, DeckSide.left);
    expect(note, findsNothing);
  });

  for (final language in ['en', 'uk']) {
    testWidgets('fits 320 dp with large text ($language)', (tester) async {
      tester.platformDispatcher.localesTestValue = [Locale(language)];
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pumpApp(tester, size: const Size(320, 640));
      final milk = await productOf(tester, 'Milk');
      await repoOf(tester).toggleMark(milk.id, 'partner');
      await turn(tester, DeckSide.left);
      await tester.drag(find.text('Bread'), const Offset(150, 0));
      await tester.pumpAndSettle();
      await turn(tester, DeckSide.right);
      await tapAndSettle(tester, find.byKey(const Key('sendTile')));
      expect(find.byKey(const Key('bellIcon')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
