import 'package:flutter/foundation.dart';

import '../../domain/models/amount.dart';
import '../../domain/models/notice.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_say.dart';
import '../view_models/list/list_state.dart';

/// One product row of the main screen.
@immutable
class HomeRow {
  const HomeRow({
    required this.product,
    required this.amount,
    this.marked = false,
    this.lockedBy,
  });

  final Product product;
  final Amount amount;

  /// I have marked it.
  final bool marked;

  /// Who marked it, when somebody else did and I did not: the row is locked.
  final String? lockedBy;

  bool get locked => lockedBy != null;
}

enum StripKind { bought, marked, mine }

/// What somebody has bought or marked, said in words on top of the plan.
@immutable
class PlanStrip {
  const PlanStrip(this.kind, this.userId, this.names);

  final StripKind kind;
  final String userId;

  /// Names of the products, in the order they were marked.
  final List<String> names;
}

/// In the order the groups stand in the plan.
enum PlanGroupKind {
  asks,
  asksOnSale,
  own,
  missed,
  willBuy,
  youWillBuy,
  stillToBuy,
}

@immutable
class PlanGroup {
  const PlanGroup(
    this.kind, {
    required this.rows,
    this.userIds = const [],
    this.text,
  });

  final PlanGroupKind kind;
  final List<HomeRow> rows;

  /// Who said it: several for `asks` and `asksOnSale`, one for `own`, `missed` and
  /// `willBuy`.
  final List<String> userIds;

  /// The own phrase of `own`.
  final String? text;

  /// Stable across rebuilds; also tells which rows may trade places.
  String get key => switch (kind) {
    PlanGroupKind.own => '${kind.name}:${userIds.join()}:$text',
    PlanGroupKind.missed ||
    PlanGroupKind.willBuy => '${kind.name}:${userIds.join()}',
    _ => kind.name,
  };
}

/// What both cards show.
@immutable
class HomeLayout {
  const HomeLayout({
    this.all = const [],
    this.strips = const [],
    this.groups = const [],
  });

  final List<HomeRow> all;
  final List<PlanStrip> strips;
  final List<PlanGroup> groups;

  /// Headings appear only when something is going on; else the plan is one list.
  bool get grouped =>
      strips.isNotEmpty ||
      groups.any((g) => g.kind != PlanGroupKind.stillToBuy);

  HomeRow? rowOf(String productId) {
    for (final row in all) {
      if (row.product.id == productId) return row;
    }
    for (final group in groups) {
      for (final row in group.rows) {
        if (row.product.id == productId) return row;
      }
    }
    return null;
  }
}

/// A notice and a plan written a moment apart may come from two clocks.
const _clockSlack = Duration(minutes: 5);

/// An app without the bell's choices announces products by a notice only: such a
/// notice still stands for the planning it told about.
bool _askedByNotice(Notice n, Product p) =>
    n.kind == NoticeKind.needed &&
    n.say == null &&
    n.fromUserId == p.plannedBy &&
    n.productIds.contains(p.id) &&
    (p.plannedAt == null || !p.plannedAt!.isAfter(n.sentAt.add(_clockSlack)));

/// Products in the plan. A send takes what was bought out of it, so a bought product
/// that is here is needed again and is no news as a purchase.
Set<String> _wanted(ListState s) => {
  for (final p in s.products)
    if (p.planned) p.id,
};

