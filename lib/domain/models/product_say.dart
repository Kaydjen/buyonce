/// What a member told the group about a product: asks to buy it, asks to buy it only
/// at a discount ([sale]), will buy it, did not buy it ([missed]), wrote an own phrase,
/// or [told]: the group knows already and no heading is shown for it.
enum SayKind { ask, sale, buy, missed, text, told }

/// The words of one member about a needed product. They are cleared when the product
/// leaves the plan, is planned anew or goes with a sent trip.
class ProductSay {
  const ProductSay({
    required this.by,
    required this.kind,
    this.text,
    required this.at,
  });

  /// The longest own phrase the server accepts.
  static const maxText = 120;

  final String by;
  final SayKind kind;

  /// The own phrase; only with [SayKind.text].
  final String? text;

  /// The server's time; "now" while the write is on its way.
  final DateTime at;

  /// The same words by the same member. [at] does not count: until the server has
  /// answered it reads differently on every read.
  bool sameAs(ProductSay? other) =>
      other != null &&
      other.by == by &&
      other.kind == kind &&
      other.text == text;

  @override
  bool operator ==(Object other) =>
      other is ProductSay && sameAs(other) && other.at == at;

  @override
  int get hashCode => Object.hash(by, kind, text, at);
}
