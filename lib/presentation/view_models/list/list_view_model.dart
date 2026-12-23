import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/photo_fit.dart';
import '../../../core/utils/result.dart';
import '../../../data/services/photo_service.dart';
import '../../../data/repositories/list_repository.dart';
import '../../../domain/models/amount.dart';
import '../../../domain/models/notice.dart';
import '../../../domain/models/plan.dart';
import '../../../domain/models/product.dart';
import '../../../domain/models/product_say.dart';
import '../../../domain/models/receipt.dart';
import '../../../domain/models/product_names.dart';
import '../../../domain/models/sheet.dart';
import '../../../domain/models/sort_key.dart';
import '../../../domain/models/trip.dart';
import '../groups/groups_view_model.dart';
import '../session/session.dart';
import '../settings/settings_view_model.dart';
import 'list_state.dart';
import 'sync_state.dart';

/// How long a user can stay idle in a trip before it is sent automatically; null
/// when auto-send is switched off in Settings.
final autoNotifyDelayProvider = Provider<Duration?>((ref) {
  final settings = ref.watch(settingsProvider);
  return settings.autoSendEnabled
      ? Duration(seconds: settings.autoSendSeconds)
      : null;
});

/// Idle timers, one per group and user with an open trip. They live outside the view
/// model, which is rebuilt when the group changes, and only as long as the process.
final idleTimersProvider = Provider<Map<String, Timer>>((ref) {
  final timers = <String, Timer>{};
  ref.onDispose(() {
    for (final timer in timers.values) {
      timer.cancel();
    }
  });
  return timers;
});

/// How much later than the phone's own timer the server sends an idle trip.
const serverSendGrace = Duration(seconds: 30);

/// When each idle timer fires, by the same key.
final idleDeadlinesProvider = Provider<Map<String, DateTime>>((_) => {});

class ListViewModel extends AsyncNotifier<ListState> {
  /// Counts the builds (see the stale check in [build]).
  int _generation = 0;

  @override
  Future<ListState> build() async {
    // Switching auto-send off stops the running countdowns; a new period only
    // applies from the next mark.
    ref.listen(autoNotifyDelayProvider, (_, delay) {
      if (delay != null) return;
      final timers = ref.read(idleTimersProvider);
      // The server holds a lease for each running countdown: drop it too, or the
      // cron would still send the trip.
      for (final key in timers.keys) {
        final at = key.indexOf('/');
        if (at < 0) continue;
        unawaited(
          ref
              .read(listRepositoryForProvider(key.substring(0, at)))
              .setAutoSendAt(key.substring(at + 1), null),
        );
      }
      for (final timer in timers.values) {
        timer.cancel();
      }
      timers.clear();
      ref.read(idleDeadlinesProvider).clear();
      // Not during a build: the change can arrive while Settings rebuilds.
      scheduleMicrotask(() {
        if (ref.mounted && state.hasValue) {
          state = AsyncData(state.requireValue.copyWith(clearAutoSend: true));
        }
      });
    });
    final repo = ref.watch(listRepositoryProvider);
    // A user switch (debug) starts the list over for that user.
    final userId = ref.watch(currentUserIdProvider);
    final subscriptions = <StreamSubscription<Object?>>[];
    ref.onDispose(() {
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
    });
    final generation = ++_generation;
    // A build that was replaced while it waited (another group or user became active)
    // must not subscribe: its listeners would write the old group into the new state.
    bool stale() => generation != _generation;
    _unwrap(await repo.sendStaleTrips(onlyUser: userId));
    if (stale()) return Completer<ListState>().future;

    // The four live lists. The first value of each arrives at once from a local
    // store; later values follow every change, my own writes included.
    List<Product>? products;
    List<Trip>? trips;
    List<Plan>? plans;
    List<Notice>? notices;
    var built = false;
    final loaded = Completer<void>();
    void changed() {
      if (stale()) return;
      if (products == null ||
          trips == null ||
          plans == null ||
          notices == null) {
        return;
      }
      if (!built) {
        if (!loaded.isCompleted) loaded.complete();
        return;
      }
      state = AsyncData(
        state.requireValue.withData(
          products: products!,
          trips: trips!,
          plans: plans!,
          notices: notices!,
        ),
      );
    }

    StreamSubscription<Result<List<T>>> listen<T>(
      Stream<Result<List<T>>> stream,
      void Function(List<T> value) take,
    ) => stream.listen((result) {
      switch (result) {
        case Ok(:final value):
          take(value);
          changed();
        case Failure(:final error):
          // Only a failed first load replaces the screen; later the data stays.
          if (!built) {
            if (!loaded.isCompleted) loaded.completeError(error);
          } else {
            ref.read(writeFailuresProvider.notifier).report();
          }
      }
    });

    subscriptions.addAll([
      listen(repo.watchProducts(), (v) => products = v),
      listen(repo.watchOpenTrips(), (v) => trips = v),
      listen(repo.watchPlans(), (v) => plans = v),
      listen(repo.watchNotices(userId), (v) => notices = v),
      repo.writeErrors.listen(
        (_) => ref.read(writeFailuresProvider.notifier).report(),
      ),
      repo.online.listen(
        (online) => ref.read(offlineProvider.notifier).set(!online),
      ),
    ]);
    await loaded.future;
    if (stale()) return Completer<ListState>().future;
    final askedAt = _unwrap(await repo.getAskedAt(userId));
    if (stale()) return Completer<ListState>().future;
    unawaited(_closeStaleElsewhere(userId));
    // No await from here to the return: a change arriving later updates the state.
    built = true;
    return ListState(
      userId: userId,
      autoSendAt: ref.read(idleDeadlinesProvider)[_idleKey(userId)],
      askedAt: askedAt,
    ).withData(
      products: products!,
      trips: trips!,
      plans: plans!,
      notices: notices!,
    );
  }

