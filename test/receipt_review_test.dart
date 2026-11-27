import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/money.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/receipt_matching.dart';
import 'package:buyonce/domain/models/receipt_reading.dart';
import 'package:buyonce/domain/models/receipt_review.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/domain/models/trip_mark.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Product _p(String id, String name) =>
    Product(id: id, groupId: 'g', name: name, position: 1);

final _milk = _p('milk', 'Milk');
final _bread = _p('bread', 'Bread');
final _eggs = _p('eggs', 'Eggs');
final _products = [_milk, _bread, _eggs];

ReceiptLine _item(
  String raw, {
  String? match,
  String? name,
  Amount amount = Amount.none,
  int? price,
  int? discount,
}) => ReceiptLine(
  raw: raw,
  kind: ReceiptLineKind.item,
  match: match,
  name: name,
  amount: amount,
  price: price == null ? null : Money(price, 'PLN'),
  discount: discount == null ? null : Money(discount, 'PLN'),
);

ReceiptReview _review(
  List<ReceiptLine> lines, {
  Set<String> mine = const {},
  Set<String> partner = const {},
  List<ReceiptLine> others = const [],
}) => ReceiptReview.from(
  ReceiptReading(lines: [...lines, ...others], store: 'Auchan'),
  products: _products,
  myMarkIds: mine,
  partnerMarkIds: partner,
);

