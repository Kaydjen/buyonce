import 'package:buyonce/domain/models/notice.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/domain/models/trip_mark.dart';
import 'package:buyonce/presentation/home/home_layout.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime.utc(2026, 11, 1, 10);

Product _product(String name, {String? by, SayKind? say, String? text}) =>
    Product(
      id: name,
      groupId: 'g',
      name: name,
      position: 1,
      planned: by != null,
      plannedBy: by,
      plannedAt: by == null ? null : _at,
      say: say == null
          ? null
          : ProductSay(by: by ?? 'me', kind: say, text: text, at: _at),
    );

/// Needed by [by], answered by [from].
Product _replied(String name, String by, String from, SayKind kind) =>
    _product(name, by: by).copyWith(
      reply: ProductSay(by: from, kind: kind, at: _at),
    );

Trip _trip(String user, List<String> ids) => Trip(
  id: 'trip-$user',
  groupId: 'g',
  userId: user,
  startedAt: _at,
  marks: [
    for (final id in ids) TripMark(productId: id, userId: user, markedAt: _at),
  ],
);

Notice _notice(
  String id,
  String from,
  List<String> ids, {
  NoticeKind kind = NoticeKind.bought,
}) => Notice(
  id: id,
  groupId: 'g',
  toUserId: 'me',
  fromUserId: from,
  productIds: ids,
  sentAt: _at.add(const Duration(minutes: 1)),
  kind: kind,
);

List<String> _groups(HomeLayout layout) => [
  for (final g in layout.groups)
    '${g.kind.name} ${g.userIds.join('+')}: '
        '${g.rows.map((r) => r.product.id).join(', ')}',
];

