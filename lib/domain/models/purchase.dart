import 'amount.dart';
import 'money.dart';
import 'trip.dart';
import 'trip_mark.dart';

/// What History says about the trip a purchase belongs to: where, how much, how much
/// was saved. Built once per trip and shared by its purchases.
class TripSummary {
  const TripSummary({required this.id, this.store, this.total, this.saved});

  final String id;

  /// The store(s) printed on the trip's receipts; null when no receipt names one.
  final String? store;

  /// The sum of the lines, only when EVERY shown line has a price in one currency
  /// (a partial sum would mislead); null otherwise.
  final Money? total;

  /// Line discounts plus receipt discounts in one currency; null when none is known.
  final Money? saved;

  /// True when there is anything to show.
  bool get hasContent => store != null || total != null || saved != null;
}

/// Builds the [TripSummary] of [trip] for the lines that History shows ([shown]).
TripSummary summarizeTrip(Trip trip, List<TripMark> shown) {
  final stores = <String>[];
  for (final r in trip.receipts) {
    final s = r.store?.trim();
    if (s != null && s.isNotEmpty && !stores.contains(s)) stores.add(s);
  }
  Money? total;
  if (shown.isNotEmpty && shown.every((m) => m.price != null)) {
    total = sumMoney(shown.map((m) => m.price)).single;
  }
  final discounts = [
    for (final m in shown)
      if (m.discount != null) m.discount!,
    for (final r in trip.receipts)
      if (r.discount != null) r.discount!,
  ];
  Money? saved = sumMoney(discounts).single;
  if (saved != null && saved.minor <= 0) saved = null;
  return TripSummary(
    id: trip.id,
    store: stores.isEmpty ? null : stores.join(', '),
    total: total,
    saved: saved,
  );
}

/// One purchase in the history: a product somebody took, and when.
class Purchase {
  const Purchase({
    required this.productName,
    required this.userId,
    required this.markedAt,
    this.amount = Amount.none,
    this.price,
    this.trip,
  });

  final String productName;
  final String userId;

  /// When the mark was placed (not when the trip was sent: auto-send is later).
  final DateTime markedAt;

  /// How much was taken.
  final Amount amount;

  /// What the line cost (after its discount); null = not known.
  final Money? price;

  /// The trip of this purchase; null in tests that do not care.
  final TripSummary? trip;
}
