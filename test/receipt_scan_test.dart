import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/photo_service.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'receipt_fixtures.dart';

final _jpeg = Uint8List.fromList([1, 2, 3]);

const _answer = {
  'store': 'Auchan',
  'currency': 'PLN',
  'total': '35,00',
  'lines': [
    {'raw': 'MLEKO', 'kind': 'item', 'match': 'Milk', 'price': '10,00'},
    {'raw': 'KOMIN', 'kind': 'item', 'name': 'Komin', 'price': '25,00'},
  ],
};

class _FakeList extends ListViewModel {
  @override
  Future<ListState> build() async => const ListState(
    products: [Product(id: 'milk', groupId: 'g', name: 'Milk', position: 1)],
  );
}

Future<(ProviderContainer, ScriptedPhotoService, ScriptedGeminiApi)> _rig({
  List<List<Uint8List>>? gallery,
  bool photoError = false,
  Object? Function(GeminiCall)? script,
  bool withKey = true,
}) async {
  if (withKey) await GeminiKeyService().write('key-1');
  final camera = ScriptedPhotoService(
    const [],
    error: photoError,
    gallery:
        gallery ??
        [
          [_jpeg, _jpeg, _jpeg, _jpeg],
        ],
  );
  final api = ScriptedGeminiApi(
    (c) => receiptReply(c, jsonEncode(script?.call(c) ?? _answer)),
  );
  final container = ProviderContainer(
    overrides: [
      photoServiceProvider.overrideWithValue(camera),
      geminiApiProvider.overrideWithValue(api),
      listViewModelProvider.overrideWith(_FakeList.new),
    ],
  );
  addTearDown(container.dispose);
  await container.read(listViewModelProvider.future);
  return (container, camera, api);
}

Future<void> _read(ProviderContainer c) => c
    .read(receiptScanProvider.notifier)
    .read(language: 'English', fallbackCurrency: 'PLN');

