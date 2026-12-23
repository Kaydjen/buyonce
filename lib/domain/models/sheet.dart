import 'amount.dart';
import 'money.dart';
import 'product.dart';
import 'receipt.dart';
import 'trip_mark.dart';

/// Where the rows of a result sheet go: into the plan, into the plan and marked as
/// mine (bought), or only into the catalog.
enum SheetTarget { plan, planAndMark, catalog }

/// One selected line of a result sheet.
class SheetRow {
  const SheetRow({
    this.productId,
    required this.name,
    this.amount = Amount.none,
    this.price,
    this.discount,
    this.printed,
  });

  /// The catalog product the line stands for; null: find it by [name] or create it.
  final String? productId;
  final String name;

  /// Replaces the amount of the product; [Amount.none] keeps it.
  final Amount amount;

  /// Kept on my mark only ([SheetTarget.planAndMark]), like [discount] and [printed].
  final Money? price;
  final Money? discount;

  /// The printed receipt line(s) behind the row.
  final String? printed;
}

/// What a sheet did: the counts for its message and what Undo takes back.
class SheetResult {
  const SheetResult({
    this.added = 0,
    this.updated = 0,
    this.marked = 0,
    this.skipped = 0,
    required this.undo,
  });

  /// Products created or brought back from the archive.
  final int added;

  /// Products that were there and changed (place, plan, amount or my mark).
  final int updated;

  /// Rows marked as mine.
  final int marked;

  /// Rows left alone because the partner has marked the product.
  final int skipped;

  final SheetUndo undo;
}

/// What one sheet wrote, as it was before and as the sheet left it: Undo takes back
/// only that, and nothing anybody changed later.
class SheetUndo {
  const SheetUndo({
    required this.groupId,
    required this.userId,
    this.created = const [],
    this.changed = const [],
    this.tripId,
    this.addedMarks = const [],
    this.changedMarks = const [],
    this.receipt,
  });

  /// The list the sheet wrote to; Undo goes there, whatever list is shown.
  final String groupId;
  final String userId;

  /// The products the sheet created, as it wrote them.
  final List<Product> created;

  /// The products that were there (the archived ones among them).
  final List<({Product before, Product after})> changed;

  /// The open trip that got marks or the receipt; null when the sheet wrote none.
  final String? tripId;

  final List<TripMark> addedMarks;
  final List<({TripMark before, TripMark after})> changedMarks;

  /// The receipt record the sheet added to the trip.
  final Receipt? receipt;

  bool get isEmpty => created.isEmpty && changed.isEmpty && tripId == null;
}
