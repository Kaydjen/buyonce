import '../../../domain/models/amount.dart';
import '../../../domain/models/notice.dart';
import '../../../domain/models/plan.dart';
import '../../../domain/models/product.dart';
import '../../../domain/models/trip.dart';

/// Who marked a product as taken in the open trips.
enum RowMark { none, mine, partner }

class ListState {
  const ListState({
    this.products = const [],
    this.trips = const [],
    this.userId = 'me',
    this.notices = const [],
    this.plans = const [],
  });

  final List<Product> products;

  /// Open trips of the group: mine and the partner's.
  final List<Trip> trips;
  final String userId;

  /// Notifications from the partner that this user has not dismissed.
  final List<Notice> notices;
  final List<Plan> plans;

  /// What the bell asks to tell: products I made needed about which nothing has been
  /// said, by me or in answer, and that nobody has marked, in catalog order.
  List<Product> get untold {
    final marked = {...myMarkIds, ...partnerMarkIds};
    return [
      for (final p in products)
        if (p.planned &&
            p.plannedBy == userId &&
            p.say?.by != userId &&
            p.shownReply == null &&
            !marked.contains(p.id))
          p,
    ];
  }

  /// The products I have marked, in catalog order.
  List<Product> get myMarked {
    final marked = myMarkIds;
    return [
      for (final p in products)
        if (marked.contains(p.id)) p,
    ];
  }

  Set<String> get myMarkIds => {
    for (final t in trips)
      if (t.userId == userId)
        for (final m in t.marks) m.productId,
  };

  Set<String> get partnerMarkIds => {
    for (final t in trips)
      if (t.userId != userId)
        for (final m in t.marks) m.productId,
  };

  /// How much of [p] the row shows: the amount of my mark, else of the partner's mark,
  /// else what is needed.
  Amount amountOf(Product p) {
    for (final mine in [true, false]) {
      for (final t in trips) {
        if ((t.userId == userId) != mine) continue;
        for (final m in t.marks) {
          if (m.productId == p.id) return m.amount;
        }
      }
    }
    return p.need;
  }

  RowMark markOf(String productId) {
    if (myMarkIds.contains(productId)) return RowMark.mine;
    if (partnerMarkIds.contains(productId)) return RowMark.partner;
    return RowMark.none;
  }

  /// Every needed product, taken ones included until they are sent.
  List<Product> get toBuy => products.where((p) => p.planned).toList();

  /// The rows of the plan: a product only the partner has marked is not among them.
  List<Product> get planRows => [
    for (final p in products)
      if (p.planned && markOf(p.id) != RowMark.partner) p,
  ];

  /// Every row of the plan carries my mark.
  bool get planAllMarked {
    final rows = planRows;
    final mine = myMarkIds;
    return rows.isNotEmpty && rows.every((p) => mine.contains(p.id));
  }

  /// Who took the product, when it is not me.
  String? partnerOf(String productId) => trips
      .where(
        (t) =>
            t.userId != userId && t.marks.any((m) => m.productId == productId),
      )
      .map((t) => t.userId)
      .firstOrNull;

  /// Marks of mine that are not sent yet.
  bool get hasUnsent => myMarkIds.isNotEmpty;

  /// New live data of the group.
  ListState withData({
    required List<Product> products,
    required List<Trip> trips,
    required List<Plan> plans,
    required List<Notice> notices,
  }) => ListState(
    products: products,
    trips: trips,
    userId: userId,
    notices: notices,
    plans: plans,
  );
}
