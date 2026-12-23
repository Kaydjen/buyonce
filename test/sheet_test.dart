import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/group_repository.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/data/services/in_memory_group_service.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/group.dart';
import 'package:buyonce/domain/models/money.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/domain/models/receipt.dart';
import 'package:buyonce/domain/models/sheet.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'amount_test.dart' show newRepo, openTrip, product;

Future<List<Product>> products(ListRepository repo) async =>
    ((await repo.getProducts()) as Ok<List<Product>>).value;

Future<List<String>> names(ListRepository repo) async =>
    (await products(repo)).where((p) => !p.deleted).map((p) => p.name).toList()
      ..removeWhere((n) => n.isEmpty);

Future<Product?> find(ListRepository repo, String name) async =>
    (await products(repo)).where((p) => p.name == name).firstOrNull;

Future<SheetResult> apply(
  ListRepository repo,
  List<SheetRow> rows, {
  SheetTarget target = SheetTarget.plan,
  Receipt? receipt,
}) async => ((await repo.applySheet(
  rows,
  target: target,
  receipt: receipt,
  userId: 'me',
)) as Ok<SheetResult>).value;

const price = Money(3290, 'UAH');
const receipt = Receipt(store: 'Shop', total: price);

void main() {
  test('plan: every row ends needed and on top, the first row highest; '
      'Undo takes all of it back', () async {
    final repo = newRepo();
    final bread = await product(repo, 'Bread');
    await repo.setAmount(bread, 'me', const Amount(count: 2));
    await repo.deleteProduct(await product(repo, 'Eggs'), 'me');
    final before = await names(repo);

    final result = await apply(repo, const [
      SheetRow(name: 'Quinoa', amount: Amount(millilitres: 500)),
      SheetRow(name: 'eggs'),
      SheetRow(name: 'Bread'),
    ]);

    expect([result.added, result.updated, result.marked], [2, 1, 0]);
    expect((await names(repo)).take(3), ['Quinoa', 'Eggs', 'Bread']);
    for (final name in ['Quinoa', 'Eggs', 'Bread']) {
      final p = (await find(repo, name))!;
      expect(p.planned, isTrue, reason: name);
      expect(p.plannedBy, 'me', reason: name);
    }
    // No amount in the row: the product keeps its own.
    expect((await find(repo, 'Bread'))!.need.count, 2);
    expect((await find(repo, 'Quinoa'))!.need.millilitres, 500);

    await repo.undoSheet(result.undo);
    expect(await names(repo), before);
    expect(await find(repo, 'Quinoa'), isNull);
    // Back in the archive.
    expect(await find(repo, 'Eggs'), isNull);
    final archive = await repo.watchArchive().first;
    expect((archive as Ok<List<Product>>).value.single.name, 'Eggs');
    expect((await find(repo, 'Bread'))!.planned, isFalse);
    expect((await find(repo, 'Bread'))!.need.count, 2);
  });

  test('planAndMark marks with price and receipt, skips what the partner '
      'marked meanwhile; Undo keeps later changes', () async {
    final repo = newRepo();
    final milk = await product(repo, 'Milk');
    await repo.toggleMark(milk.id, 'partner');

    final result = await apply(
      repo,
      [
        SheetRow(productId: milk.id, name: 'Milk'),
        const SheetRow(
          name: 'Bread',
          amount: Amount(count: 3),
          price: price,
          printed: 'BREAD 32.90',
        ),
        const SheetRow(name: 'Quinoa', price: price),
      ],
      target: SheetTarget.planAndMark,
      receipt: receipt,
    );

    expect([result.marked, result.skipped], [2, 1]);
    var trip = (await openTrip(repo, 'me'))!;
    final bread = await product(repo, 'Bread');
    final mark = trip.marks.firstWhere((m) => m.productId == bread.id);
    expect(mark.price, price);
    expect(mark.receiptText, 'BREAD 32.90');
    expect(mark.amount.count, 3);
    expect(trip.receipts, [receipt]);

    // Changed after the sheet: not Undo's to take back.
    await repo.setAmount(bread, 'me', const Amount(count: 7));
    await repo.setPlanned(await product(repo, 'Quinoa'), false, 'me');
    await repo.setPlanned(await product(repo, 'Quinoa'), true, 'partner');

    await repo.undoSheet(result.undo);
    trip = (await openTrip(repo, 'me'))!;
    expect(trip.marks, isEmpty);
    expect(trip.receipts, isEmpty);
    expect((await product(repo, 'Bread')).planned, isFalse);
    expect(await find(repo, 'Quinoa'), isNotNull);
    expect((await openTrip(repo, 'partner'))!.marks, hasLength(1));
  });

  test('a product the partner planned since is not deleted by Undo', () async {
    final repo = newRepo();
    final result = await apply(repo, const [SheetRow(name: 'Quinoa')]);
    final quinoa = await product(repo, 'Quinoa');
    await repo.setPlanned(quinoa, false, 'me');
    await repo.setPlanned(await product(repo, 'Quinoa'), true, 'partner');

    await repo.undoSheet(result.undo);
    final after = await product(repo, 'Quinoa');
    expect(after.plannedBy, 'partner');
  });

  test('an amount on a product I already marked goes to the mark, and Undo '
      'puts the old one back', () async {
    final repo = newRepo();
    final bread = await product(repo, 'Bread');
    await repo.toggleMark(bread.id, 'me');
    final result = await apply(repo, const [
      SheetRow(name: 'Bread', amount: Amount(count: 4)),
    ]);
    expect((await openTrip(repo, 'me'))!.marks.single.amount.count, 4);
    await repo.undoSheet(result.undo);
    final mark = (await openTrip(repo, 'me'))!.marks.single;
    expect(mark.amount, Amount.none);
  });

  test('catalog: new products land on top unplanned, known ones only take an '
      'amount', () async {
    final repo = newRepo();
    final bread = await product(repo, 'Bread');

    final result = await apply(repo, const [
      SheetRow(name: 'Quinoa'),
      SheetRow(name: 'Bread', amount: Amount(grams: 500)),
    ], target: SheetTarget.catalog);

    expect([result.added, result.updated], [1, 1]);
    expect((await names(repo)).first, 'Quinoa');
    expect((await product(repo, 'Quinoa')).planned, isFalse);
    final after = await product(repo, 'Bread');
    expect(after.planned, isFalse);
    expect(after.need.grams, 500);
    expect(after.position, bread.position);
    expect(await openTrip(repo, 'me'), isNull);
  });

  test('after the send Undo leaves the trip and what it counted', () async {
    final lists = InMemoryListService();
    final repo = ListRepository(
      lists,
      GroupRepository(InMemoryGroupService(), lists),
      groupId: defaultGroupId,
    );
    final result = await apply(
      repo,
      const [SheetRow(name: 'Quinoa', price: price)],
      target: SheetTarget.planAndMark,
      receipt: receipt,
    );
    await repo.sendTrip('me');

    await repo.undoSheet(result.undo);
    expect(await find(repo, 'Quinoa'), isNotNull);
    final trips = await lists.getTrips(defaultGroupId, limit: 50);
    final sent = (trips as Ok<List<Trip>>).value
        .where((t) => t.id == result.undo.tripId)
        .single;
    expect(sent.marks, hasLength(1));
    expect(sent.receipts, [receipt]);
  });

  test('a sixth receipt still marks; only its record is left out', () async {
    final repo = newRepo();
    for (var i = 0; i < 6; i++) {
      final result = await apply(
        repo,
        [SheetRow(name: 'Item $i')],
        target: SheetTarget.planAndMark,
        receipt: Receipt(store: 'Shop $i'),
      );
      expect(result.marked, 1);
    }
    final trip = (await openTrip(repo, 'me'))!;
    expect(trip.marks, hasLength(6));
    expect(trip.receipts, hasLength(5));
  });

  test('a list with nobody else: tell writes nothing', () async {
    final lists = InMemoryListService();
    final groups = GroupRepository(InMemoryGroupService(), lists);
    final group =
        ((await groups.createGroup('Cabin', 'me')) as Ok<Group>).value;
    final repo = ListRepository(lists, groups, groupId: group.id);
    await apply(repo, const [SheetRow(name: 'Quinoa')]);
    final quinoa = await product(repo, 'Quinoa');

    final told = await repo.tell('me', [quinoa.id], SayKind.buy);
    expect((told as Ok<int>).value, 0);
    expect((await product(repo, 'Quinoa')).say, isNull);
  });
}