/// The rows of `All products` and the strips and groups of `Plan`.
HomeLayout homeLayout(ListState s) {
  final me = s.userId;
  final mine = s.myMarkIds;
  final takenBy = <String, String>{};
  for (final trip in s.trips) {
    if (trip.userId == me) continue;
    for (final mark in trip.marks) {
      if (!mine.contains(mark.productId)) takenBy[mark.productId] = trip.userId;
    }
  }
  HomeRow row(Product p) => HomeRow(
    product: p,
    amount: s.amountOf(p),
    marked: mine.contains(p.id),
    lockedBy: takenBy[p.id],
  );

  final all = <HomeRow>[];
  final askers = <String>{};
  final asks = <HomeRow>[];
  final saleAskers = <String>{};
  final onSale = <HomeRow>[];
  final own = <(String, String), List<HomeRow>>{};
  final missed = <String, List<HomeRow>>{};
  final willBuy = <String, List<HomeRow>>{};
  final youWillBuy = <HomeRow>[];
  final rest = <HomeRow>[];

  for (final p in s.products) {
    if (!p.planned || takenBy.containsKey(p.id)) {
      all.add(row(p));
      continue;
    }
    final say = p.wordsFor(me);
    final by = say?.by;
    // Words that say nothing to me ("told" by another) are still words: no notice
    // of an old app stands in for them.
    final silent = p.shownSay == null && p.shownReply == null;
    switch (say?.kind) {
      case SayKind.ask when by != me:
        askers.add(by!);
        asks.add(row(p));
      case SayKind.sale when by != me:
        saleAskers.add(by!);
        onSale.add(row(p));
      case SayKind.text when by != me && (say!.text?.isNotEmpty ?? false):
        (own[(by!, say.text!)] ??= []).add(row(p));
      case SayKind.missed when by != me:
        (missed[by!] ??= []).add(row(p));
      case SayKind.buy when by != me:
        (willBuy[by!] ??= []).add(row(p));
      case SayKind.buy:
        youWillBuy.add(row(p));
      case null when silent && p.plannedBy != me:
        final told = s.notices.where((n) => _askedByNotice(n, p));
        if (told.isEmpty) {
          rest.add(row(p));
        } else {
          askers.add(told.first.fromUserId);
          asks.add(row(p));
        }
      default:
        rest.add(row(p));
    }
  }

  final bought = <String, Set<String>>{};
  final wanted = _wanted(s);
  for (final n in s.notices) {
    if (n.kind == NoticeKind.bought) {
      (bought[n.fromUserId] ??= {}).addAll(
        n.productIds.where((id) => !wanted.contains(id)),
      );
    }
  }
  final theirs = <String, Set<String>>{};
  for (final trip in s.trips) {
    if (trip.userId == me) continue;
    for (final mark in trip.marks) {
      (theirs[trip.userId] ??= {}).add(mark.productId);
    }
  }
  // My marks in the plan are rows with a check; those outside it would leave the plan
  // silent while the others read that I marked them.
  final myOutside = {...mine.where((id) => !wanted.contains(id))};
  final names = {for (final p in s.products) p.id: p.name};
  List<PlanStrip> strips(StripKind kind, Map<String, Set<String>> byUser) => [
    for (final e in byUser.entries)
      if ([for (final id in e.value) ?names[id]] case final list
          when list.isNotEmpty)
        PlanStrip(kind, e.key, list),
  ];

  return HomeLayout(
    all: all,
    strips: [
      ...strips(StripKind.bought, bought),
      ...strips(StripKind.marked, theirs),
      ...strips(StripKind.mine, {me: myOutside}),
    ],
    groups: [
      if (asks.isNotEmpty)
        PlanGroup(PlanGroupKind.asks, rows: asks, userIds: [...askers]),
      if (onSale.isNotEmpty)
        PlanGroup(
          PlanGroupKind.asksOnSale,
          rows: onSale,
          userIds: [...saleAskers],
        ),
      for (final e in own.entries)
        PlanGroup(
          PlanGroupKind.own,
          rows: e.value,
          userIds: [e.key.$1],
          text: e.key.$2,
        ),
      for (final e in missed.entries)
        PlanGroup(PlanGroupKind.missed, rows: e.value, userIds: [e.key]),
      for (final e in willBuy.entries)
        PlanGroup(PlanGroupKind.willBuy, rows: e.value, userIds: [e.key]),
      if (youWillBuy.isNotEmpty)
        PlanGroup(PlanGroupKind.youWillBuy, rows: youWillBuy),
      if (rest.isNotEmpty) PlanGroup(PlanGroupKind.stillToBuy, rows: rest),
    ],
  );
}

enum NewsKind { asks, asksOnSale, own, missed, willBuy, bought }

