import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/clip.dart';
import '../../core/utils/new_id.dart';
import '../../core/utils/photo_fit.dart';
import '../../core/utils/result.dart';
import '../../core/utils/result_x.dart';
import '../../domain/models/amount.dart';
import '../../domain/models/group.dart';
import '../../domain/models/money.dart';
import '../../domain/models/notice.dart';
import '../../domain/models/plan.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_names.dart';
import '../../domain/models/product_say.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/receipt.dart';
import '../../domain/models/receipt_review.dart';
import '../../domain/models/sheet.dart';
import '../../domain/models/sort_key.dart';
import '../../domain/models/trip.dart';
import '../../domain/models/trip_mark.dart';
import '../services/identity.dart';
import '../services/list_service.dart';
import 'group_repository.dart';

class ListRepository {
  ListRepository(this._service, this._groups, {this.groupId = defaultGroupId});
  final ListService _service;
  final GroupRepository _groups;
  final String groupId;

  /// The products the lists show: the deleted ones (the archive) are not among them.
  Future<Result<List<Product>>> getProducts() =>
      _service.getProducts(groupId).map(_inCatalogOrder);

  static List<Product> _inCatalogOrder(List<Product> products) => [
    for (final p in products)
      if (!p.deleted) p,
  ]..sort(byPosition);

  /// The deleted products, the latest deleted first.
  static List<Product> _archived(List<Product> products) =>
      [
        for (final p in products)
          if (p.deleted) p,
      ]..sort((a, b) {
        final x = a.deletedAt, y = b.deletedAt;
        if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
        return y.compareTo(x);
      });