void main() {
  test('alone the plan has no headings', () {
    final layout = homeLayout(
      ListState(
        products: [
          _product('Milk', by: 'me'),
          _product('Bread'),
        ],
      ),
    );
    expect(layout.grouped, isFalse);
    expect(_groups(layout), ['stillToBuy : Milk']);
    expect([for (final r in layout.all) r.product.id], ['Bread']);
  });

  test('the plan groups what was said, own requests of several in one', () {
    final layout = homeLayout(
      ListState(
        products: [
          _product('Milk', by: 'anna', say: SayKind.ask),
          _product('Eggs', by: 'oleh', say: SayKind.ask),
          _product('Fish', by: 'anna', say: SayKind.sale),
          _product('Salt', by: 'anna', say: SayKind.text, text: 'for soup'),
          _product('Tea', by: 'anna', say: SayKind.buy),
          _product('Jam', by: 'me', say: SayKind.buy),
          _product('Rice', by: 'me', say: SayKind.ask),
          _product('Soap', by: 'anna', say: SayKind.told),
        ],
      ),
    );
    expect(_groups(layout), [
      'asks anna+oleh: Milk, Eggs',
      'asksOnSale anna: Fish',
      'own anna: Salt',
      'willBuy anna: Tea',
      'youWillBuy : Jam',
      'stillToBuy : Rice, Soap',
    ]);
    expect(layout.groups[2].text, 'for soup');
  });

  test('a request of an older app is known by its notice', () {
    final layout = homeLayout(
      ListState(
        products: [_product('Milk', by: 'anna')],
        notices: [
          _notice('n', 'anna', ['Milk'], kind: NoticeKind.needed),
        ],
      ),
    );
    expect(_groups(layout), ['asks anna: Milk']);
  });

  test('what only others marked is locked in All and listed on top', () {
    final layout = homeLayout(
      ListState(
        products: [
          _product('Milk', by: 'me'),
          _product('Bread', by: 'me'),
          _product('Eggs'),
        ],
        trips: [
          _trip('anna', ['Milk', 'Bread']),
          _trip('me', ['Bread']),
        ],
        notices: [
          _notice('n', 'oleh', ['Eggs']),
        ],
      ),
    );
    expect(layout.rowOf('Milk')!.lockedBy, 'anna');
    expect([for (final r in layout.all) r.product.id], ['Milk', 'Eggs']);
    // Marked by both: my own row, not locked.
    expect(_groups(layout), ['stillToBuy : Bread']);
    expect(layout.groups.single.rows.single.marked, isTrue);
    expect(
      [for (final s in layout.strips) '${s.kind.name} ${s.userId} ${s.names}'],
      ['bought oleh [Eggs]', 'marked anna [Milk, Bread]'],
    );
  });

  test('replies are grouped, "not bought" before "will buy"', () {
    final layout = homeLayout(
      ListState(
        products: [
          _replied('Milk', 'me', 'anna', SayKind.buy),
          _replied('Eggs', 'me', 'anna', SayKind.missed),
          _replied('Fish', 'anna', 'oleh', SayKind.missed),
        ],
      ),
    );
    expect(_groups(layout), [
      'missed anna: Eggs',
      'missed oleh: Fish',
      'willBuy anna: Milk',
    ]);
    final news = homeNews(
      ListState(products: [_replied('Eggs', 'me', 'anna', SayKind.missed)]),
      {},
    )!;
    expect(
      [news.kind, news.userIds],
      [
        NewsKind.missed,
        ['anna'],
      ],
    );
  });

  test('what I marked outside the plan is listed on top of my plan', () {
    final layout = homeLayout(
      ListState(
        products: [
          _product('Milk', by: 'me'),
          _product('Bread'),
        ],
        trips: [
          _trip('me', ['Milk', 'Bread']),
        ],
      ),
    );
    expect(
      [for (final s in layout.strips) '${s.kind.name} ${s.names}'],
      ['mine [Bread]'],
    );
    expect(_groups(layout), ['stillToBuy : Milk']);
  });

  test('a bought product that is needed again is not listed as bought', () {
    ListState state({required bool milkAgain}) => ListState(
      products: [
        _product('Milk', by: milkAgain ? 'anna' : null),
        _product('Bread'),
      ],
      notices: [
        _notice('n', 'anna', ['Milk']),
        _notice('m', 'anna', ['Bread']),
      ],
    );
    final before = state(milkAgain: false), after = state(milkAgain: true);
    expect(homeLayout(before).strips.single.names, ['Milk', 'Bread']);
    expect(homeLayout(after).strips.single.names, ['Bread']);
    expect(homeNews(after, {})!.names, ['Bread']);
    // Nothing else was bought: neither the strip nor the note is left.
    expect(homeNews(after, {'notice:m'}), isNull);
    final only = ListState(
      products: after.products,
      notices: [after.notices.first],
    );
    expect(homeLayout(only).strips, isEmpty);
  });

  test('a wish its author has already taken is not news', () {
    final state = ListState(
      products: [_product('Milk', by: 'anna', say: SayKind.buy)],
      trips: [
        _trip('anna', ['Milk']),
      ],
    );
    expect(homeNews(state, {}), isNull);
  });

  test('news is what was not seen, one kind at a time', () {
    final state = ListState(
      products: [
        _product('Milk', by: 'anna', say: SayKind.ask),
        _product('Eggs', by: 'oleh', say: SayKind.ask),
        _product('Jam', by: 'me', say: SayKind.ask),
      ],
    );
    final events = newsEvents(state);
    final news = homeNews(state, {})!;
    expect(news.kind, NewsKind.asks);
    expect(news.userIds, ['anna', 'oleh']);
    expect(news.names, ['Milk', 'Eggs']);
    expect(homeNews(state, {for (final e in events) e.key}), isNull);
    expect(homeNews(state, {events.first.key})!.names, ['Eggs']);

    final later = ListState(
      products: [...state.products, _product('Bread')],
      notices: [
        _notice('n', 'anna', ['Bread']),
      ],
    );
    expect(homeNews(later, {})!.kind, NewsKind.bought);
  });
}