/// One thing another member told or did that the plan shows.
@immutable
class NewsEvent {
  const NewsEvent({
    required this.key,
    required this.kind,
    required this.userId,
    required this.at,
    required this.productIds,
    this.text,
  });

  /// Stays the same for the same telling, so a phone can remember it was seen.
  final String key;
  final NewsKind kind;
  final String userId;
  final String? text;
  final DateTime at;
  final List<String> productIds;

  /// Events of one sort add up in the note. Requests of several people are one
  /// sort; a promise, a "didn't buy", a phrase or a purchase belongs to its author.
  Object get sort => switch (kind) {
    NewsKind.asks || NewsKind.asksOnSale => kind,
    NewsKind.own => (kind, userId, text),
    _ => (kind, userId),
  };
}

/// Everything of the others that `Plan` shows now.
List<NewsEvent> newsEvents(ListState s) {
  final events = <NewsEvent>[];
  for (final p in s.products) {
    if (!p.planned) continue;
    final say = p.wordsFor(s.userId);
    if (say == null) {
      if (p.shownSay != null || p.shownReply != null) continue;
      for (final n in s.notices) {
        if (_askedByNotice(n, p)) {
          events.add(
            NewsEvent(
              key: 'notice:${n.id}:${p.id}',
              kind: NewsKind.asks,
              userId: n.fromUserId,
              at: n.sentAt,
              productIds: [p.id],
            ),
          );
        }
      }
      continue;
    }
    if (say.by == s.userId) continue;
    final kind = switch (say.kind) {
      SayKind.ask => NewsKind.asks,
      SayKind.sale => NewsKind.asksOnSale,
      SayKind.buy => NewsKind.willBuy,
      SayKind.missed => NewsKind.missed,
      SayKind.text => NewsKind.own,
      SayKind.told => null,
    };
    if (kind == null) continue;
    events.add(
      NewsEvent(
        key: 'say:${p.id}:${say.at.millisecondsSinceEpoch}',
        kind: kind,
        userId: say.by,
        text: say.text,
        at: say.at,
        productIds: [p.id],
      ),
    );
  }
  for (final n in s.notices) {
    if (n.kind != NoticeKind.bought) continue;
    events.add(
      NewsEvent(
        key: 'notice:${n.id}',
        kind: NewsKind.bought,
        userId: n.fromUserId,
        at: n.sentAt,
        productIds: n.productIds,
      ),
    );
  }
  return events;
}

/// The note over `All products`: the latest sort of news not seen in `Plan` yet.
@immutable
class HomeNews {
  const HomeNews({
    required this.kind,
    required this.userIds,
    required this.names,
    this.text,
  });

  final NewsKind kind;
  final List<String> userIds;
  final String? text;

  /// Names of the products.
  final List<String> names;
}

/// [seen] holds the keys of the events this phone has shown in `Plan`.
HomeNews? homeNews(ListState s, Set<String> seen) {
  // Bought products that are needed again and wishes somebody else has already marked
  // stand under no such words in the plan.
  final wanted = _wanted(s);
  final taken = s.partnerMarkIds.difference(s.myMarkIds);
  bool current(NewsEvent e, String id) =>
      !(e.kind == NewsKind.bought ? wanted : taken).contains(id);
  final unseen = [
    for (final e in newsEvents(s))
      if (!seen.contains(e.key) && e.productIds.any((id) => current(e, id))) e,
  ];
  if (unseen.isEmpty) return null;
  var latest = unseen.first;
  for (final e in unseen) {
    if (e.at.isAfter(latest.at)) latest = e;
  }
  final same = [
    for (final e in unseen)
      if (e.sort == latest.sort) e,
  ];
  final ids = {
    for (final e in same) ...e.productIds.where((id) => current(e, id)),
  };
  final names = [
    for (final p in s.products)
      if (ids.contains(p.id)) p.name,
  ];
  if (names.isEmpty) return null;
  return HomeNews(
    kind: latest.kind,
    userIds: [
      ...{for (final e in same) e.userId},
    ],
    text: latest.text,
    names: names,
  );
}