void main() {
  group('start', () {
    test('a confirmed row starts checked, a line not on the list does not; skipped lines are counted', () {
      final r = _review(
        [
          _item('MLEKO', match: 'Milk', price: 350),
          _item('SER', name: 'Cheese', price: 900),
        ],
        others: const [
          ReceiptLine(raw: 'SUMA', kind: ReceiptLineKind.total),
          ReceiptLine(raw: 'PTU', kind: ReceiptLineKind.other),
        ],
      );
      expect(r.found.single.product, _milk);
      expect(r.found.single.checked, isTrue);
      expect(r.found.single.price, const Money(350, 'PLN'));
      expect(r.fresh.single.name, 'Cheese');
      expect(r.fresh.single.checked, isFalse);
      expect(r.skipped, 2);
      expect(r.store, 'Auchan');
      expect(r.checkedCount, 1);
    });

    test('a match to an unknown product (deleted since) becomes new', () {
      final r = _review([_item('X', match: 'Gone', name: 'Gone')]);
      expect(r.found, isEmpty);
      expect(r.fresh.single.name, 'Gone');
    });

    test('a bad total sets the prices warning', () {
      final r = ReceiptReview.from(
        ReceiptReading(
          lines: [_item('A', match: 'Milk', price: 100)],
          total: const Money(999, 'PLN'),
        ),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {},
      );
      expect(r.pricesMayBeWrong, isTrue);
      expect(
        _review([_item('A', match: 'Milk', price: 100)]).pricesMayBeWrong,
        isFalse,
      );
    });
  });

  group('doubtful matches', () {
    ReceiptLine candidate(String raw, String match) => ReceiptLine(
      raw: raw,
      kind: ReceiptLineKind.item,
      match: match,
      tier: MatchTier.check,
      meaning: 'x = y',
    );

    test('a candidate is shown with its product but not ticked', () {
      final r = ReceiptReview.from(
        ReceiptReading(lines: [candidate('PODU KU MEGA', 'Milk')]),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {},
      );
      final row = r.found.single;
      expect(row.product, _milk);
      expect(row.doubtful, isTrue);
      expect(row.checked, isFalse);
      expect(row.meaning, 'x = y');
      expect(r.chosen, isEmpty);
      // The user ticks it: that is a decision.
      expect(r.toggle(row.id).chosen.single.product, _milk);
    });

    test('choosing a product by hand ends the doubt and ticks the row', () {
      final r = ReceiptReview.from(
        ReceiptReading(lines: [candidate('PODU KU MEGA', 'Milk')]),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {},
      );
      final picked = r.pick(r.found.single.id, _bread);
      expect(picked.found.single.doubtful, isFalse);
      expect(picked.found.single.checked, isTrue);
    });

    test(
      'a candidate I already ticked stays ticked; a partner mark still locks',
      () {
        final mine = ReceiptReview.from(
          ReceiptReading(lines: [candidate('X', 'Milk')]),
          products: _products,
          myMarkIds: const {'milk'},
          partnerMarkIds: const {},
        );
        expect(mine.rows.single.checked, isTrue);
        expect(mine.found, isEmpty);
        final theirs = ReceiptReview.from(
          ReceiptReading(lines: [candidate('X', 'Milk')]),
          products: _products,
          myMarkIds: const {},
          partnerMarkIds: const {'milk'},
        );
        expect(theirs.rows.single.hidden, isTrue);
        expect(theirs.questionIds, isEmpty);
      },
    );

    test('a confirmed line and a candidate of one product: confirmed row', () {
      final r = ReceiptReview.from(
        ReceiptReading(
          lines: [
            ReceiptLine(
              raw: 'A',
              kind: ReceiptLineKind.item,
              match: 'Milk',
              tier: MatchTier.confirmed,
            ),
            candidate('B', 'Milk'),
          ],
        ),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {},
      );
      expect(r.found.single.doubtful, isFalse);
      expect(r.found.single.checked, isTrue);
    });
  });

  group('marks', () {
    test('my own mark: not shown or counted, the receipt attaches to it', () {
      final r = _review([_item('M', match: 'Milk')], mine: {'milk'});
      final row = r.rows.single;
      expect(row.alreadyMine, isTrue);
      expect(row.checked, isTrue);
      expect(row.locked, isTrue);
      expect(r.found, isEmpty);
      expect(r.allAlreadyMine, isTrue);
      expect(r.toggle(row.id).rows.single.checked, isTrue);
      expect(r.checkedCount, 0);
      expect(r.chosen.single.product, _milk);
    });

    test('the partner\'s mark: hidden, not counted, never written', () {
      final r = _review([_item('M', match: 'Milk')], partner: {'milk'});
      final row = r.rows.single;
      expect(row.hidden, isTrue);
      expect(row.checked, isFalse);
      expect(r.found, isEmpty);
      expect(r.groupTotal(ReviewGroup.fromList), 0);
      expect(r.toggle(row.id).rows.single.checked, isFalse);
      expect(r.toggleGroup(ReviewGroup.fromList).rows.single.checked, isFalse);
      expect(r.checkedCount, 0);
    });

    test('both marked: mine wins', () {
      final r = _review(
        [_item('M', match: 'Milk')],
        mine: {'milk'},
        partner: {'milk'},
      );
      expect(r.rows.single.hidden, isFalse);
      expect(r.rows.single.locked, isTrue);
      expect(r.rows.single.checked, isTrue);
      expect(r.chosen.single.product, _milk);
    });
  });

  group('merging', () {
    test(
      'two lines of one product are one row: counts, prices, discounts add',
      () {
        final r = _review([
          _item(
            'M1',
            match: 'Milk',
            amount: const Amount(count: 2, millilitres: 500),
            price: 700,
            discount: 100,
          ),
          _item(
            'M2',
            match: 'milk',
            amount: const Amount(millilitres: 500),
            price: 350,
          ),
        ]);
        final row = r.found.single;
        expect(row.amount, const Amount(count: 3, millilitres: 500));
        expect(row.price, const Money(1050, 'PLN'));
        expect(row.discount, const Money(100, 'PLN'));
        expect(row.raws, ['M1', 'M2']);
      },
    );

    test('an unknown price stays unknown after a merge', () {
      final r = _review([
        _item('A', match: 'Milk', price: 700),
        _item('B', match: 'Milk'),
      ]);
      expect(r.found.single.price, isNull);
    });

    test('two weighed lines add the weights; two plain lines count 2', () {
      expect(
        ReceiptReview.mergeAmounts(
          const Amount(grams: 300),
          const Amount(grams: 450),
        ),
        const Amount(grams: 750),
      );
      expect(
        ReceiptReview.mergeAmounts(Amount.none, Amount.none),
        const Amount(count: 2),
      );
      // Different sizes with counts: the first size stays, counts add (assumption).
      expect(
        ReceiptReview.mergeAmounts(
          const Amount(count: 2, millilitres: 500),
          const Amount(count: 1, millilitres: 1000),
        ),
        const Amount(count: 3, millilitres: 500),
      );
    });

    test('new lines with the same proposed name merge', () {
      final r = _review([
        _item('S1', name: 'Cheese', price: 100),
        _item('S2', name: 'cheese', price: 200),
      ]);
      expect(r.fresh.length, 1);
      expect(r.fresh.single.price, const Money(300, 'PLN'));
    });
  });

  group('choices', () {
    final base = _review([
      _item('MLEKO', match: 'Milk'),
      _item('SER', name: 'Cheese'),
      _item('JAJA', name: 'Eggz'),
    ]);

    test('toggle and select-all of New', () {
      final cheese = base.fresh.first.id;
      expect(base.checkedCount, 1);
      expect(base.toggle(cheese).fresh.first.checked, isTrue);
      expect(base.toggle(cheese).toggle(cheese).fresh.first.checked, isFalse);
      final all = base.setAllNew(true);
      expect(all.checkedCount, 3);
      final none = all.setAllNew(false);
      expect(none.fresh.every((r) => !r.checked), isTrue);
      expect(none.checkedCount, 1);
    });

    test('amount is set on a row', () {
      final id = base.found.single.id;
      expect(
        base.setAmount(id, const Amount(count: 3)).found.single.amount,
        const Amount(count: 3),
      );
    });

    test('renaming a new row to a catalog name moves it to Found, checked', () {
      final id = base.fresh.last.id;
      final r = base.rename(id, ' eggs ');
      expect(r.fresh.length, 1);
      expect(r.found.map((x) => x.product), [_milk, _eggs]);
      expect(r.found.last.checked, isTrue);
    });

    test(
      'renaming to another new name merges; plain rename and empty text',
      () {
        final id = base.fresh.last.id;
        expect(base.rename(id, 'Cheese').fresh.length, 1);
        expect(base.rename(id, 'Eggs 10').fresh.last.name, 'Eggs 10');
        expect(base.rename(id, '   '), same(base));
        // A found row is not renamed.
        expect(base.rename(base.found.single.id, 'x'), same(base));
      },
    );

    test('picking another product, merging into a row that has it', () {
      final id = base.found.single.id;
      final bread = base.pick(id, _bread);
      expect(bread.found.single.product, _bread);
      expect(bread.found.single.name, 'Bread');
      // Eggs is a new row; pick Milk for it: the two rows with Milk merge.
      final merged = base.pick(base.fresh.last.id, _milk);
      expect(merged.found.length, 1);
      expect(merged.found.single.raws, ['MLEKO', 'JAJA']);
    });

    test('picking "None of these" returns to the proposed name, unchecked', () {
      final r = base.pick(base.found.single.id, null);
      expect(r.found, isEmpty);
      expect(r.fresh.first.name, 'MLEKO');
      expect(r.fresh.first.checked, isFalse);
    });

    test('picking a product the partner marked locks the row', () {
      final r = ReceiptReview.from(
        ReceiptReading(lines: [_item('SER', name: 'Cheese')]),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {'bread'},
      );
      final picked = r.pick(r.fresh.single.id, _bread);
      expect(picked.rows.single.hidden, isTrue);
      expect(picked.rows.single.checked, isFalse);
      expect(picked.checkedCount, 0);
    });
  });

  group('questions', () {
    ReceiptLine candidate(String raw, String match) => ReceiptLine(
      raw: raw,
      kind: ReceiptLineKind.item,
      match: match,
      tier: MatchTier.check,
    );

    ReceiptReview two({Set<String> partner = const {}}) => ReceiptReview.from(
      ReceiptReading(
        lines: [
          candidate('MLEKO X', 'Milk'),
          candidate('CHLEB Y', 'Bread'),
          _item('JAJA', match: 'Eggs'),
          _item('SER', name: 'Cheese'),
        ],
      ),
      products: _products,
      myMarkIds: const {},
      partnerMarkIds: partner,
    );

    test('the list is fixed at the start, in receipt order, all open', () {
      final r = two();
      expect(r.questionIds, ['r0', 'r1']);
      expect(r.questions.map((q) => q.candidate), [_milk, _bread]);
      expect(r.questions.every((q) => q.answer.isOpen), isTrue);
      expect(r.openQuestions, 2);
      expect(r.checkedCount, 1); // only the confirmed Eggs
    });

    test('a question about a partner-marked product is not asked', () {
      final r = two(partner: {'bread'});
      expect(r.questionIds, ['r0']);
    });

    test('yes ticks the row; other and not-on-list keep the question', () {
      var r = two().answer('r0', ReviewAnswer.yes);
      expect(r.answerOf('r0'), ReviewAnswer.yes);
      expect(r.row('r0')!.checked, isTrue);
      expect(r.row('r0')!.doubtful, isFalse);
      r = r.answer('r1', ReviewAnswer.other(_eggs));
      expect(r.questions.length, 2);
      expect(r.questions.last.answer.product, _eggs);
      expect(r.questions.last.candidate, _bread);
      expect(r.row('r1')!.product, _eggs);
      expect(r.row('r1')!.checked, isTrue);
      r = r.answer('r0', ReviewAnswer.notOnList);
      expect(r.questions.length, 2);
      expect(r.row('r0')!.checked, isFalse);
      expect(r.openQuestions, 0);
      // An answer can be changed.
      r = r.answer('r0', ReviewAnswer.yes);
      expect(r.row('r0')!.checked, isTrue);
    });

    test('not-on-list makes a new line without the rejected name', () {
      final r = two().answer('r0', ReviewAnswer.notOnList);
      final row = r.row('r0')!;
      expect(row.isNew, isTrue);
      expect(row.name, isNot(r.questions.first.candidate.name));
      expect(r.found.any((x) => x.id == 'r0'), isFalse);
      expect(r.fresh.any((x) => x.id == 'r0'), isTrue);
      expect(r.questions.length, 2); // still a question on screen 1
      // Ticked on screen 2 it is written as a new product under that name.
      final ticked = r.toggle('r0');
      expect(ticked.chosen.where((x) => x.id == 'r0').single.isNew, isTrue);
    });

    test('a typed name: a new product, ticked; a known name is "other"', () {
      var r = two().answerName('r0', 'Kefir');
      expect(r.answerOf('r0').kind, AnswerKind.newName);
      expect(r.row('r0')!.isNew, isTrue);
      expect(r.row('r0')!.name, 'Kefir');
      expect(r.row('r0')!.checked, isTrue);
      r = r.answerName('r0', _eggs.name);
      expect(r.answerOf('r0'), ReviewAnswer.other(_eggs));
      r = r.answerName('r0', '   ');
      expect(r.answerOf('r0'), ReviewAnswer.other(_eggs));
      // A rename on screen 2 changes the typed name and keeps the tick.
      r = r.answerName('r0', 'Kefir').rename('r0', 'Kefir 2%');
      expect(r.row('r0')!.name, 'Kefir 2%');
      expect(r.row('r0')!.checked, isTrue);
    });

    test('answering a row that is not a question changes nothing', () {
      final r = two();
      expect(r.answer('r2', ReviewAnswer.yes), same(r));
    });

    test('All yes answers the open questions only', () {
      final r = two().answer('r0', ReviewAnswer.notOnList).answerAllYes();
      expect(r.answerOf('r0'), ReviewAnswer.notOnList);
      expect(r.answerOf('r1'), ReviewAnswer.yes);
    });

    test('"other" onto a product another row has: one mark is written', () {
      final r = two().answer('r1', ReviewAnswer.other(_eggs));
      expect(r.rows.where((x) => x.product == _eggs).length, 2);
      expect(r.checkedCount, 1);
      expect(r.chosen.single.raws, ['CHLEB Y', 'JAJA']);
    });

    test('the picker: planned first, no partner or taken products', () {
      final planned = _eggs.copyWith(planned: true);
      final r = ReceiptReview.from(
        ReceiptReading(
          lines: [
            candidate('X', 'Milk'),
            _item('B', match: 'Bread'),
          ],
        ),
        products: [_milk, _bread, planned, _p('tea', 'Tea'), _p('jam', 'Jam')],
        myMarkIds: const {},
        partnerMarkIds: const {'tea'},
      );
      // Bread is taken by the confirmed row, Tea is the partner's.
      expect(r.pickableFor('r0').map((p) => p.name), ['Eggs', 'Milk', 'Jam']);
    });

    test('answers survive changes on screen 2', () {
      final r = two().answerAllYes().toggleGroup(ReviewGroup.fromList);
      expect(r.answerOf('r0'), ReviewAnswer.yes);
      expect(r.row('r0')!.checked, isFalse);
      expect(r.questionIds, ['r0', 'r1']);
    });
  });

  group('screen 2 groups', () {
    ReceiptReview groups({
      Set<String> mine = const {},
      Set<String> partner = const {},
    }) => ReceiptReview.from(
      ReceiptReading(
        lines: [
          ReceiptLine(
            raw: 'MLEKO X',
            kind: ReceiptLineKind.item,
            match: 'Milk',
            tier: MatchTier.check,
          ),
          _item('CHLEB', match: 'Bread'),
          _item('JAJA', match: 'Eggs'),
          _item('SER', name: 'Cheese'),
          _item('MASLO', name: 'Butter'),
        ],
      ),
      products: _products,
      myMarkIds: mine,
      partnerMarkIds: partner,
    );

    test(
      '"From the list" holds found rows and questions, the other new lines',
      () {
        final r = groups();
        expect(r.groupRows(ReviewGroup.fromList).map((x) => x.name), [
          'Milk',
          'Bread',
          'Eggs',
        ]);
        expect(r.groupRows(ReviewGroup.notFromList).map((x) => x.name), [
          'Cheese',
          'Butter',
        ]);
        // An unanswered question is unticked, new lines are unticked.
        expect(r.groupTicked(ReviewGroup.fromList), 2);
        expect(r.groupTicked(ReviewGroup.notFromList), 0);
      },
    );

    test('tri-state per group and the group toggle', () {
      var r = groups();
      expect(r.groupTick(ReviewGroup.fromList), GroupTick.some);
      expect(r.groupTick(ReviewGroup.notFromList), GroupTick.none);
      r = r.toggleGroup(ReviewGroup.fromList);
      expect(r.groupTick(ReviewGroup.fromList), GroupTick.all);
      expect(r.row('r0')!.checked, isTrue); // the question: ticked for marking
      expect(r.answerOf('r0').isOpen, isTrue); // but not answered
      r = r.toggleGroup(ReviewGroup.fromList);
      expect(r.groupTick(ReviewGroup.fromList), GroupTick.none);
      r = r.toggle('r3');
      expect(r.groupTick(ReviewGroup.notFromList), GroupTick.some);
      expect(r.groupTicked(ReviewGroup.notFromList), 1);
      expect(r.groupTotal(ReviewGroup.notFromList), 2);
    });

    test('my rows stay ticked under a group toggle and are not counted', () {
      var r = groups(mine: {'bread'}, partner: {'eggs'});
      expect(r.row('r1')!.locked, isTrue);
      expect(r.row('r2')!.hidden, isTrue);
      expect(r.groupTotal(ReviewGroup.fromList), 1); // Milk
      expect(r.groupTicked(ReviewGroup.fromList), 0);
      expect(r.allAlreadyMine, isFalse);
      r = r.setGroup(ReviewGroup.fromList, false);
      expect(r.row('r1')!.checked, isTrue);
      expect(r.groupTick(ReviewGroup.fromList), GroupTick.none);
      r = r.setGroup(ReviewGroup.fromList, true);
      expect(r.groupTick(ReviewGroup.fromList), GroupTick.all);
      expect(r.row('r2')!.checked, isFalse);
    });

    test('only my own marks: both groups empty, "already marked"', () {
      final r = ReceiptReview.from(
        ReceiptReading(lines: [_item('M', match: 'Milk')]),
        products: _products,
        myMarkIds: const {'milk'},
        partnerMarkIds: const {},
      );
      expect(r.groupRows(ReviewGroup.fromList), isEmpty);
      expect(r.groupRows(ReviewGroup.notFromList), isEmpty);
      expect(r.allAlreadyMine, isTrue);
      final theirs = ReceiptReview.from(
        ReceiptReading(lines: [_item('M', match: 'Milk')]),
        products: _products,
        myMarkIds: const {},
        partnerMarkIds: const {'milk'},
      );
      expect(theirs.allAlreadyMine, isFalse);
    });

    test('N is exactly what is written: ticked, not hidden, one per product', () {
      var r = groups(mine: {'bread'}, partner: {'eggs'});
      // Bread (mine) is written, not counted; Eggs (partner) never; Milk open.
      expect(r.checkedCount, 0);
      expect(r.chosen.map((x) => x.name), ['Bread']);
      r = r
          .setGroup(ReviewGroup.fromList, true)
          .setGroup(ReviewGroup.notFromList, true);
      expect(r.checkedCount, 3);
      expect(r.chosen.map((x) => x.name), [
        'Milk',
        'Bread',
        'Cheese',
        'Butter',
      ]);
    });
  });

  group('learning', () {
    ReceiptLine candidate(String raw, String match) => ReceiptLine(
      raw: raw,
      kind: ReceiptLineKind.item,
      match: match,
      tier: MatchTier.check,
    );

    ReceiptReview base() => ReceiptReview.from(
      ReceiptReading(
        lines: [
          candidate('MLEKO X', 'Milk'),
          candidate('CHLEB Y', 'Bread'),
          candidate('JAJKA Z', 'Eggs'),
        ],
      ),
      products: _products,
      myMarkIds: const {},
      partnerMarkIds: const {},
    );

    test(
      'yes teaches the line, other the other product, not-on-list forgets',
      () {
        final l = base()
            .answer('r0', ReviewAnswer.yes)
            .answer('r1', ReviewAnswer.other(_eggs))
            .answer('r2', ReviewAnswer.notOnList)
            .learning;
        expect(l.learn[printedKey('MLEKO X')], 'milk');
        expect(l.learn[printedKey('CHLEB Y')], 'eggs');
        expect(l.learn.containsKey(printedKey('JAJKA Z')), isFalse);
        expect(l.forget, [printedKey('JAJKA Z')]);
      },
    );

    test(
      'an open question, ticks and group unticks teach and forget nothing',
      () {
        var r = base().toggle('r0').toggleGroup(ReviewGroup.fromList);
        r = r
            .toggleGroup(ReviewGroup.fromList)
            .toggleGroup(ReviewGroup.fromList);
        expect(r.learning.learn, isEmpty);
        expect(r.learning.forget, isEmpty);
      },
    );

    test(
      'a typed name teaches the line -> that new product, only when ticked',
      () {
        var r = base().answerName('r1', ' Rye  bread ');
        expect(r.answerOf('r1'), const ReviewAnswer.newName('Rye bread'));
        expect(r.learning.learnNames, {printedKey('CHLEB Y'): 'Rye bread'});
        expect(r.learning.learn, isEmpty);
        r = r.toggle('r1');
        expect(r.learning.learnNames, isEmpty);
      },
    );

    test('an answer stays taught after an untick on screen 2', () {
      final r = base().answer('r0', ReviewAnswer.yes).toggle('r0');
      expect(r.row('r0')!.checked, isFalse);
      expect(r.learning.learn.values, ['milk']);
    });

    test('a confirmed row teaches nothing by being written', () {
      final r = _review([_item('MLEKO', match: 'Milk')]);
      expect(r.checkedCount, 1);
      expect(r.learning.learn, isEmpty);
    });

    test('one printed key answered yes and not-on-list is not forgotten', () {
      final l =
          ReceiptReview.from(
                ReceiptReading(
                  lines: [
                    candidate('MLEKO 1', 'Milk'),
                    candidate('MLEKO 2', 'Bread'),
                  ],
                ),
                products: _products,
                myMarkIds: const {},
                partnerMarkIds: const {},
              )
              .answer('r0', ReviewAnswer.yes)
              .answer('r1', ReviewAnswer.notOnList)
              .learning;
      expect(l.learn.length, 1);
      expect(l.forget, isEmpty);
    });
  });

  group('view model', () {
    test(
      'begin reads the list, choices change the review, discard clears it',
      () async {
        final container = ProviderContainer(
          overrides: [listViewModelProvider.overrideWith(_FakeList.new)],
        );
        addTearDown(container.dispose);
        final vm = container.read(receiptReviewProvider.notifier);
        // Not loaded yet: nothing starts.
        expect(
          vm.begin(ReceiptReading(lines: [_item('M', match: 'Milk')])),
          isFalse,
        );
        expect(container.read(receiptReviewProvider), isNull);

        await container.read(listViewModelProvider.future);
        expect(
          vm.begin(
            ReceiptReading(
              lines: [
                _item('M', match: 'Milk'),
                _item('S', name: 'Cheese'),
              ],
            ),
          ),
          isTrue,
        );
        var review = container.read(receiptReviewProvider)!;
        // The fake list has my mark on Milk: kept, ticked, not shown.
        expect(review.rows.first.alreadyMine, isTrue);
        expect(review.rows.first.checked, isTrue);
        expect(review.found, isEmpty);
        expect(review.fresh.single.checked, isFalse);
        vm.toggle(review.fresh.single.id);
        review = container.read(receiptReviewProvider)!;
        expect(review.fresh.single.checked, isTrue);
        vm.rename(
          container.read(receiptReviewProvider)!.fresh.single.id,
          'Bread',
        );
        review = container.read(receiptReviewProvider)!;
        expect(review.found.map((r) => r.product!.id), ['bread']);
        vm.discard();
        expect(container.read(receiptReviewProvider), isNull);
        vm.toggle('r0'); // no review: nothing happens
        expect(container.read(receiptReviewProvider), isNull);
      },
    );
  });

  group('the list against the receipt', () {
    final planned = _p('eggs', 'Eggs').copyWith(planned: true);
    final plannedBread = _p('bread', 'Bread').copyWith(planned: true);
    final plannedMilk = _p('milk', 'Milk').copyWith(planned: true);

    ReceiptReview of(
      List<ReceiptLine> lines, {
      Set<String> mine = const {},
      Set<String> partner = const {},
    }) => ReceiptReview.from(
      ReceiptReading(lines: lines),
      products: [plannedMilk, plannedBread, planned, _p('tea', 'Tea')],
      myMarkIds: mine,
      partnerMarkIds: partner,
    );

    test(
      'pointing a spare line at a planned product makes it a ticked match',
      () {
        final r = of([_item('JAJA SCIOL', name: 'Jaja')]);
        final linked = r.pick(r.fresh.single.id, planned);
        expect(linked.confirmed.single.product!.name, 'Eggs');
        expect(linked.confirmed.single.checked, isTrue);
        expect(linked.fresh, isEmpty);
      },
    );

    test('sections: candidates first, confirmed next, spare lines apart', () {
      final r = of([
        ReceiptLine(
          raw: 'A',
          kind: ReceiptLineKind.item,
          match: 'Bread',
          tier: MatchTier.check,
        ),
        _item('MLEKO', match: 'Milk'),
        _item('KOMIN', name: 'Komin'),
      ]);
      expect(r.questions.map((q) => q.candidate.name), ['Bread']);
      expect(r.confirmed.map((x) => x.name), ['Milk']);
      expect(r.fresh.map((x) => x.name), ['Komin']);
    });
  });
}

class _FakeList extends ListViewModel {
  @override
  Future<ListState> build() async => ListState(
    products: _products,
    userId: 'me',
    trips: [
      Trip(
        id: 't',
        groupId: 'g',
        userId: 'me',
        startedAt: DateTime(2026, 11, 1),
        marks: [
          TripMark(
            productId: 'milk',
            userId: 'me',
            markedAt: DateTime(2026, 11, 1),
          ),
        ],
      ),
    ],
  );
}
