import 'dart:async';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/domain/models/trip_mark.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/list/sync_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// [fresh] stands for the server's answer about a group; without it the local copy.
class _Lists extends InMemoryListService {
  final fresh = <String, Future<Result<List<Trip>>> Function()>{};
  final asked = <String>[];
  final closed = <String>[];

  @override
  Future<Result<List<Trip>>> getOpenTrips(
    String groupId, {
    bool fresh = false,
  }) {
    if (fresh) {
      asked.add(groupId);
      if (this.fresh[groupId] case final answer?) return answer();
    }
    return super.getOpenTrips(groupId);
  }

  @override
  Future<Result<void>> closeTrip(
    Trip trip, {
    required List<String> notify,
    bool quiet = false,
  }) {
    closed.add(trip.id);
    return super.closeTrip(trip, notify: notify, quiet: quiet);
  }

  Future<void> addTrip(String groupId, String userId, DateTime at) async {
    final product = switch (await getProducts(groupId)) {
      Ok(:final value) => value.first,
      Failure(:final error) => throw error,
    };
    await createTrip(
      Trip(
        id: '$groupId-$userId',
        groupId: groupId,
        userId: userId,
        startedAt: at,
        marks: [TripMark(productId: product.id, userId: userId, markedAt: at)],
      ),
    );
  }

  Future<List<String>> openIn(String groupId) async =>
      switch (await super.getOpenTrips(groupId)) {
        Ok(:final value) => [for (final t in value) t.id],
        Failure(:final error) => throw error,
      };
}

void main() {
  final past = DateTime.now().subtract(const Duration(days: 2));
  late _Lists lists;
  late ProviderContainer container;
  late List<String> hidden;

  setUp(() async {
    lists = _Lists();
    container = ProviderContainer(
      overrides: [inMemoryListServiceProvider.overrideWithValue(lists)],
    );
    addTearDown(container.dispose);
    container.listen(groupsViewModelProvider, (_, _) {});
    await container.read(groupsViewModelProvider.future);
    await pumpEventQueue();
    final shown = container.read(activeGroupIdProvider);
    hidden = [
      for (final g in container.read(groupsViewModelProvider).requireValue)
        if (g.id != shown && !g.personal) g.id,
    ];
    expect(hidden, hasLength(2));
  });

  Future<void> open() async {
    container.listen(listViewModelProvider, (_, _) {});
    await container.read(listViewModelProvider.future);
    await pumpEventQueue();
  }

  test(
    'forgotten marks of a hidden group are closed without a notice',
    () async {
      await lists.addTrip(hidden.first, 'me', past);
      await open();
      expect(await lists.openIn(hidden.first), isEmpty);
      expect((await lists.getNotices(hidden.first) as Ok).value, isEmpty);
    },
  );

  test('a return to the app checks the hidden groups again', () async {
    await open();
    await lists.addTrip(hidden.first, 'me', past);
    await container.read(listViewModelProvider.notifier).refresh();
    await pumpEventQueue();
    expect(await lists.openIn(hidden.first), isEmpty);
  });

  test('marks of today and the trip of the partner stay', () async {
    await lists.addTrip(hidden.first, 'me', DateTime.now());
    await lists.addTrip(hidden.last, 'partner', past);
    await open();
    expect(await lists.openIn(hidden.first), hasLength(1));
    expect(await lists.openIn(hidden.last), hasLength(1));
  });

  test('a trip already closed on the server is left alone', () async {
    await lists.addTrip(hidden.first, 'me', past);
    lists.fresh[hidden.first] = () async => const Ok(<Trip>[]);
    await open();
    expect(lists.asked, contains(hidden.first));
    expect(lists.closed, isEmpty);
    expect(container.read(writeFailuresProvider), 0);
  });

  test('the list opens while another group gives no answer', () async {
    lists.fresh[hidden.first] = () => Completer<Result<List<Trip>>>().future;
    await open();
    expect(container.read(listViewModelProvider).hasValue, isTrue);
  });

  test('a failure in one group does not stop the others', () async {
    lists.fresh[hidden.first] = () async => const Failure('offline');
    await lists.addTrip(hidden.last, 'me', past);
    await open();
    expect(await lists.openIn(hidden.last), isEmpty);
    expect(container.read(writeFailuresProvider), 0);
  });
}