  static List<Plan> _templatesFirst(List<Plan> plans) =>
      [...plans]..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });

  static List<Notice> Function(List<Notice>) _unseenFor(String userId) =>
      (all) =>
          all.where((n) => n.toUserId == userId && !n.seen).toList()
            ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  /// Live data of the group (see [ListService]): the current value first, then every
  /// change, my own writes included, before the server has answered.
  Stream<Result<List<Product>>> watchProducts() =>
      _service.watchProducts(groupId).map((r) => r.map(_inCatalogOrder));

  /// The deleted products of the group, the latest deleted first.
  Stream<Result<List<Product>>> watchArchive() =>
      _service.watchProducts(groupId).map((r) => r.map(_archived));

  Stream<Result<List<Trip>>> watchOpenTrips() =>
      _service.watchOpenTrips(groupId);

  Stream<Result<List<Plan>>> watchPlans() =>
      _service.watchPlans(groupId).map((r) => r.map(_templatesFirst));

  Stream<Result<List<Notice>>> watchNotices(String userId) =>
      _service.watchNotices(groupId).map((r) => r.map(_unseenFor(userId)));

  /// Writes (of any group) that were shown and then refused.
  Stream<ListWriteError> get writeErrors => _service.writeErrors;

  /// False while the app cannot reach the server.
  Stream<bool> get online => _service.online;

  /// Open trips of the whole group: my marks and the partner's.
  Future<Result<List<Trip>>> getOpenTrips() => _service.getOpenTrips(groupId);

  /// How many sent trips contained each product.
  Future<Result<Map<String, int>>> getUsage() => _service
      .getProducts(groupId)
      .map((products) => {for (final p in products) p.id: p.usage});

  /// Every mark of every trip, sent or still open, newest first. A mark that was taken
  /// back is not in the trip any more, so it is not here.
  Future<Result<List<Purchase>>> getHistory() async {
    final products = await _service.getProducts(groupId);
    if (products case Failure(:final error)) return Failure(error);
    final names = {
      for (final p in (products as Ok<List<Product>>).value) p.id: p.name,
    };
    return _service.getTrips(groupId, limit: historyTripLimit).map((trips) {
      final all = <Purchase>[];
      for (final trip in trips) {
        final shown = [
          for (final m in trip.marks)
            if (names[m.productId] != null) m,
        ];
        final summary = summarizeTrip(trip, shown);
        for (final m in shown) {
          all.add(
            Purchase(
              productName: names[m.productId]!,
              userId: m.userId,
              markedAt: m.markedAt,
              amount: m.amount,
              price: m.price,
              trip: summary,
            ),
          );
        }
      }
      all.sort((a, b) => b.markedAt.compareTo(a.markedAt));
      return all;
    });
  }

  /// The large photo of a product, null when there is none.
  Future<Result<Uint8List?>> getPhoto(String productId) =>
      _service.getPhoto(groupId, productId);

  /// Keeps [bytes] as the photo of the product (a replacement overwrites). A photo too
  /// big is made smaller first; one that cannot be read or made small fails.
  Future<Result<void>> setPhoto(String productId, Uint8List bytes) async {
    final fitted = await fitProductPhoto(bytes);
    if (fitted == null) return Failure(StateError('Not a usable photo'));
    return _service.setPhoto(groupId, productId, fitted);
  }

  Future<Result<void>> removePhoto(String productId) =>
      _service.deletePhoto(groupId, productId);

  /// A new product goes before the first or after the last one; positions may go negative.
  /// [userId] is who plans the product; it matters when [planned] is true.
  Future<Result<Product>> addProduct(
    String name, {
    required bool planned,
    bool atStart = false,
    String? userId,
  }) => _service.getProducts(groupId).andThen((products) async {
    final position = atStart
        ? products.fold(0.0, (m, p) => p.position < m ? p.position : m) - 1
        : products.fold(-1.0, (m, p) => p.position > m ? p.position : m) + 1;
    // The name of a deleted product brings that product back, with its usage.
    final back = products
        .where((p) => p.deleted && ProductNames.same(p.name, name))
        .firstOrNull;
    if (back != null) {
      final restored = back.copyWith(
        name: ProductNames.normalize(name),
        deleted: false,
        position: position,
        planned: planned,
        plannedBy: planned ? userId : null,
        plannedAt: planned ? DateTime.now() : null,
      );
      return (await _service.updateProduct(restored)).map((_) => restored);
    }
    final product = Product(
      id: newId(),
      groupId: groupId,
      name: clip(name, maxProductNameLength),
      position: position,
      planned: planned,
      plannedBy: planned ? userId : null,
      plannedAt: planned ? DateTime.now() : null,
    );
    return (await _service.createProduct(product)).map((_) => product);
  });

  /// Makes [names] needed, the first name on top. A catalog name just becomes needed, a
  /// name that is already needed changes nothing, an unknown one is created; names are
  /// compared without case. Returns how many products changed.
  Future<Result<int>> addProducts(List<String> names, String userId) async {
    final first = <String, String>{};
    for (final raw in names) {
      final name = raw.trim();
      if (name.isNotEmpty) first.putIfAbsent(name.toLowerCase(), () => name);
    }
    final products = await _service.getProducts(groupId);
    if (products case Failure(:final error)) return Failure(error);
    final all = (products as Ok<List<Product>>).value;
    // A deleted product is found by its name too (it comes back); an active product of
    // the same name wins.
    final byName = {
      for (final p in all.where((p) => p.deleted)) p.name.toLowerCase(): p,
      for (final p in all.where((p) => !p.deleted)) p.name.toLowerCase(): p,
    };
    var changed = 0;
    // Each new product goes before all others, so the last name is added first.
    for (final entry in first.entries.toList().reversed) {
      final existing = byName[entry.key];
      final Result<void> saved;
      if (existing == null) {
        saved = await addProduct(
          entry.value,
          planned: true,
          atStart: true,
          userId: userId,
        );
      } else if (existing.deleted) {
        final fresh = await _service.getProducts(groupId);
        if (fresh case Failure(:final error)) return Failure(error);
        final top =
            (fresh as Ok<List<Product>>).value.fold(
              0.0,
              (m, p) => p.position < m ? p.position : m,
            ) -
            1;
        saved = await _service.updateProduct(
          existing.copyWith(
            deleted: false,
            position: top,
            planned: true,
            plannedBy: userId,
            plannedAt: DateTime.now(),
          ),
        );
      } else if (existing.planned) {
        continue;
      } else {
        saved = await setPlanned(existing, true, userId);
      }
      if (saved case Failure(:final error)) return Failure(error);
      changed++;
    }
    return Ok(changed);
  }

  /// Changes [product] as it is stored now, not as the caller saw it: the need and the
  /// say another member wrote meanwhile must not be written over.
  Future<Result<void>> _change(
    Product product,
    Product Function(Product current, List<Product> all) change,
  ) => _service.getProducts(groupId).andThen((all) {
    final current = all.where((p) => p.id == product.id).firstOrNull ?? product;
    return _service.updateProduct(change(current, all));
  });

  /// The position above every product, the archived ones included.
  static double _top(List<Product> products) =>
      products.fold(0.0, (m, p) => p.position < m ? p.position : m);

  /// [product] as it leaves the plan by the hand of [userId]. Need stays. A "will buy"
  /// does not survive: the author's own becomes "told" (the group knows), another
  /// member's is removed.
  static Product _unplanned(Product product, String userId) {
    final next = product.copyWith(planned: false);
    final say = product.say;
    if (!product.planned || say?.kind != SayKind.buy) return next;
    return say!.by == userId
        ? next.copyWith(
            say: ProductSay(by: userId, kind: SayKind.told, at: DateTime.now()),
          )
        : next.copyWith(clearSay: true);
  }

  /// A new name for [product] (cleaned by [ProductNames]; the caller has checked it).
  Future<Result<void>> renameProduct(Product product, String name) => _change(
    product,
    (current, _) => current.copyWith(name: ProductNames.normalize(name)),
  );

  /// Takes the product out of the lists (the archive): it stops being needed, and the
  /// user's own mark of it leaves the open trip (a partner's mark stays).
  Future<Result<void>> deleteProduct(Product product, String userId) async {
    final unmarked = await setMarks([product.id], userId, marked: false);
    if (unmarked case Failure(:final error)) return Failure(error);
    return _change(
      product,
      (current, _) => _unplanned(
        current,
        userId,
      ).copyWith(deleted: true, deletedAt: DateTime.now()),
    );
  }

  /// Undo of [deleteProduct]: [original] (as it was before) is back, planned again by
  /// [userId] when it was needed.
  Future<Result<void>> undeleteProduct(Product original, String userId) =>
      _change(original, (current, _) {
        // Only my own words can be written back.
        final say = original.say?.by == userId ? original.say : current.say;
        return original.copyWith(
          deleted: false,
          plannedBy: original.planned ? userId : null,
          plannedAt: original.planned ? DateTime.now() : null,
          say: say,
          clearSay: say == null,
        );
      });

  /// Brings an archived product back under [name], not needed, on top of the list; its
  /// usage is kept.
  Future<Result<void>> restoreProduct(Product archived, String name) => _change(
    archived,
    (current, all) => current.copyWith(
      name: ProductNames.normalize(name),
      deleted: false,
      planned: false,
      position: _top(all) - 1,
    ),
  );

  /// Planning records [userId] and the time (a product already planned keeps both);
  /// un-planning clears them, keeps the need and applies the say rule (see
  /// [_unplanned]). With [onTop] the product also moves above all others, in the same
  /// write.
  Future<Result<void>> setPlanned(
    Product product,
    bool planned,
    String userId, {
    bool onTop = false,
  }) => _change(product, (current, all) {
    final next = !planned
        ? _unplanned(current, userId)
        : current.planned
        ? current
        : current.copyWith(
            planned: true,
            plannedBy: userId,
            plannedAt: DateTime.now(),
          );
    return onTop ? next.copyWith(position: _top(all) - 1) : next;
  });

  /// Pinned plans (templates) first, then the newest.
  Future<Result<List<Plan>>> getPlans() =>
      _service.getPlans(groupId).map(_templatesFirst);

  /// Makes the plan's products needed, in one write.
  Future<Result<void>> applyPlan(Plan plan, String userId) =>
      _service.getProducts(groupId).andThen((products) {
        final byId = {for (final p in products) p.id: p};
        final now = DateTime.now();
        return _service.updateProducts([
          for (final id in plan.productIds)
            if (byId[id] case final p? when !p.planned && !p.deleted)
              p.copyWith(planned: true, plannedBy: userId, plannedAt: now),
        ]);
      });

  Future<Result<void>> deletePlan(Plan plan) => _service.deletePlan(plan);

  /// Undo of [deletePlan]: the same plan comes back.
  Future<Result<void>> restorePlan(Plan plan) => _service.createPlan(plan);

  Future<Result<void>> setPinned(Plan plan, bool pinned) =>
      _service.updatePlan(plan.copyWith(pinned: pinned));

  static Plan? _sameSet(List<Plan> plans, Set<String> ids) => plans
      .where(
        (p) =>
            p.productIds.length == ids.length &&
            p.productIds.toSet().containsAll(ids),
      )
      .firstOrNull;

  /// Makes the set of products a template; an identical plan is pinned instead of
  /// being doubled. Returns the id of the template.
  Future<Result<String>> saveTemplate(List<String> ids) =>
      _service.getPlans(groupId).andThen((plans) async {
        final same = _sameSet(plans, ids.toSet());
        final plan =
            same?.copyWith(pinned: true) ??
            Plan(
              id: newId(),
              groupId: groupId,
              productIds: ids,
              createdAt: DateTime.now(),
              pinned: true,
            );
        final written = same == null
            ? await _service.createPlan(plan)
            : await _service.updatePlan(plan);
        return written.map((_) => plan.id);
      });

  /// Saves the set of sent products as a plan; an identical set only refreshes its date.
  Future<Result<void>> _recordPlan(List<String> ids) async {
    if (ids.isEmpty) return const Ok<void>(null);
    return _service.getPlans(groupId).andThen((plans) {
      final same = _sameSet(plans, ids.toSet());
      final now = DateTime.now();
      return same == null
          ? _service.createPlan(
              Plan(
                id: newId(),
                groupId: groupId,
                productIds: ids,
                createdAt: now,
              ),
            )
          : _service.updatePlan(same.copyWith(createdAt: now));
    });
  }

  /// Stores the given product order as manual positions 0, 1, 2... (one write per
  /// product that changes). Used by the one-off sort and when a gap has run out.
  Future<Result<void>> reorder(List<String> orderedIds) =>
      _service.getProducts(groupId).andThen((products) {
        final byId = {for (final p in products) p.id: p};
        return _service.updateProducts([
          for (var i = 0; i < orderedIds.length; i++)
            if (byId[orderedIds[i]] case final p? when p.position != i)
              p.copyWith(position: i.toDouble()),
        ]);
      });

  /// Moves one product between its new neighbours: [above] is the product that will be
  /// right above it, [below] the one right below (null at the ends). One write: the
  /// position becomes the middle of the neighbours. When the neighbours are not apart
  /// ([minGap]), the whole list is numbered again once.
  Future<Result<void>> moveProduct(
    String productId, {
    String? above,
    String? below,
  }) => _service.getProducts(groupId).andThen((products) {
    final sorted = [...products]..sort(byPosition);
    final byId = {for (final p in sorted) p.id: p};
    final moved = byId[productId];
    if (moved == null) return Future.value(const Ok<void>(null));
    final top = above == null ? null : byId[above]?.position;
    final bottom = below == null ? null : byId[below]?.position;
    final double position;
    if (top != null && bottom != null) {
      if (bottom - top < minGap) {
        final ids = [for (final p in sorted) p.id]..remove(productId);
        ids.insert(ids.indexOf(above!) + 1, productId);
        return reorder(ids);
      }
      position = (top + bottom) / 2;
    } else if (top != null) {
      position = top + 1;
    } else if (bottom != null) {
      position = bottom - 1;
    } else {
      return Future.value(const Ok<void>(null));
    }
    return _service.updateProduct(moved.copyWith(position: position));
  });

  /// One-time sort: reorders by [key]; the result is the new manual order.
  Future<Result<void>> sortBy(
    SortKey key,
  ) => _service.getProducts(groupId).andThen((products) {
    return _service.getTrips(groupId, limit: recentTripLimit).andThen((trips) {
      // `usage` counts every sent trip; "recent" looks only at the latest ones.
      final sent = trips.where((t) => !t.isOpen).toList()
        ..sort((a, b) => b.sentAt!.compareTo(a.sentAt!));
      final last = <String, DateTime>{};
      for (final trip in sent.take(recentTripLimit)) {
        for (final m in trip.marks) {
          final seen = last[m.productId];
          if (seen == null || m.markedAt.isAfter(seen)) {
            last[m.productId] = m.markedAt;
          }
        }
      }
      final sorted = [...products]..sort(byPosition);
      final old = DateTime.fromMillisecondsSinceEpoch(0);
      // List.sort is not stable, so ties are broken by the previous position.
      int tie(Product a, Product b) => byPosition(a, b);
      sorted.sort(switch (key) {
        SortKey.alphabet => (a, b) {
          final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return c != 0 ? c : tie(a, b);
        },
        SortKey.frequency => (a, b) {
          final c = b.usage.compareTo(a.usage);
          return c != 0 ? c : tie(a, b);
        },
        SortKey.recent => (a, b) {
          final c = (last[b.id] ?? old).compareTo(last[a.id] ?? old);
          return c != 0 ? c : tie(a, b);
        },
      });
      return reorder([for (final p in sorted) p.id]);
    });
  });

  /// Notices this user has not dismissed yet, oldest first.
  Future<Result<List<Notice>>> getNotices(String userId) =>
      _service.getNotices(groupId).map(_unseenFor(userId));

  /// Marks the user's notices as seen; with [sentBefore] only the ones sent before it,
  /// with [kind] only those of that kind.
  Future<Result<void>> markNoticesSeen(
    String userId, {
    DateTime? sentBefore,
    NoticeKind? kind,
  }) => _service.getNotices(groupId).andThen((all) async {
    for (final n in all.where(
      (n) =>
          n.toUserId == userId &&
          !n.seen &&
          (kind == null || n.kind == kind) &&
          (sentBefore == null || n.sentAt.isBefore(sentBefore)),
    )) {
      final saved = await _service.markNoticeSeen(n);
      if (saved case Failure(:final error)) return Failure(error);
    }
    return const Ok<void>(null);
  });

  /// When [userId] last asked for products in this group; null if never.
  Future<Result<DateTime?>> getAskedAt(String userId) =>
      _service.getAskedAt(groupId, userId);

  /// The bell: says [kind] (with [text] for an own phrase) about [productIds] and
  /// tells every other member. Only products [userId] made needed take part, since
  /// nobody else's words are shown. Returns how many were announced; with nobody to
  /// tell, nothing is written.
  Future<Result<int>> tell(
    String userId,
    List<String> productIds,
    SayKind kind, {
    String? text,
  }) async {
    final phrase = kind == SayKind.text
        ? clip((text ?? '').trim(), ProductSay.maxText)
        : null;
    if (kind == SayKind.told || phrase?.isEmpty == true) {
      return Failure(ArgumentError('Nothing to tell'));
    }
    if (productIds.isEmpty) return const Ok(0);
    final members = switch (await _groups.getGroup(groupId)) {
      Ok(:final value) => value.memberIds,
      Failure() => const <String>[],
    };
    final others = members.where((u) => u != userId).toList();
    if (others.isEmpty) return const Ok(0);
    final products = await _service.getProducts(groupId);
    if (products case Failure(:final error)) return Failure(error);
    final mine = {
      for (final p in (products as Ok<List<Product>>).value)
        if (!p.deleted && p.planned && p.plannedBy == userId) p.id,
    };
    final ids = [
      for (final id in productIds.toSet())
        if (mine.contains(id)) id,
    ];
    if (ids.isEmpty) return const Ok(0);
    final saved = await _service.tell(
      groupId,
      userId,
      ids,
      ProductSay(by: userId, kind: kind, text: phrase, at: DateTime.now()),
      notify: others,
    );
    if (saved case Failure(:final error)) return Failure(error);
    return Ok(ids.length);
  }

  /// [tell] with [SayKind.ask].
  Future<Result<int>> ask(String userId, List<String> productIds) =>
      tell(userId, productIds, SayKind.ask);

  /// "Buy too": my own mark on a product, whether the partner has marked it or not.
  Future<Result<void>> markToo(String productId, String userId) =>
      setMarks([productId], userId, marked: true);

  /// What each product needs now; a mark copies it.
  Future<Result<Map<String, Amount>>> _needs() => _service
      .getProducts(groupId)
      .map((products) => {for (final p in products) p.id: p.need});

  /// Adds or removes the user's mark in the user's open trip; the first mark opens a trip.
  /// A new mark carries the product's need.
  Future<Result<void>> toggleMark(String productId, String userId) =>
      _needs().andThen(
        (needs) => _service.getOpenTrips(groupId).andThen((trips) {
          final open = trips.where((t) => t.userId == userId).firstOrNull;
          final now = DateTime.now();
          final trip =
              open ??
              Trip(
                id: newId(),
                groupId: groupId,
                userId: userId,
                startedAt: now,
              );
          final marked = trip.marks.any((m) => m.productId == productId);
          final marks = marked
              ? trip.marks.where((m) => m.productId != productId).toList()
              : [
                  ...trip.marks,
                  TripMark(
                    productId: productId,
                    userId: userId,
                    markedAt: now,
                    amount: needs[productId] ?? Amount.none,
                  ),
                ];
          return _saveTrip(open, trip.copyWith(marks: marks));
        }),
      );

  /// Adds the user's marks for [productIds] (those already marked stay as they are)
  /// or removes them, in one write; the first mark opens a trip.
  Future<Result<void>> setMarks(
    List<String> productIds,
    String userId, {
    required bool marked,
  }) => _needs().andThen(
    (needs) => _service.getOpenTrips(groupId).andThen((trips) {
      final open = trips.where((t) => t.userId == userId).firstOrNull;
      // An Undo that comes after the trip was sent has nothing to take back.
      if (!marked && open == null) return Future.value(const Ok<void>(null));
      final now = DateTime.now();
      final trip =
          open ??
          Trip(id: newId(), groupId: groupId, userId: userId, startedAt: now);
      final ids = productIds.toSet();
      final kept = trip.marks.where((m) => !ids.contains(m.productId)).toList();
      final had = trip.marks.where((m) => ids.contains(m.productId)).toList();
      final marks = marked
          ? [
              ...trip.marks,
              for (final id in ids)
                if (!had.any((m) => m.productId == id))
                  TripMark(
                    productId: id,
                    userId: userId,
                    markedAt: now,
                    amount: needs[id] ?? Amount.none,
                  ),
            ]
          : kept;
      return _saveTrip(open, trip.copyWith(marks: marks));
    }),
  );

  /// "Mark N" of a scanned receipt: for each chosen row the product (a new one is
  /// created, not planned, on top; a product deleted meanwhile comes back by its name)
  /// gets MY mark in my open trip with the row's amount, price and discount, in ONE
  /// write together with the receipt record. A product I already marked keeps its mark
  /// and takes what the receipt knows (an amount only when the receipt has one); a
  /// product the partner marked is skipped (their mark is read-only). Returns how many
  /// rows were marked.
  Future<Result<int>> applyReceipt(
    List<ReviewRow> rows,
    Receipt? receipt,
    String userId,
  ) async {
    final loaded = await _service.getProducts(groupId);
    if (loaded case Failure(:final error)) return Failure(error);
    final trips = await _service.getOpenTrips(groupId);
    if (trips case Failure(:final error)) return Failure(error);
    final all = (loaded as Ok<List<Product>>).value;
    final openTrips = (trips as Ok<List<Trip>>).value;
    final open = openTrips.where((t) => t.userId == userId).firstOrNull;
    final partnerMarked = {
      for (final t in openTrips)
        if (t.userId != userId)
          for (final m in t.marks) m.productId,
    };
    final active = {
      for (final p in all)
        if (!p.deleted) p.id: p,
    };

    // The product of every row, in row order; new ones are created last-to-first so the
    // first row ends on top.
    final ids = List<String?>.filled(rows.length, null);
    for (var i = rows.length - 1; i >= 0; i--) {
      final row = rows[i];
      final known = row.product == null ? null : active[row.product!.id];
      if (known != null) {
        ids[i] = known.id;
        continue;
      }
      // A new row, or a product that is gone: an active product of that name wins.
      final sameName = active.values
          .where((p) => ProductNames.same(p.name, row.name))
          .firstOrNull;
      if (sameName != null) {
        ids[i] = sameName.id;
        continue;
      }
      final created = await addProduct(
        row.name,
        planned: false,
        atStart: true,
        userId: userId,
      );
      switch (created) {
        case Ok(:final value):
          ids[i] = value.id;
          active[value.id] = value;
        case Failure(:final error):
          return Failure(error);
      }
    }

    final needs = {for (final p in active.values) p.id: p.need};
    final now = DateTime.now();
    var trip =
        open ??
        Trip(id: newId(), groupId: groupId, userId: userId, startedAt: now);
    var marks = [...trip.marks];
    var count = 0;
    for (var i = 0; i < rows.length; i++) {
      final id = ids[i]!;
      final row = rows[i];
      final printed = _printedText(row.raws);
      final index = marks.indexWhere((m) => m.productId == id);
      if (index < 0 && partnerMarked.contains(id)) continue;
      if (index >= 0) {
        marks[index] = marks[index].copyWith(
          amount: row.amount.isNone ? null : row.amount,
          price: row.price,
          discount: row.discount,
          receiptText: printed,
        );
      } else {
        marks.add(
          TripMark(
            productId: id,
            userId: userId,
            markedAt: now,
            amount: row.amount.isNone ? needs[id] ?? Amount.none : row.amount,
            price: row.price,
            discount: row.discount,
            receiptText: printed,
          ),
        );
      }
      count++;
    }
    if (count == 0) return const Ok(0);
    trip = trip.copyWith(
      marks: marks,
      receipts: _withReceipt(trip.receipts, receipt),
    );
    final saved = await _saveTrip(open, trip);
    if (saved case Failure(:final error)) return Failure(error);
    return Ok(count);
  }

  /// [receipts] with [receipt] added. A trip holds at most [maxReceipts] records: a
  /// further receipt still marks its products, only its record is left out.
  static List<Receipt> _withReceipt(List<Receipt> receipts, Receipt? receipt) =>
      [...receipts, if (receipts.length < maxReceipts) ?receipt];

  /// Writes the selected rows of a result sheet in one write. A row stands for its
  /// [SheetRow.productId], else for the product of that name (an archived one comes
  /// back), else for a new one; rows of one product count as one. A product the partner
  /// marked (and I did not) is skipped, judged now and not when the sheet opened.
  ///
  /// [SheetTarget.plan] and [SheetTarget.planAndMark]: every row ends needed and on
  /// top, the first row highest; the second also marks it as mine, with price, printed
  /// text and the [receipt] record. [SheetTarget.catalog]: new and returning products
  /// land on top, not needed; the others only take a given amount.
  Future<Result<SheetResult>> applySheet(
    List<SheetRow> rows, {
    required SheetTarget target,
    Receipt? receipt,
    required String userId,
  }) async {
    final loaded = await _service.getProducts(groupId);
    if (loaded case Failure(:final error)) return Failure(error);
    final trips = await _service.getOpenTrips(groupId);
    if (trips case Failure(:final error)) return Failure(error);
    final all = (loaded as Ok<List<Product>>).value;
    final openTrips = (trips as Ok<List<Trip>>).value;
    final open = openTrips.where((t) => t.userId == userId).firstOrNull;
    final myMarked = {for (final m in open?.marks ?? <TripMark>[]) m.productId};
    final partnerMarked = {
      for (final t in openTrips)
        if (t.userId != userId)
          for (final m in t.marks)
            if (!myMarked.contains(m.productId)) m.productId,
    };

    // One line per product (or new name), in row order.
    final lines = <String, _SheetLine>{};
    for (final row in rows) {
      final name = ProductNames.normalize(row.name);
      final named = all.where((p) => ProductNames.same(p.name, name));
      final product =
          all.where((p) => p.id == row.productId && !p.deleted).firstOrNull ??
          named.where((p) => !p.deleted).firstOrNull ??
          _archived(named.toList()).firstOrNull;
      if (product == null && name.isEmpty) continue;
      final key = product?.id ?? 'new:${name.toLowerCase()}';
      lines.putIfAbsent(key, () => _SheetLine(product, name)).add(row);
    }
    final skipped = lines.values
        .where((l) => partnerMarked.contains(l.product?.id))
        .length;
    lines.removeWhere((_, l) => partnerMarked.contains(l.product?.id));

    final planning = target != SheetTarget.catalog;
    bool moves(_SheetLine l) =>
        planning || l.product == null || l.product!.deleted;
    final top = _top(all);
    var place = top - lines.values.where(moves).length;

    final now = DateTime.now();
    final created = <Product>[];
    final changed = <({Product before, Product after})>[];
    final addedMarks = <TripMark>[];
    final changedMarks = <({TripMark before, TripMark after})>[];
    final marks = [...?open?.marks];
    var added = 0;
    var updated = 0;
    var marked = 0;
    for (final line in lines.values) {
      final before = line.product;
      final position = moves(line) ? place++ : before!.position;
      final Product after;
      var productChanged = false;
      if (before == null) {
        after = Product(
          id: newId(),
          groupId: groupId,
          name: line.name,
          position: position,
          planned: planning,
          plannedBy: planning ? userId : null,
          plannedAt: planning ? now : null,
          need: line.amount,
        );
        created.add(after);
        added++;
      } else {
        final plans = planning && !before.planned;
        after = before.copyWith(
          deleted: false,
          position: position,
          planned: planning || (!before.deleted && before.planned),
          plannedBy: plans ? userId : null,
          plannedAt: plans ? now : null,
          need: line.amount.isNone ? null : line.amount,
        );
        productChanged =
            before.deleted ||
            plans ||
            after.position != before.position ||
            after.need != before.need;
        if (productChanged) changed.add((before: before, after: after));
        if (before.deleted) added++;
      }

      final index = marks.indexWhere((m) => m.productId == after.id);
      final printed = line.printed.isEmpty ? null : _printedText(line.printed);
      final marking = target == SheetTarget.planAndMark;
      var markChanged = false;
      if (index >= 0) {
        final old = marks[index];
        final next = old.copyWith(
          amount: line.amount.isNone ? null : line.amount,
          price: marking ? line.price : null,
          discount: marking ? line.discount : null,
          receiptText: marking ? printed : null,
        );
        markChanged =
            next.amount != old.amount ||
            next.price != old.price ||
            next.discount != old.discount ||
            next.receiptText != old.receiptText;
        if (markChanged) {
          marks[index] = next;
          changedMarks.add((before: old, after: next));
        }
      } else if (marking) {
        final mark = TripMark(
          productId: after.id,
          userId: userId,
          markedAt: now,
          amount: after.need,
          price: line.price,
          discount: line.discount,
          receiptText: printed,
        );
        marks.add(mark);
        addedMarks.add(mark);
        markChanged = true;
      }
      if (marking) marked++;
      if (before != null &&
          !before.deleted &&
          (productChanged || markChanged)) {
        updated++;
      }
    }

    final receipts = open?.receipts ?? const <Receipt>[];
    final kept = marked > 0 && target == SheetTarget.planAndMark
        ? _withReceipt(receipts, receipt)
        : receipts;
    final recorded = kept.length > receipts.length;
    Trip? trip;
    if (addedMarks.isNotEmpty || changedMarks.isNotEmpty || recorded) {
      trip =
          (open ??
                  Trip(
                    id: newId(),
                    groupId: groupId,
                    userId: userId,
                    startedAt: now,
                  ))
              .copyWith(marks: marks, receipts: kept);
    }
    final undo = SheetUndo(
      groupId: groupId,
      userId: userId,
      created: created,
      changed: changed,
      tripId: trip?.id,
      addedMarks: addedMarks,
      changedMarks: changedMarks,
      receipt: recorded ? receipt : null,
    );
    if (!undo.isEmpty) {
      final saved = await _service.writeAll(
        groupId,
        created: created,
        updated: [for (final c in changed) c.after],
        newTrip: open == null ? trip : null,
        changedTrip: open == null ? null : trip,
      );
      if (saved case Failure(:final error)) return Failure(error);
    }
    return Ok(
      SheetResult(
        added: added,
        updated: updated,
        marked: marked,
        skipped: skipped,
        undo: undo,
      ),
    );
  }

  /// Takes back what [applySheet] added, in one write: created products are really
  /// deleted (unless somebody else has marked or planned them since, or a sent trip
  /// counted them), returned ones go to the archive again, plans, marks, the receipt
  /// record, amounts and places are as before. Anything changed later stays. Once the
  /// trip is sent, its marks and receipt are history and are left alone.
  Future<Result<void>> undoSheet(SheetUndo undo) async {
    final loaded = await _service.getProducts(groupId);
    if (loaded case Failure(:final error)) return Failure(error);
    final trips = await _service.getOpenTrips(groupId);
    if (trips case Failure(:final error)) return Failure(error);
    final byId = {for (final p in (loaded as Ok<List<Product>>).value) p.id: p};
    final openTrips = (trips as Ok<List<Trip>>).value;
    final userId = undo.userId;
    final mine = openTrips.where((t) => t.userId == userId).firstOrNull;
    final sent = undo.tripId != null && mine?.id != undo.tripId;
    final partnerMarked = {
      for (final t in openTrips)
        if (t.userId != userId)
          for (final m in t.marks) m.productId,
    };
    final sheetMarked = {for (final m in undo.addedMarks) m.productId};
    bool taken(Product p) =>
        partnerMarked.contains(p.id) ||
        (p.planned && p.plannedBy != userId) ||
        (sent && sheetMarked.contains(p.id));

    final deleted = <Product>[];
    for (final made in undo.created) {
      final current = byId[made.id];
      if (current == null || current.usage > 0 || taken(current)) continue;
      deleted.add(current);
    }
    final updated = <Product>[];
    // Products that go out of sight take my mark with them.
    final gone = {for (final p in deleted) p.id};
    for (final (:before, :after) in undo.changed) {
      final current = byId[before.id];
      if (current == null) continue;
      var next = current;
      if (!before.planned &&
          after.planned &&
          current.planned &&
          current.plannedBy == userId) {
        next = _unplanned(next, userId);
      }
      if (current.need == after.need) next = next.copyWith(need: before.need);
      if (current.position == after.position) {
        next = next.copyWith(position: before.position);
      }
      if (before.deleted &&
          !current.deleted &&
          current.usage == before.usage &&
          !taken(current)) {
        next = next.copyWith(
          planned: false,
          deleted: true,
          deletedAt: before.deletedAt,
        );
        gone.add(current.id);
      }
      if (next.planned != current.planned ||
          next.deleted != current.deleted ||
          next.need != current.need ||
          next.position != current.position) {
        updated.add(next);
      }
    }

    final trip = mine == null ? null : _undone(mine, undo, gone);
    if (deleted.isEmpty && updated.isEmpty && trip == null) {
      return const Ok<void>(null);
    }
    return _service.writeAll(
      groupId,
      updated: updated,
      deleted: deleted,
      changedTrip: trip,
    );
  }

  /// My open trip [mine] without what the sheet of [undo] put into it and without the
  /// marks of the products in [gone]; null when nothing changes.
  static Trip? _undone(Trip mine, SheetUndo undo, Set<String> gone) {
    final same = mine.id == undo.tripId;
    var changed = false;
    final marks = <TripMark>[];
    for (final mark in mine.marks) {
      bool isOf(TripMark m) =>
          same &&
          m.productId == mark.productId &&
          m.markedAt.isAtSameMomentAs(mark.markedAt);
      if (gone.contains(mark.productId) || undo.addedMarks.any(isOf)) {
        changed = true;
        continue;
      }
      final edit = undo.changedMarks.where((c) => isOf(c.after)).firstOrNull;
      if (edit == null) {
        marks.add(mark);
        continue;
      }
      final (:before, :after) = edit;
      // Field by field: what was changed after the sheet stays.
      marks.add(
        TripMark(
          productId: mark.productId,
          userId: mark.userId,
          markedAt: mark.markedAt,
          amount: mark.amount == after.amount ? before.amount : mark.amount,
          price: mark.price == after.price ? before.price : mark.price,
          discount: mark.discount == after.discount
              ? before.discount
              : mark.discount,
          receiptText: mark.receiptText == after.receiptText
              ? before.receiptText
              : mark.receiptText,
        ),
      );
      changed = true;
    }
    final receipts = [...mine.receipts];
    final receipt = undo.receipt;
    if (same && receipt != null) {
      final at = receipts.lastIndexWhere((r) => _sameReceipt(r, receipt));
      if (at >= 0) {
        receipts.removeAt(at);
        changed = true;
      }
    }
    return changed ? mine.copyWith(marks: marks, receipts: receipts) : null;
  }

  /// A stored date may come back in another time zone form, so instants are compared.
  static bool _sameReceipt(Receipt a, Receipt b) =>
      a.store == b.store &&
      a.total == b.total &&
      a.discount == b.discount &&
      (a.date == null
          ? b.date == null
          : b.date != null && a.date!.isAtSameMomentAs(b.date!));

  /// The printed lines of a row as one short text for the trace on the mark.
  static String? _printedText(List<String> raws) {
    final text = clip(raws.join(' · '), 200);
    return text.isEmpty ? null : text;
  }

  /// Sets how much of [product] is wanted. A product I have marked changes its mark in
  /// my open trip; any other product gets the amount as its need, needed or not.
  Future<Result<void>> setAmount(
    Product product,
    String userId,
    Amount amount,
  ) => _service.getOpenTrips(groupId).andThen((trips) {
    final open = trips.where((t) => t.userId == userId).firstOrNull;
    final mark = open?.marks
        .where((m) => m.productId == product.id)
        .firstOrNull;
    if (open != null && mark != null) {
      return _service.updateTripMarks(
        open.copyWith(
          marks: [
            for (final m in open.marks)
              m.productId == product.id ? m.copyWith(amount: amount) : m,
          ],
        ),
      );
    }
    return _change(product, (current, _) => current.copyWith(need: amount));
  });

  /// Tells the server when to send the user's open trip if the phone cannot (null:
  /// never). No open trip, nothing to do.
  Future<Result<void>> setAutoSendAt(String userId, DateTime? at) =>
      _service.getOpenTrips(groupId).andThen((trips) {
        final open = trips.where((t) => t.userId == userId).firstOrNull;
        return open == null
            ? Future.value(const Ok<void>(null))
            : _service.setAutoSendAt(open, at);
      });

  /// The first mark creates the trip, later ones replace its marks.
  Future<Result<void>> _saveTrip(Trip? open, Trip trip) =>
      open == null ? _service.createTrip(trip) : _service.updateTripMarks(trip);

  /// Daily clearing of Bought: an open trip whose last mark is older than the start of
  /// today in the group's zone is sent first (the partner is notified), so its marks
  /// leave the list. A trip with a mark from today stays whole. History is kept.
  /// With [onlyUser] only that user's trip is sent: on the server nobody writes the trip
  /// of another member, the partner's stale trip is sent by their own phone (and by the
  /// server's clock).
  Future<Result<void>> sendStaleTrips({DateTime? now, String? onlyUser}) =>
      _groups.getGroup(groupId).andThen<void>((group) async {
        final trips = await _service.getOpenTrips(groupId);
        if (trips case Failure(:final error)) return Failure(error);
        final boundary = dayStart(now ?? DateTime.now(), group.utcOffset);
        for (final trip in (trips as Ok<List<Trip>>).value) {
          if (trip.marks.isEmpty) continue;
          if (onlyUser != null && trip.userId != onlyUser) continue;
          if (trip.marks.any((m) => !m.markedAt.isBefore(boundary))) continue;
          final sent = await sendTrip(trip.userId);
          if (sent case Failure(:final error)) return Failure(error);
        }
        return const Ok<void>(null);
      });

  /// Closes the user's open trip; sent planned products leave the plan. Returns how
  /// many were sent. The service closes the trip and, as the server's part, counts the
  /// usage and tells the other members; the plan is saved here.
  Future<Result<int>> sendTrip(String userId) =>
      _service.getOpenTrips(groupId).andThen<int>((trips) async {
        final open = trips.where((t) => t.userId == userId).firstOrNull;
        if (open == null || open.marks.isEmpty) return const Ok(0);
        final taken = {for (final m in open.marks) m.productId};
        final products = await _service.getProducts(groupId);
        if (products case Failure(:final error)) return Failure(error);
        final all = (products as Ok<List<Product>>).value;
        // A group that is gone has nobody to tell.
        final members = switch (await _groups.getGroup(groupId)) {
          Ok(:final value) => value.memberIds,
          Failure() => const <String>[],
        };
        final sent = await _service.closeTrip(
          open,
          notify: [
            for (final u in members)
              if (u != userId) u,
          ],
        );
        if (sent case Failure(:final error)) return Failure(error);
        final recorded = await _recordPlan([
          for (final p in [...all]..sort(byPosition))
            if (taken.contains(p.id)) p.id,
        ]);
        if (recorded case Failure(:final error)) return Failure(error);
        return Ok(taken.length);
      });
}

/// The rows of a sheet that stand for one product; a later given value wins.
class _SheetLine {
  _SheetLine(this.product, this.name);

  final Product? product;
  final String name;
  Amount amount = Amount.none;
  Money? price;
  Money? discount;
  final printed = <String>[];

  void add(SheetRow row) {
    if (!row.amount.isNone) amount = row.amount;
    price = row.price ?? price;
    discount = row.discount ?? discount;
    if (row.printed case final text?) printed.add(text);
  }
}

/// The most receipt records the server takes on a trip.
const maxReceipts = 5;

/// How many of the latest sent trips the one-off "recent" sort looks at.
const recentTripLimit = 50;

/// How many of the latest sent trips the history screen reads (one query, so the free
/// plan's daily reads are not spent on old trips).
const historyTripLimit = 200;

/// A repository of one given group, also for a group that is not shown now.
final listRepositoryForProvider = Provider.family<ListRepository, String>(
  (ref, groupId) => ListRepository(
    ref.watch(listServiceProvider),
    ref.watch(groupRepositoryProvider),
    groupId: groupId,
  ),
);
