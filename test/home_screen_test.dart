import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/group.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/domain/models/notice.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/home/home_screen.dart';
import 'package:buyonce/presentation/kit/deck/card_deck.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

  testWidgets('a tap marks, and the bell card sends what is bought', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byKey(const Key('bellIdleIcon')), findsOneWidget);

    await tapAndSettle(tester, find.text('Milk'));
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    expect(find.text('Bought'), findsOneWidget);
    expect(find.byKey(const Key('bellQuiet')), findsNothing);
    await tapAndSettle(tester, find.text('Send'));
    expect(find.byKey(const Key('bellIdleIcon')), findsOneWidget);
    expect((await productOf(tester, 'Milk')).planned, isFalse);
    final notices = await repoOf(tester).getNotices('partner');
    expect((notices as Ok<List<Notice>>).value.last.kind, NoticeKind.bought);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('another choice of the bell card takes the marks off', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    await tapAndSettle(tester, find.text('Not bought'));
    await tapAndSettle(tester, find.text('Send'));

    final milk = await productOf(tester, 'Milk');
    expect(milk.planned, isTrue);
    expect(milk.wordsFor('partner')!.kind, SayKind.missed);
    final trips = await repoOf(tester).getOpenTrips();
    expect([
      for (final t in (trips as Ok<List<Trip>>).value) ...t.marks,
    ], isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('cancel leaves the bell card with nothing sent', (tester) async {
    await pumpApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    await tapAndSettle(tester, find.text('Cancel'));
    expect(find.text('Tell the group'), findsNothing);
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    expect((await productOf(tester, 'Milk')).planned, isTrue);
  });

  testWidgets('the plan header marks all and takes all off', (tester) async {
    await pumpApp(tester);
    final repo = repoOf(tester);
    Future<Map<String, Amount>> mine() async => {
      for (final t in ((await repo.getOpenTrips()) as Ok<List<Trip>>).value)
        if (t.userId == 'me')
          for (final m in t.marks) m.productId: m.amount,
    };
    final milk = await productOf(tester, 'Milk');
    final bread = await productOf(tester, 'Bread');
    expect(bread.planned, isFalse);
    await repo.toggleMark(bread.id, 'me');
    await repo.toggleMark(milk.id, 'me');
    await repo.setAmount(milk, 'me', const Amount(count: 7));
    await tester.pumpAndSettle();
    final before = await mine();
    expect(before.length, 2);

    final all = find.byKey(const Key('markAll'));
    await tapAndSettle(tester, all);
    final full = await mine();
    expect(full.length, greaterThan(2));
    expect(full[milk.id], before[milk.id]);
    // The same button takes it back, so no message offers to.
    expect(find.text('Undo'), findsNothing);

    await tapAndSettle(tester, all);
    // A mark outside the plan is not the header's business.
    expect((await mine()).keys, [bread.id]);
  });

  testWidgets('a personal list closes what is marked at one tap', (
    tester,
  ) async {
    await pumpApp(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    final created = await container
        .read(groupsViewModelProvider.notifier)
        .create('Cabin');
    await tester.pumpAndSettle();
    expect(created, isA<Ok<Group>>());
    expect(find.byKey(const Key('checkIdleIcon')), findsOneWidget);

    final repo = repoOf(tester);
    await repo.addProduct('Salt', planned: true);
    final salt = await productOf(tester, 'Salt');
    await repo.toggleMark(salt.id, 'me');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkIcon')), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    expect(find.text('Tell the group'), findsNothing);
    expect(find.byKey(const Key('checkIdleIcon')), findsOneWidget);
    expect((await productOf(tester, 'Salt')).planned, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the bell card fits a small screen with large text', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = [const Locale('uk')];
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(tester, size: const Size(360, 640));
    await repoOf(tester).toggleMark((await productOf(tester, 'Milk')).id, 'me');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Надіслати'));
    await tester.pumpAndSettle();
    expect(find.text('Надіслати').hitTestable(), findsOneWidget);
    await tapAndSettle(tester, find.text('Надіслати'));
    expect((await productOf(tester, 'Milk')).planned, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('marks wait for the arrow, however long it takes', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapAndSettle(tester, find.text('Milk'));
    await tester.pump(const Duration(hours: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    expect((await productOf(tester, 'Milk')).planned, isTrue);
    final notices = await repoOf(tester).getNotices('partner');
    expect((notices as Ok).value, isEmpty);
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

  testWidgets('what the partner took is locked until Mark too', (tester) async {
    await pumpApp(tester);
    final milk = await productOf(tester, 'Milk');
    await repoOf(tester).toggleMark(milk.id, 'partner');
    await tester.pumpAndSettle();
    await turn(tester, DeckSide.left);

    final row = find.text('Milk').hitTestable();
    await tester.drag(row, const Offset(150, 0));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, row);
    expect(find.text('Mark too'), findsOneWidget);
    expect(find.byKey(const Key('bellIdleIcon')), findsOneWidget);

    await tapAndSettle(tester, find.text('Mark too'));
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the bell button pops when the bell lights up', (tester) async {
    await pumpApp(tester);
    expect(find.byKey(const Key('bellIdleIcon')), findsOneWidget);

    await tester.tap(find.text('Milk'));
    var largest = 0.0;
    var grownFrames = 0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final scale = tester
          .widget<ScaleTransition>(
            find
                .ancestor(
                  of: find.byKey(const Key('bellTile')),
                  matching: find.byType(ScaleTransition),
                )
                .first,
          )
          .scale
          .value;
      if (scale > largest) largest = scale;
      if (scale > 1.05) grownFrames++;
    }
    expect(find.byKey(const Key('bellIcon')), findsOneWidget);
    expect(largest, greaterThan(1.1));
    // Long enough to be seen.
    expect(grownFrames, greaterThan(6));
  });

  testWidgets('the plus of All products stays while the plan is in front', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(deckOf(tester).side, DeckSide.right);
    final plus = find.byWidgetPredicate(
      (w) => w is KitCardAction && w.label == 'New product',
    );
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
    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    expect(find.text('Tell the group'), findsOneWidget);
    await tapAndSettle(tester, find.text('Send'));

    expect((await productOf(tester, 'Bread')).say!.kind, SayKind.ask);
    expect(find.byKey(const Key('bellIcon')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the bell can be sent away without telling, with Undo', (
    tester,
  ) async {
    await pumpApp(tester);
    await turn(tester, DeckSide.left);
    await tester.drag(find.text('Bread'), const Offset(150, 0));
    await tester.pumpAndSettle();
    final bell = find.byKey(const Key('bellIcon'));

    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    await tester.tapAt(const Offset(5, 5)); // beside the card: nothing changes
    await tester.pumpAndSettle();
    expect(bell, findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('bellTile')));
    await tapAndSettle(tester, find.byKey(const Key('bellQuiet')));
    expect(bell, findsNothing);
    await tapAndSettle(tester, find.text('Undo'));
    expect(bell, findsOneWidget);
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
      await tapAndSettle(tester, find.byKey(const Key('bellTile')));
      expect(find.byKey(const Key('bellIcon')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
