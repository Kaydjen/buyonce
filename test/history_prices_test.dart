import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/group_repository.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/data/services/in_memory_group_service.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/group.dart';
import 'package:buyonce/domain/models/money.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/purchase.dart';
import 'package:buyonce/domain/models/receipt.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/domain/models/trip_mark.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/view_models/history/history_days.dart';
import 'package:buyonce/presentation/widgets/money_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Money pln(int minor) => Money(minor, 'PLN');

TripMark mark(String id, {Money? price, Money? discount}) => TripMark(
  productId: id,
  userId: 'me',
  markedAt: DateTime.utc(2026, 11, 10, 12),
  price: price,
  discount: discount,
);

Trip trip(List<TripMark> marks, {List<Receipt> receipts = const []}) => Trip(
  id: 't1',
  groupId: 'g',
  userId: 'me',
  startedAt: DateTime.utc(2026, 11, 10, 11),
  marks: marks,
  receipts: receipts,
  sentAt: DateTime.utc(2026, 11, 10, 13),
);

void main() {
  group('summarizeTrip', () {
    test('every line priced: a total, the store, the saved amount', () {
      final marks = [
        mark('a', price: pln(700)),
        mark('b', price: pln(2800), discount: pln(300)),
      ];
      final s = summarizeTrip(
        trip(
          marks,
          receipts: const [
            Receipt(store: 'Auchan', discount: Money(100, 'PLN')),
          ],
        ),
        marks,
      );
      expect(s.store, 'Auchan');
      expect(s.total, pln(3500));
      expect(s.saved, pln(400));
    });

    test('one line without a price: no total at all, not a partial sum', () {
      final marks = [mark('a', price: pln(700)), mark('b')];
      final s = summarizeTrip(trip(marks), marks);
      expect(s.total, isNull);
      expect(s.hasContent, isFalse);
    });

    test('a free item (0) is a price; mixed currencies give no total', () {
      final free = [mark('a', price: pln(0)), mark('b', price: pln(500))];
      expect(summarizeTrip(trip(free), free).total, pln(500));
      final mixed = [
        mark('a', price: pln(100)),
        mark('b', price: const Money(100, 'EUR')),
      ];
      expect(summarizeTrip(trip(mixed), mixed).total, isNull);
    });

    test('zero discount is not "saved"; two stores are both named', () {
      final marks = [mark('a', price: pln(100), discount: pln(0))];
      final s = summarizeTrip(
        trip(
          marks,
          receipts: const [
            Receipt(store: 'Lidl'),
            Receipt(store: 'Biedronka'),
          ],
        ),
        marks,
      );
      expect(s.saved, isNull);
      expect(s.store, 'Lidl, Biedronka');
    });
  });

  test(
    'groupByDay puts a trip summary once, on the day of its newest line',
    () {
      const s = TripSummary(id: 't1', store: 'Lidl');
      final days = groupByDay(
        [
          Purchase(
            productName: 'B',
            userId: 'me',
            markedAt: DateTime.utc(2026, 11, 2, 1),
            trip: s,
          ),
          Purchase(
            productName: 'A',
            userId: 'me',
            markedAt: DateTime.utc(2026, 11, 1, 23),
            trip: s,
          ),
        ],
        Duration.zero,
        DateTime.utc(2026, 11, 2, 12),
      );
      expect(days.length, 2);
      expect(days.first.trips, [s]);
      expect(days.last.trips, isEmpty);
    },
  );

  test('formatMoney follows the currency digits and the language', () {
    expect(formatMoney(pln(3290), 'en'), contains('32.90'));
    expect(formatMoney(const Money(500, 'JPY'), 'en'), contains('500'));
    expect(formatMoney(pln(3290), 'uk'), contains('32,90'));
  });

  test('getHistory carries amount, price and the trip summary', () async {
    final lists = InMemoryListService(seed: false);
    final groups = GroupRepository(InMemoryGroupService(seed: false), lists);
    final g = (await groups.ensurePersonal('me') as Ok).value;
    final repo = ListRepository(lists, groups, groupId: g.id);
    final tea =
        ((await repo.addProduct('Tea', planned: true)) as Ok<Product>).value;
    final jam =
        ((await repo.addProduct('Jam', planned: true)) as Ok<Product>).value;
    await lists.createTrip(
      Trip(
        id: 't1',
        groupId: g.id,
        userId: 'me',
        startedAt: DateTime.utc(2026, 11, 10, 11),
        sentAt: DateTime.utc(2026, 11, 10, 13),
        marks: [
          TripMark(
            productId: tea.id,
            userId: 'me',
            markedAt: DateTime.utc(2026, 11, 10, 12),
            amount: const Amount(count: 2),
            price: pln(1000),
          ),
          TripMark(
            productId: jam.id,
            userId: 'me',
            markedAt: DateTime.utc(2026, 11, 10, 11, 30),
            price: pln(500),
          ),
        ],
        receipts: const [Receipt(store: 'Lidl')],
      ),
    );
    final history = ((await repo.getHistory()) as Ok<List<Purchase>>).value;
    expect(history.map((p) => p.productName), ['Tea', 'Jam']);
    expect(history.first.amount, const Amount(count: 2));
    expect(history.first.price, pln(1000));
    expect(history.first.trip!.total, pln(1500));
    expect(history.first.trip!.store, 'Lidl');
    expect(identical(history.first.trip, history.last.trip), isTrue);
  });

  testWidgets('History shows amount, price, store, total and saved', (
    tester,
  ) async {
    final lists = InMemoryListService();
    final all =
        ((await lists.getProducts(defaultGroupId)) as Ok<List<Product>>).value;
    final a = all[0];
    final b = all[1];
    final now = DateTime.now();
    await lists.createTrip(
      Trip(
        id: 'priced',
        groupId: defaultGroupId,
        userId: 'me',
        startedAt: now.subtract(const Duration(minutes: 30)),
        sentAt: now.subtract(const Duration(minutes: 5)),
        marks: [
          TripMark(
            productId: a.id,
            userId: 'me',
            markedAt: now.subtract(const Duration(minutes: 20)),
            amount: const Amount(count: 3),
            price: const Money(1234, 'USD'),
            discount: const Money(200, 'USD'),
          ),
          TripMark(
            productId: b.id,
            userId: 'me',
            markedAt: now.subtract(const Duration(minutes: 21)),
            price: const Money(500, 'USD'),
          ),
        ],
        receipts: const [Receipt(store: 'Corner Shop')],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inMemoryListServiceProvider.overrideWithValue(lists)],
        child: const BuyOnceApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menuButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('x3'), findsOneWidget);
    expect(find.textContaining(r'$12.34'), findsOneWidget);
    expect(find.text('Corner Shop'), findsOneWidget);
    expect(find.text(r'$17.34'), findsOneWidget);
    expect(find.text(r'Saved $2.00'), findsOneWidget);
  });

  testWidgets(
    'History with prices does not overflow at the largest text size',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final lists = InMemoryListService();
      final all = ((await lists.getProducts(
        defaultGroupId,
      )) as Ok<List<Product>>).value;
      final a = all[0];
      final b = all[1];
      final now = DateTime.now();
      await lists.createTrip(
        Trip(
          id: 'priced',
          groupId: defaultGroupId,
          userId: 'me',
          startedAt: now.subtract(const Duration(minutes: 30)),
          sentAt: now.subtract(const Duration(minutes: 5)),
          marks: [
            TripMark(
              productId: a.id,
              userId: 'me',
              markedAt: now.subtract(const Duration(minutes: 20)),
              amount: const Amount(count: 3),
              price: const Money(1234, 'USD'),
              discount: const Money(200, 'USD'),
            ),
            TripMark(
              productId: b.id,
              userId: 'me',
              markedAt: now.subtract(const Duration(minutes: 21)),
              price: const Money(500, 'USD'),
            ),
          ],
          receipts: const [
            Receipt(store: 'The Very Long Corner Shop Name Of The Whole Town'),
          ],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [inMemoryListServiceProvider.overrideWithValue(lists)],
          child: const BuyOnceApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menuButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