  /// The lists checked for forgotten marks on this visit, as `group/user`.
  final _checkedForStale = <String>{};

  /// Forgotten marks of a past day in my other groups. Runs beside the screen, which
  /// does not wait for it; a group that gives no answer is checked on the next visit.
  Future<void> _closeStaleElsewhere(String userId) async {
    final groups = ref.read(groupsViewModelProvider).value ?? const [];
    _checkedForStale.add('$_groupId/$userId');
    await Future.wait([
      for (final group in groups)
        if (_checkedForStale.add('${group.id}/$userId'))
          ref
              .read(listRepositoryForProvider(group.id))
              .sendStaleTrips(onlyUser: userId, fresh: true),
    ]);
  }

  String get _groupId => ref.read(activeGroupIdProvider)!;

  String _idleKey(String userId) => '$_groupId/$userId';

  /// Restarts the idle countdown after a trip action (a mark added or removed);
  /// stops it when the user has no marks left. Other edits of the list do not count.
  /// [groupId] names the list of the action when it may not be the shown one any more.
  void _restartIdleTimer(
    String userId, {
    required bool hasMarks,
    String? groupId,
  }) {
    final list = groupId ?? _groupId;
    final shown = list == _groupId && state.hasValue;
    final timers = ref.read(idleTimersProvider);
    final key = '$list/$userId';
    timers.remove(key)?.cancel();
    final deadlines = ref.read(idleDeadlinesProvider);
    deadlines.remove(key);
    final delay = ref.read(autoNotifyDelayProvider);
    final repo = ref.read(listRepositoryForProvider(list));
    if (!hasMarks || delay == null) {
      if (shown) {
        state = AsyncData(state.requireValue.copyWith(clearAutoSend: true));
      }
      unawaited(repo.setAutoSendAt(userId, null));
      return;
    }
    final deadline = DateTime.now().add(delay);
    // The server's copy of the deadline: if this phone is dead by then, the server sends
    // the trip. The grace lets the phone's own timer go first when it is alive.
    unawaited(repo.setAutoSendAt(userId, deadline.add(serverSendGrace)));
    deadlines[key] = deadline;
    if (shown) {
      state = AsyncData(state.requireValue.copyWith(autoSendAt: deadline));
    }
    timers[key] = Timer(delay, () => _sendIdleTrip(list, userId));
  }

