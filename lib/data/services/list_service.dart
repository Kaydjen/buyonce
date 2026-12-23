import 'dart:typed_data';

import '../../core/utils/result.dart';
import '../../domain/models/notice.dart';
import '../../domain/models/plan.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_say.dart';
import '../../domain/models/trip.dart';

/// A write the server refused or never confirmed. The write itself already showed on
/// the screen (local-first); the streams then show the real data again.
class ListWriteError {
  const ListWriteError(this.error);
  final Object error;
}

/// Storage of products, trips, plans and notices of the groups.
///
/// Local-first contract (the Firestore service follows it too):
/// - a `watch*` stream emits the current value to a new listener, then every change,
///   and a local write shows in it at once, before the server answered;
/// - a write method completes as soon as the write is applied locally. It never waits
///   for the server, so an offline write does not hang; a refusal comes later through
///   [writeErrors] and the streams show the real data again;
/// - a `get*` method answers from the local data (the live listeners keep it fresh),
///   not from a round trip to the server, so an action does not wait before it writes.
///
/// Writes are split by what the security rules tell apart: a document is created with
/// fixed starting values and updated only in some fields. The server alone writes
/// `usage`, the notices and the "finalized" state of a sent trip (the Worker);
/// [closeTrip] and [tell] only stand in for it in the in-memory service.
abstract class ListService {
  Stream<Result<List<Product>>> watchProducts(String groupId);

  /// Every open trip of the group: one per member who has unsent marks.
  Stream<Result<List<Trip>>> watchOpenTrips(String groupId);

  Stream<Result<List<Plan>>> watchPlans(String groupId);

  Stream<Result<List<Notice>>> watchNotices(String groupId);

  /// Writes that failed after they were shown.
  Stream<ListWriteError> get writeErrors;

  /// False while the service cannot reach the server; true at the start.
  Stream<bool> get online;

  Future<Result<DateTime?>> getAskedAt(String groupId, String userId);

  Future<Result<List<Product>>> getProducts(String groupId);

  /// A new product; `usage` starts at 0 whatever the model says.
  Future<Result<void>> createProduct(Product product);

  /// Name, position, the planned state, need and say of an existing product (never
  /// `usage`). Of [Product.say] only a removal and the writer's own words are written.
  Future<Result<void>> updateProduct(Product product);

  /// Several updates in one write: all of them or none.
  Future<Result<void>> updateProducts(List<Product> products);

  /// Products and one trip in one write: new products, updates of existing ones,
  /// products removed for good (with their photos), a new trip or the new marks and
  /// receipts of an open one.
  Future<Result<void>> writeAll(
    String groupId, {
    List<Product> created = const [],
    List<Product> updated = const [],
    List<Product> deleted = const [],
    Trip? newTrip,
    Trip? changedTrip,
  });

  /// The large photo of a product (read when the user opens it, never in a stream);
  /// `Ok(null)` when there is none.
  Future<Result<Uint8List?>> getPhoto(String groupId, String productId);

  /// Stores [bytes] as the photo of the product and sets its `hasPhoto` flag in one
  /// write (a replacement overwrites).
  Future<Result<void>> setPhoto(
    String groupId,
    String productId,
    Uint8List bytes,
  );

  /// Removes the photo and clears the flag.
  Future<Result<void>> deletePhoto(String groupId, String productId);

  Future<Result<List<Plan>>> getPlans(String groupId);

  /// A new plan; the server stamps `createdAt`.
  Future<Result<void>> createPlan(Plan plan);

  /// Pins or unpins a plan, or refreshes its date (the server stamps `createdAt`).
  Future<Result<void>> updatePlan(Plan plan);

  Future<Result<void>> deletePlan(Plan plan);

  Future<Result<List<Notice>>> getNotices(String groupId);

  /// The recipient dismisses a notice.
  Future<Result<void>> markNoticeSeen(Notice notice);

  /// The open trips plus the [limit] latest sent ones (history, "recent" sort).
  Future<Result<List<Trip>>> getTrips(String groupId, {required int limit});

  /// With [fresh] the server is asked and no answer is a failure: the local copy of a
  /// group that is not shown can hold a trip that is closed by now.
  Future<Result<List<Trip>>> getOpenTrips(String groupId, {bool fresh = false});

  /// The first mark of a user opens a trip.
  Future<Result<void>> createTrip(Trip trip);

  /// Replaces the marks of the user's open trip.
  Future<Result<void>> updateTripMarks(Trip trip);

  /// The time the server sends the open [trip] by itself (the app may be dead by then);
  /// null removes it.
  Future<Result<void>> setAutoSendAt(Trip trip, DateTime? at);

  /// Sends the trip: it closes, the planned flags of its products are cleared, and the
  /// server counts the trip in `usage` and tells [notify] (the Worker; the
  /// in-memory service does all of it, the Firestore one only closes the trip and
  /// clears the flags). With [quiet] the server has no part in it: nobody is told and
  /// `usage` stays.
  Future<Result<void>> closeTrip(
    Trip trip, {
    required List<String> notify,
    bool quiet = false,
  });

  /// The bell: writes [say] on the products and remembers when [userId] told the
  /// group, in one write, then tells [notify] (the notices are the server's, see
  /// [closeTrip]).
  Future<Result<void>> tell(
    String groupId,
    String userId,
    List<String> productIds,
    ProductSay say, {
    required List<String> notify,
  });

  /// Removes everything the group owns.
  Future<Result<void>> deleteGroupData(String groupId);

  /// A member left: the open trip and the unread notices of that user go; the sent
  /// trips stay, they are the group's history.
  Future<Result<void>> deleteMemberData(String groupId, String userId);
}
