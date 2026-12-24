import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/data/services/firebase_list_service.dart';
import 'package:buyonce/data/services/list_snapshot.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/notice.dart';
import 'package:buyonce/domain/models/plan.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'amount_test.dart' show newRepo, openTrip, product;

/// Bread, needed by me, with what I told about it.
Future<Product> told(ListRepository repo, SayKind kind, {String? text}) async {
  await repo.setPlanned(await product(repo, 'Bread'), true, 'me');
  final bread = await product(repo, 'Bread');
  final count = await repo.tell('me', [bread.id], kind, text: text);
  expect((count as Ok<int>).value, 1);
  return product(repo, 'Bread');
}

void main() {
  final at = DateTime.utc(2026, 11, 1, 10);
  final buy = ProductSay(by: 'me', kind: SayKind.buy, at: at);

  group('Codecs', () {
    test('a say document reads back; an unknown kind reads as told', () {
      final say = sayFromData({
        'by': 'bob',
        'kind': 'text',
        'text': 'on the way',
        'at': Timestamp.fromDate(at),
      })!;
      expect([say.by, say.kind, say.text], ['bob', SayKind.text, 'on the way']);
      expect(say.at.isAtSameMomentAs(at), isTrue);
      expect(sayFromData({'by': 'bob', 'kind': 'shout'})!.kind, SayKind.told);
      expect(sayFromData(null), isNull);
      expect(sayToData(buy).keys, ['by', 'kind', 'at']);
    });

    test(
      'a change writes say only in my own name and only when it changed',
      () {
        const bread = Product(
          id: 'p',
          groupId: 'g',
          name: 'Bread',
          position: 1,
        );
        final mine = bread.copyWith(say: buy);
        expect(
          productChange(mine, wasPlanned: false, me: 'me').containsKey('say'),
          isTrue,
        );
        expect(
          productChange(mine, wasPlanned: false, wasSay: buy, me: 'me').keys,
          isNot(contains('say')),
        );
        // The rules refuse words in another member's name.
        expect(
          productChange(mine, wasPlanned: false, me: 'partner').keys,
          isNot(contains('say')),
        );
        expect(
          productChange(bread, wasPlanned: false, wasSay: buy, me: 'me')['say'],
          isA<FieldValue>(),
        );
      },
    );

    test('a notice reads the kind and phrase of what was said', () {
      final notice = noticeFromData('g', 'n', {
        'kind': 'needed',
        'say': 'text',
        'text': 'hi',
      });
      expect([notice.say, notice.text], [SayKind.text, 'hi']);
      expect(noticeFromData('g', 'n', {'kind': 'needed'}).say, isNull);
    });

    test('the local save keeps say', () {
      final snap = ListSnapshot(
        products: [
          Product(id: 'a', groupId: 'g', name: 'Milk', position: 1, say: buy),
        ],
        plans: const [],
        trips: const [],
      );
      final back = ListSnapshot.tryParse(snap.toJson())!.products.single.say!;
      expect(back.sameAs(buy), isTrue);
      expect(back.at.isAtSameMomentAs(at), isTrue);
    });
  });

  group('Telling about marks', () {
    Future<int> tell(
      ListRepository repo,
      List<String> ids,
      SayKind kind, {
      String me = 'me',
      String? text,
    }) async => ((await repo.tell(me, ids, kind, text: text)) as Ok<int>).value;

    test('"please buy" plans a marked product and takes my mark off', () async {
      final repo = newRepo();
      final bread = await product(repo, 'Bread');
      final eggs = await product(repo, 'Eggs');
      await repo.setAmount(bread, 'me', const Amount(count: 2));
      await repo.toggleMark(bread.id, 'me');
      await repo.toggleMark(eggs.id, 'me');
      // The amount set on the mark, not the one of the product.
      await repo.setAmount(
        await product(repo, 'Bread'),
        'me',
        const Amount(count: 3),
      );

      expect(await tell(repo, [bread.id], SayKind.ask), 1);
      final after = await product(repo, 'Bread');
      expect([after.planned, after.plannedBy], [true, 'me']);
      expect(after.shownSay!.kind, SayKind.ask);
      expect(after.need, const Amount(count: 3));
      final marks = (await openTrip(repo, 'me'))!.marks;
      expect([for (final m in marks) m.productId], [eggs.id]);
    });

    test('my words on a partner\'s product are a reply', () async {
      final repo = newRepo();
      await repo.setPlanned(await product(repo, 'Bread'), true, 'partner');
      final bread = await product(repo, 'Bread');
      await repo.tell('partner', [bread.id], SayKind.sale);
      await repo.toggleMark(bread.id, 'me');

      expect(await tell(repo, [bread.id], SayKind.missed), 1);
      final after = await product(repo, 'Bread');
      expect(after.plannedBy, 'partner');
      expect(after.shownSay!.kind, SayKind.sale);
      expect(after.shownReply!.kind, SayKind.missed);
      expect(after.shownReply!.by, 'me');
    });

    test('each reads the newest words of the other', () async {
      final repo = newRepo();
      await repo.setPlanned(await product(repo, 'Bread'), true, 'partner');
      final bread = await product(repo, 'Bread');
      await repo.tell('partner', [bread.id], SayKind.sale);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await repo.toggleMark(bread.id, 'me');
      await tell(repo, [bread.id], SayKind.buy);
      final after = await product(repo, 'Bread');
      expect(after.wordsFor('partner')!.kind, SayKind.buy);
      expect(after.wordsFor('me')!.kind, SayKind.sale);
    });

    test('the same words said twice are written again', () async {
      final repo = newRepo();
      final first = await told(repo, SayKind.ask);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await tell(repo, [first.id], SayKind.ask), 1);
      final again = await product(repo, 'Bread');
      expect(again.say!.at.isAfter(first.say!.at), isTrue);
    });

    test('words about marks do not silence the other wishes', () async {
      final repo = newRepo();
      await repo.setPlanned(await product(repo, 'Bread'), true, 'me');
      final bread = await product(repo, 'Bread');
      final eggs = await product(repo, 'Eggs');
      await repo.toggleMark(eggs.id, 'me');
      await tell(repo, [eggs.id], SayKind.missed);
      final state = ListState(
        products: ((await repo.getProducts()) as Ok<List<Product>>).value,
      );
      expect([for (final p in state.untold) p.id], contains(bread.id));
    });

    test('a reply from before the product was planned is not shown', () {
      final old = ProductSay(by: 'partner', kind: SayKind.buy, at: at);
      final bread = Product(
        id: 'p',
        groupId: 'g',
        name: 'Bread',
        position: 1,
        planned: true,
        plannedBy: 'me',
        plannedAt: at.add(const Duration(hours: 1)),
        reply: old,
      );
      expect(bread.shownReply, isNull);
      expect(bread.wordsFor('me'), isNull);
    });

    test('leaving the plan clears the reply', () async {
      final repo = newRepo();
      await repo.setPlanned(await product(repo, 'Bread'), true, 'partner');
      final bread = await product(repo, 'Bread');
      await repo.toggleMark(bread.id, 'me');
      await tell(repo, [bread.id], SayKind.buy);
      await repo.setPlanned(await product(repo, 'Bread'), false, 'me');
      expect((await product(repo, 'Bread')).reply, isNull);
    });
  });

  group('Say', () {
    test('tell stores the phrase on the product and in the notice', () async {
      final repo = newRepo();
      final bread = await told(repo, SayKind.text, text: '  on the way  ');
      expect(bread.shownSay!.text, 'on the way');
      final notices = await repo.getNotices('partner');
      final notice = (notices as Ok<List<Notice>>).value.last;
      expect([notice.say, notice.text], [SayKind.text, 'on the way']);
    });

    test('only products I made needed are told about', () async {
      final repo = newRepo();
      await repo.setPlanned(await product(repo, 'Bread'), true, 'partner');
      final bread = await product(repo, 'Bread');
      final count = await repo.tell('me', [bread.id], SayKind.ask);
      expect((count as Ok<int>).value, 0);
      expect((await product(repo, 'Bread')).say, isNull);
    });

    for (final by in ['me', 'partner']) {
      test('words leave with the product when "$by" un-plans it', () async {
        final repo = newRepo();
        await repo.setPlanned(await told(repo, SayKind.buy), false, by);
        expect((await product(repo, 'Bread')).say, isNull);
      });
    }

    for (final kind in [SayKind.ask, SayKind.sale, SayKind.text, SayKind.buy]) {
      test(
        'put back after "${kind.name}": no old words, the bell asks again',
        () async {
          final repo = newRepo();
          final text = kind == SayKind.text ? 'on the way' : null;
          await repo.setPlanned(
            await told(repo, kind, text: text),
            false,
            'me',
          );
          await repo.setPlanned(await product(repo, 'Bread'), true, 'me');
          final bread = await product(repo, 'Bread');
          expect(bread.say, isNull);
          expect(ListState(products: [bread]).untold, [bread]);
        },
      );
    }

    test('a plan put back does not bring old words back', () async {
      final repo = newRepo();
      final bread = await told(repo, SayKind.ask);
      await repo.setPlanned(bread, false, 'partner');
      final plan = Plan(
        id: 'x',
        groupId: bread.groupId,
        productIds: [bread.id],
        createdAt: at,
      );
      await repo.applyPlan(plan, 'me');
      final back = await product(repo, 'Bread');
      expect([back.planned, back.say], [true, null]);
    });

    test('it is shown only under the member who made it needed', () async {
      final repo = newRepo();
      await repo.setPlanned(await told(repo, SayKind.ask), false, 'me');
      await repo.setPlanned(await product(repo, 'Bread'), true, 'partner');
      expect((await product(repo, 'Bread')).shownSay, isNull);
    });

    test(
      '"don\'t tell" quiets the bell, tells nobody, and can be undone',
      () async {
        final repo = newRepo();
        await repo.setPlanned(await product(repo, 'Bread'), true, 'me');
        final id = (await product(repo, 'Bread')).id;
        Future<List<String>> untold() async => [
          for (final p in ListState(
            products: ((await repo.getProducts()) as Ok<List<Product>>).value,
          ).untold)
            p.id,
        ];
        Future<int> notices() async => ((await repo.getNotices(
          'partner',
        )) as Ok<List<Notice>>).value.length;
        final before = await notices();
        expect(await untold(), contains(id));

        await repo.keepQuiet('me', [id]);
        expect(await untold(), isNot(contains(id)));
        expect((await product(repo, 'Bread')).say!.kind, SayKind.told);
        expect(await notices(), before);

        await repo.undoQuiet('me', [id]);
        expect(await untold(), contains(id));

        // Sent and needed again: a new wish, the bell asks again.
        await repo.keepQuiet('me', [id]);
        await repo.toggleMark(id, 'me');
        await repo.sendTrip('me');
        await repo.setPlanned(await product(repo, 'Bread'), true, 'me');
        expect(await untold(), contains(id));
      },
    );

    test('a send clears it, planned or not', () async {
      final repo = newRepo();
      await repo.setPlanned(await told(repo, SayKind.ask), false, 'me');
      final bread = await product(repo, 'Bread');
      await repo.toggleMark(bread.id, 'me');
      await repo.sendTrip('me');
      expect((await product(repo, 'Bread')).say, isNull);
    });

    test(
      'on top moves the product above all others in the same write',
      () async {
        final repo = newRepo();
        final eggs = await product(repo, 'Eggs');
        await repo.setPlanned(eggs, true, 'me', onTop: true);
        final all = ((await repo.getProducts()) as Ok<List<Product>>).value;
        expect(all.first.id, eggs.id);
        expect(all.first.planned, isTrue);
      },
    );
  });
}