void main() {
  test('photos are counted, at most three; reading opens the review', () async {
    final (c, _, api) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    expect(c.read(receiptScanProvider).photos, 0);
    expect(vm.addShot(_jpeg), isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
    expect(vm.addShot(_jpeg), isFalse); // the limit
    expect(vm.photos.length, 3);

    await _read(c);
    final scan = c.read(receiptScanProvider);
    expect(scan.reviewReady, isTrue);
    expect(scan.photos, 3); // kept in memory for the review to show
    expect(scan.problem, isNull);
    final parts =
        ((api.calls.first.body['contents'] as List).single as Map)['parts']
            as List;
    expect(parts.length, 4); // prompt + 3 photos
    final review = c.read(receiptReviewProvider)!;
    expect(review.found.single.product!.name, 'Milk');
    expect(review.fresh.single.name, 'Komin');

    vm.reviewShown();
    expect(c.read(receiptScanProvider).reviewReady, isFalse);
    expect(vm.photos.length, 3);
  });

  test('the gallery fills the room that is left, never more', () async {
    final (c, photos, _) = await _rig(
      gallery: [
        [_jpeg, _jpeg, _jpeg],
        [_jpeg],
      ],
    );
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    expect(await vm.addFromGallery(), 2); // room for two of the three
    expect(c.read(receiptScanProvider).photos, 3);
    expect(await vm.addFromGallery(), 0); // full: the gallery is not opened
    expect(photos.galleryOpened, 1);
  });

  test('a closed gallery adds nothing, a broken one says so', () async {
    final (c, _, _) = await _rig(gallery: [const []]);
    final vm = c.read(receiptScanProvider.notifier);
    expect(await vm.addFromGallery(), 0);
    expect(c.read(receiptScanProvider).problem, isNull);

    final (c2, _, _) = await _rig(photoError: true);
    expect(await c2.read(receiptScanProvider.notifier).addFromGallery(), 0);
    expect(c2.read(receiptScanProvider).pickFailed, isTrue);
    expect(c2.read(receiptScanProvider).problem, isNull);
    c2.read(receiptScanProvider.notifier).problemShown();
    expect(c2.read(receiptScanProvider).pickFailed, isFalse);
  });

  test('a shot can be taken back', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    vm.addShot(Uint8List.fromList([9]));
    vm.removePhoto(0);
    expect(vm.photos.single, [9]);
    expect(c.read(receiptScanProvider).photos, 1);
    vm.removePhoto(5); // out of range: nothing happens
    expect(c.read(receiptScanProvider).photos, 1);
  });

  test('reading without photos does nothing', () async {
    final (c, _, api) = await _rig();
    await _read(c);
    expect(api.calls, isEmpty);
    expect(c.read(receiptReviewProvider), isNull);
  });

  test('a problem keeps the photos for a retry and opens no review', () async {
    final (c, _, _) = await _rig(withKey: false);
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    await _read(c);
    var scan = c.read(receiptScanProvider);
    expect(scan.problem, isA<GeminiNoKey>());
    expect(scan.photos, 1);
    expect(scan.busy, isFalse);
    expect(c.read(receiptReviewProvider), isNull);

    await GeminiKeyService().write('key-1');
    vm.problemShown();
    await _read(c); // the retry uses the same photo, no new shot
    scan = c.read(receiptScanProvider);
    expect(scan.reviewReady, isTrue);
  });

  test('reset drops the photos', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    expect(c.read(receiptScanProvider).photos, 1);
    vm.reset();
    expect(c.read(receiptScanProvider).photos, 0);
  });

  test(
    'removing a photo leaves its place empty; the next shot fills it',
    () async {
      final (c, _, _) = await _rig();
      final vm = c.read(receiptScanProvider.notifier);
      for (final n in [1, 2, 3]) {
        vm.addShot(Uint8List.fromList([n]));
      }
      vm.startRetake(2);
      vm.removePhoto(0);
      expect(vm.slots.map((p) => p?.single), [null, 2, 3]);
      expect(c.read(receiptScanProvider).retake, 2);
      vm.removePhoto(2); // the retaken one: the retake ends with it
      expect(c.read(receiptScanProvider).retake, isNull);
      expect(vm.photos.map((p) => p.single), [2]);
      vm.addShot(Uint8List.fromList([9]));
      expect(vm.slots.map((p) => p?.single), [9, 2, null]);
    },
  );

  test(
    'a retake: the next shot replaces that photo, even with three',
    () async {
      final (c, _, _) = await _rig();
      final vm = c.read(receiptScanProvider.notifier);
      for (final n in [1, 2, 3]) {
        vm.addShot(Uint8List.fromList([n]));
      }
      expect(vm.addShot(Uint8List.fromList([9])), isFalse); // full
      vm.startRetake(1);
      expect(c.read(receiptScanProvider).canAddPhoto, isTrue);
      expect(vm.addShot(Uint8List.fromList([9])), isTrue);
      expect(vm.photos.map((p) => p.single), [1, 9, 3]);
      expect(c.read(receiptScanProvider).retake, isNull);
      vm.startRetake(0);
      vm.cancelRetake();
      expect(c.read(receiptScanProvider).retake, isNull);
      expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
    },
  );

  test('a retake takes one photo from the gallery, in its place', () async {
    final (c, photos, _) = await _rig(
      gallery: [
        [
          Uint8List.fromList([7]),
          Uint8List.fromList([8]),
        ],
        [
          Uint8List.fromList([5]),
        ],
      ],
    );
    final vm = c.read(receiptScanProvider.notifier);
    for (final n in [1, 2, 3]) {
      vm.addShot(Uint8List.fromList([n]));
    }
    vm.startRetake(2);
    expect(await vm.addFromGallery(), 1);
    expect(vm.photos.map((p) => p.single), [1, 2, 7]);
    // The viewer's "Gallery" replaces one photo too.
    await vm.replaceFromGallery(0);
    expect(vm.photos.map((p) => p.single), [5, 2, 7]);
    expect(photos.galleryOpened, 2);
  });

  test('reading drops a pending retake', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    vm.startRetake(0);
    await _read(c);
    expect(c.read(receiptScanProvider).retake, isNull);
    expect(c.read(receiptScanProvider).reviewReady, isTrue);
  });

  test('a cancelled reading keeps the photos and ignores the answer', () async {
    final gate = Completer<void>();
    final (c, _, api) = await _rig();
    api.gate = gate.future;
    final vm = c.read(receiptScanProvider.notifier);
    vm.addShot(_jpeg);
    final reading = _read(c);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(receiptScanProvider).busy, isTrue);
    vm.cancelRead();
    expect(c.read(receiptScanProvider).busy, isFalse);
    expect(c.read(receiptScanProvider).photos, 1);
    gate.complete();
    await reading;
    expect(c.read(receiptScanProvider).reviewReady, isFalse);
    expect(c.read(receiptReviewProvider), isNull);
  });

  test(
    'the model is told what is wanted now first, then what is bought most',
    () {
      const list = ListState(
        products: [
          Product(id: 'a', groupId: 'g', name: 'Rare', position: 1),
          Product(id: 'b', groupId: 'g', name: 'Often', position: 2, usage: 9),
          Product(
            id: 'c',
            groupId: 'g',
            name: 'Wanted',
            position: 3,
            planned: true,
          ),
          Product(
            id: 'd',
            groupId: 'g',
            name: 'Sometimes',
            position: 4,
            usage: 3,
          ),
        ],
      );
      expect(ReceiptScanViewModel.namesByImportance(list), [
        'Wanted',
        'Often',
        'Sometimes',
        'Rare',
      ]);
    },
  );
}
