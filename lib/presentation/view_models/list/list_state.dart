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
    this.autoSendAt,
    this.askedAt,
  });

  final List<Product> products;

  /// Open trips of the group: mine and the partner's.
  final List<Trip> trips;
  final String userId;

  /// Notifications from the partner that this user has not dismissed.
  final List<Notice> notices;
  final List<Plan> plans;

  /// When my idle trip is sent by itself; null without unsent marks.
  final DateTime? autoSendAt;

  /// When I last asked the group for products; null if never.
  final DateTime? askedAt;

  /// What the bell is about: products I made needed after I last told the group, that
  /// nobody has taken and about which I have said nothing, in catalog order.
  List<Product> get untold {
    final taken = {...myMarkIds, ...partnerMarkIds};
    return [
      for (final p in products)
        if (p.planned &&
            p.plannedBy == userId &&
            p.say?.by != userId &&
            p.plannedAt != null &&
            (askedAt == null || p.plannedAt!.isAfter(askedAt!)) &&
            !taken.contains(p.id))
          p,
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

  /// Who took the product, when it is not me.
  String? partnerOf(String productId) => trips
      .where(
        (t) =>
            t.userId != userId && t.marks.any((m) => m.productId == productId),
      )
      .map((t) => t.userId)
      .firstOrNull;

  /// Unsent marks of mine: the Notify button shows while there are any.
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
    autoSendAt: autoSendAt,
    askedAt: askedAt,
  );

  /// The visit fact read again (see `ListViewModel.refresh`).
  ListState withSession({DateTime? askedAt}) => ListState(
    products: products,
    trips: trips,
    userId: userId,
    notices: notices,
    plans: plans,
    autoSendAt: autoSendAt,
    askedAt: askedAt,
  );

  ListState copyWith({DateTime? autoSendAt, bool clearAutoSend = false}) =>
      ListState(
        products: products,
        trips: trips,
        userId: userId,
        notices: notices,
        plans: plans,
        autoSendAt: clearAutoSend ? null : autoSendAt ?? this.autoSendAt,
        askedAt: askedAt,
      );
}