  /// Sends the idle trip of [groupId], which may not be the group shown now.
  Future<void> _sendIdleTrip(String groupId, String userId) async {
    ref.read(idleTimersProvider).remove('$groupId/$userId');
    ref.read(idleDeadlinesProvider).remove('$groupId/$userId');
    // Signed out or switched to another user since the mark: nothing to send.
    if (userId != ref.read(currentUserIdProvider)) return;
    if (groupId == ref.read(activeGroupIdProvider)) {
      await _apply((repo) => repo.sendTrip(userId));
    } else {
      await ref.read(listRepositoryForProvider(groupId)).sendTrip(userId);
    }
  }

  T _unwrap<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Failure(:final error) => throw error,
  };

  Future<void> _apply(
    Future<Result<Object?>> Function(ListRepository repo) action,
  ) async {
    final repo = ref.read(listRepositoryProvider);
    // The write is applied locally when the call returns and shows through the live
    // lists; nothing here waits for the server. A refusal comes later, see `build`.
    if (await action(repo) case Failure()) {
      ref.read(writeFailuresProvider.notifier).report();
    }
  }

  /// The main screen's tap: marks [product] as bought, or takes my mark back. Only
  /// its author removes a mark, so a product somebody else took is left alone.
  Future<void> toggleBought(Product product) async {
    final userId = ref.read(currentUserIdProvider);
    final current = state.requireValue;
    final marked = current.myMarkIds.contains(product.id);
    if (current.markOf(product.id) == RowMark.partner) return;
    await _apply((repo) => repo.toggleMark(product.id, userId));
    _restartIdleTimer(
      userId,
      hasMarks: !marked || current.myMarkIds.length > 1,
    );
  }

  /// Moves a product inside [group], the rows of one list as shown; other slots keep
  /// their place.
  Future<void> reorder({
    required List<Product> group,
    required int oldIndex,
    required int newIndex,
  }) {
    final moved = [...group];
    final product = moved.removeAt(oldIndex);
    moved.insert(newIndex, product);
    // One write: the product goes between the rows that are now above and below it.
    return _apply(
      (repo) => repo.moveProduct(
        product.id,
        above: newIndex > 0 ? moved[newIndex - 1].id : null,
        below: newIndex < moved.length - 1 ? moved[newIndex + 1].id : null,
      ),
    );
  }

  /// Renames [product]. Returns what is wrong with [raw] (nothing is saved then), or null
  /// when the name was saved. The name may differ from the old one only in letter case.
  Future<NameProblem?> renameProduct(Product product, String raw) async {
    final check = ProductNames.check(
      raw,
      state.requireValue.products,
      selfId: product.id,
    );
    if (!check.ok) return check.problem;
    if (check.name != product.name) {
      await _apply((repo) => repo.renameProduct(product, check.name));
    }
    return null;
  }

  /// How much of [product] is wanted (see `ListRepository.setAmount`).
  Future<void> setAmount(Product product, Amount amount) {
    final userId = ref.read(currentUserIdProvider);
    return _apply((repo) => repo.setAmount(product, userId, amount));
  }

  /// Opens the camera and keeps the shot as the photo of [product].
  Future<PhotoOutcome> takeProductPhoto(Product product) async {
    final taken = await ref
        .read(photoServiceProvider)
        .takePhoto(maxSide: productPhotoSide, quality: productPhotoQuality);
    return switch (taken) {
      Ok(:final value) when value != null => saveProductPhoto(product, value),
      Ok() => PhotoOutcome.cancelled,
      Failure() => PhotoOutcome.failed,
    };
  }

  /// Keeps [bytes] as the photo of [product] (a replacement overwrites).
  Future<PhotoOutcome> saveProductPhoto(
    Product product,
    Uint8List bytes,
  ) async {
    final saved = await ref
        .read(listRepositoryProvider)
        .setPhoto(product.id, bytes);
    return saved is Failure ? PhotoOutcome.failed : PhotoOutcome.saved;
  }

  Future<void> removeProductPhoto(Product product) =>
      _apply((repo) => repo.removePhoto(product.id));

  /// Takes [product] out of the lists (it goes to the archive); the user's own mark of
  /// it goes too. [undoDeleteProduct] brings it back.
  Future<void> deleteProduct(Product product) async {
    final userId = ref.read(currentUserIdProvider);
    final s = state.requireValue;
    final marked = s.myMarkIds.contains(product.id);
    await _apply((repo) => repo.deleteProduct(product, userId));
    if (marked) {
      _restartIdleTimer(userId, hasMarks: s.myMarkIds.length > 1);
    }
  }

  /// Undo of [deleteProduct]: [product] as it was before comes back.
  Future<void> undoDeleteProduct(Product product) {
    final userId = ref.read(currentUserIdProvider);
    return _apply((repo) => repo.undeleteProduct(product, userId));
  }

  /// Brings an archived product back under [raw]. Returns what is wrong with the name
  /// (a product of the list already has it), or null when it is back.
  Future<NameProblem?> restoreProduct(Product archived, String raw) async {
    final check = ProductNames.check(raw, state.requireValue.products);
    if (!check.ok) return check.problem;
    await _apply((repo) => repo.restoreProduct(archived, check.name));
    return null;
  }

  /// Returns how many products became needed (those already needed do not count).
  Future<int> applyPlan(Plan plan) async {
    final userId = ref.read(currentUserIdProvider);
    final added = state.requireValue.products
        .where((p) => plan.productIds.contains(p.id) && !p.planned)
        .length;
    await _apply((repo) => repo.applyPlan(plan, userId));
    return added;
  }

  /// The id of the saved template; null when it could not be written.
  Future<String?> saveTemplate(List<String> ids) async {
    String? saved;
    await _apply((repo) async {
      final result = await repo.saveTemplate(ids);
      if (result case Ok(:final value)) saved = value;
      return result;
    });
    return saved;
  }

  Future<void> deletePlan(Plan plan) => _apply((repo) => repo.deletePlan(plan));

  Future<void> restorePlan(Plan plan) =>
      _apply((repo) => repo.restorePlan(plan));

  Future<void> sortBy(SortKey key) => _apply((repo) => repo.sortBy(key));

  /// The bell: tells the group [kind] (with [text] for an own phrase) about
  /// [productIds], by default the [ListState.untold] ones. Returns how many were
  /// announced.
  Future<int> tell(
    SayKind kind, {
    String? text,
    List<String>? productIds,
  }) async {
    var count = 0;
    final userId = ref.read(currentUserIdProvider);
    final ids = productIds ?? [for (final p in state.requireValue.untold) p.id];
    await _apply((repo) async {
      final result = await repo.tell(userId, ids, kind, text: text);
      if (result case Ok(:final value)) {
        count = value;
        // The time of this telling decides which products the next one announces. It
        // is "now" here: the server stamps the stored value later, and a read right
        // after the write may not see it yet.
        if (count > 0 && state.hasValue) {
          state = AsyncData(
            state.requireValue.withSession(askedAt: DateTime.now()),
          );
        }
      }
      return result;
    });
    return count;
  }

  /// Puts [product] into the plan (on top with [onTop]) or takes it out. A product only
  /// the partner has marked is locked.
  Future<void> setPlanned(
    Product product,
    bool planned, {
    bool onTop = true,
  }) async {
    final userId = ref.read(currentUserIdProvider);
    if (state.requireValue.markOf(product.id) == RowMark.partner) return;
    await _apply(
      (repo) => repo.setPlanned(product, planned, userId, onTop: onTop),
    );
  }

  /// "Buy too": marks as mine a product the partner has marked.
  Future<void> buyToo(Product product) async {
    final userId = ref.read(currentUserIdProvider);
    final groupId = _groupId;
    await _apply((repo) => repo.markToo(product.id, userId));
    _restartIdleTimer(userId, hasMarks: true, groupId: groupId);
  }

  /// Writes the selected rows of a result sheet (see [ListRepository.applySheet]).
  /// Returns null when the write failed (nothing was written; the caller may try
  /// again).
  Future<SheetResult?> applySheet(
    List<SheetRow> rows, {
    required SheetTarget target,
    Receipt? receipt,
  }) async {
    final userId = ref.read(currentUserIdProvider);
    final groupId = _groupId;
    final result = await ref
        .read(listRepositoryForProvider(groupId))
        .applySheet(rows, target: target, receipt: receipt, userId: userId);
    if (result case Ok(:final value)) {
      if (value.marked > 0 && ref.mounted) {
        _restartIdleTimer(userId, hasMarks: true, groupId: groupId);
      }
      return value;
    }
    return null;
  }

  /// Takes back what a sheet added, in the list it was added to.
  Future<void> undoSheet(SheetUndo undo) async {
    final repo = ref.read(listRepositoryForProvider(undo.groupId));
    if (await repo.undoSheet(undo) case Failure()) {
      ref.read(writeFailuresProvider.notifier).report();
      return;
    }
    if (undo.addedMarks.isEmpty) return;
    final trips = await repo.getOpenTrips();
    if (trips case Ok(:final value) when ref.mounted) {
      _restartIdleTimer(
        undo.userId,
        hasMarks: value.any(
          (t) => t.userId == undo.userId && t.marks.isNotEmpty,
        ),
        groupId: undo.groupId,
      );
    }
  }

  /// Debug menu: acts as another user of the group on the same phone.
  Future<void> selectUser(String userId) {
    ref.read(userSlotProvider.notifier).select(userId);
    // The list is built again for the new user.
    return future.then((_) {});
  }

  /// Marks the notices as seen; with [kind] only those of that kind.
  Future<void> dismissNotices({NoticeKind? kind}) {
    final userId = ref.read(currentUserIdProvider);
    return _apply((repo) => repo.markNoticesSeen(userId, kind: kind));
  }

  /// A notice nobody read for this long is not news any more.
  static const noticeLifetime = Duration(hours: 24);

  /// The lists are live and need no reload. This does the checks of a visit: closes
  /// the trips left from a past day, and reads the last "Notify" again.
  Future<void> refresh() async {
    await future;
    final repo = ref.read(listRepositoryProvider);
    _unwrap(
      await repo.sendStaleTrips(onlyUser: ref.read(currentUserIdProvider)),
    );
    _checkedForStale.clear();
    unawaited(_closeStaleElsewhere(ref.read(currentUserIdProvider)));
    // An old notice does not hang in the banner for ever (a failure changes nothing).
    await repo.markNoticesSeen(
      ref.read(currentUserIdProvider),
      sentBefore: DateTime.now().subtract(noticeLifetime),
    );
    final askedAt = _unwrap(
      await repo.getAskedAt(ref.read(currentUserIdProvider)),
    );
    if (!ref.mounted || !state.hasValue) return;
    state = AsyncData(state.requireValue.withSession(askedAt: askedAt));
  }

  /// Notify: sends my trip and closes it. Returns how many products were sent.
  Future<int> notify() async {
    var count = 0;
    final userId = ref.read(currentUserIdProvider);
    ref.read(idleTimersProvider).remove(_idleKey(userId))?.cancel();
    ref.read(idleDeadlinesProvider).remove(_idleKey(userId));
    await _apply((repo) async {
      final result = await repo.sendTrip(userId);
      if (result case Ok(:final value)) count = value;
      return result;
    });
    return count;
  }
}

final listViewModelProvider = AsyncNotifierProvider<ListViewModel, ListState>(
  ListViewModel.new,
);

/// What came of asking for a product photo.
enum PhotoOutcome { saved, cancelled, failed }
