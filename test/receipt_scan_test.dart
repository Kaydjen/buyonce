import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:buyonce/data/repositories/gemini_client.dart';
import 'package:buyonce/data/repositories/receipt_parsing_repository.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/photo_service.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'receipt_fixtures.dart';

final _jpeg = Uint8List.fromList([1, 2, 3]);

const _answer = {
  'store': 'Auchan',
  'currency': 'PLN',
  'total': '35,00',
  'lines': [
    {
      'raw': 'MLEKO',
      'kind': 'item',
      'evidence': 'MLEKO',
      'meaning': 'mleko = milk',
      'match': 'Milk',
      'confidence': 'high',
      'price': '10,00',
    },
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
  // This flow is scripted in Google's shapes, which Settings does not offer now.
  // The stored settings are read first, so that they do not undo the choice.
  container.read(settingsProvider);
  await pumpEventQueue();
  await container
      .read(settingsProvider.notifier)
      .setAiProvider(AiProvider.google);
  await container.read(listViewModelProvider.future);
  return (container, camera, api);
}

Future<void> _read(ProviderContainer c) => c
    .read(receiptScanProvider.notifier)
    .read(language: 'English', fallbackCurrency: 'PLN');

void main() {
  test('photos are counted, at most five; reading opens the review', () async {
    final (c, _, api) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    expect(c.read(receiptScanProvider).photos, 0);
    for (var i = 0; i < 5; i++) {
      expect(vm.addShot(Uint8List.fromList([i])), isTrue);
    }
    expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
    expect(vm.addShot(_jpeg), isFalse); // the limit
    expect(vm.photos.map((p) => p.single), [0, 1, 2, 3, 4]); // in order taken

    await _read(c);
    final scan = c.read(receiptScanProvider);
    expect(scan.reviewReady, isTrue);
    expect(scan.photos, 5); // kept in memory for the review to show
    expect(scan.problem, isNull);
    final parts =
        ((api.calls.first.body['contents'] as List).single as Map)['parts']
            as List;
    expect(parts.length, 6); // prompt + 5 photos
    final review = c.read(receiptReviewProvider)!;
    expect(review.found.single.product!.name, 'Milk');
    expect(review.fresh.single.name, 'Komin');

    vm.reviewShown();
    expect(c.read(receiptScanProvider).reviewReady, isFalse);
    expect(vm.photos.length, 5);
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
    vm.addShot(_jpeg);
    vm.addShot(_jpeg);
    expect(await vm.addFromGallery(), 2); // room for two of the three
    expect(c.read(receiptScanProvider).photos, 5);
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

  test('a shot can be taken back; the rest move up', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    for (final n in [1, 2, 3]) {
      vm.addShot(Uint8List.fromList([n]));
    }
    vm.removePhoto(0);
    expect(vm.photos.map((p) => p.single), [2, 3]);
    expect(c.read(receiptScanProvider).photos, 2);
    vm.removePhoto(5); // out of range: nothing happens
    expect(c.read(receiptScanProvider).photos, 2);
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

  test('removing a photo keeps the retake on the same photo', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    for (final n in [1, 2, 3]) {
      vm.addShot(Uint8List.fromList([n]));
    }
    vm.startRetake(2);
    vm.removePhoto(0);
    expect(vm.photos.map((p) => p.single), [2, 3]);
    expect(c.read(receiptScanProvider).retake, 1); // still the photo 3
    vm.removePhoto(1); // the retaken one: the retake ends with it
    expect(c.read(receiptScanProvider).retake, isNull);
    expect(vm.photos.map((p) => p.single), [2]);
    vm.addShot(Uint8List.fromList([9]));
    expect(vm.photos.map((p) => p.single), [2, 9]); // appended, no holes
  });

  test('a retake: the next shot replaces that photo, even with five', () async {
    final (c, _, _) = await _rig();
    final vm = c.read(receiptScanProvider.notifier);
    for (final n in [1, 2, 3, 4, 5]) {
      vm.addShot(Uint8List.fromList([n]));
    }
    expect(vm.addShot(Uint8List.fromList([9])), isFalse); // full
    vm.startRetake(1);
    expect(c.read(receiptScanProvider).canAddPhoto, isTrue);
    expect(vm.addShot(Uint8List.fromList([9])), isTrue);
    expect(vm.photos.map((p) => p.single), [1, 9, 3, 4, 5]);
    expect(c.read(receiptScanProvider).retake, isNull);
    vm.startRetake(0);
    vm.cancelRetake();
    expect(c.read(receiptScanProvider).retake, isNull);
    expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
  });

  test('the gallery takes only the room that is left, in order', () async {
    final (c, photos, _) = await _rig(
      gallery: [
        [
          for (final n in [7, 8, 9, 6]) Uint8List.fromList([n]),
        ],
      ],
    );
    final vm = c.read(receiptScanProvider.notifier);
    for (final n in [1, 2, 3]) {
      vm.addShot(Uint8List.fromList([n]));
    }
    expect(await vm.addFromGallery(), 2);
    expect(vm.photos.map((p) => p.single), [1, 2, 3, 7, 8]);
    expect(photos.galleryOpened, 1);
  });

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
    expect(await vm.replaceFromGallery(0), isTrue);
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

  test('ReceiptScanViewModel caps photos at 1 for Groq and 5 for Google/Cloudflare', () async {
    final (c, _, _) = await _rig(
      gallery: [
        [_jpeg, _jpeg, _jpeg, _jpeg, _jpeg],
      ],
    );
    final settings = c.read(settingsProvider.notifier);
    final vm = c.read(receiptScanProvider.notifier);

    expect(c.read(receiptScanProvider).maxPhotos, 5);
    await pumpEventQueue();
    await settings.setAiProvider(AiProvider.groq);
    expect(c.read(receiptScanProvider).maxPhotos, 1);
    expect(await vm.addFromGallery(), 1);
    expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
    expect(vm.addShot(_jpeg), isFalse);

    await settings.setAiProvider(AiProvider.cloudflare);
    expect(c.read(receiptScanProvider).maxPhotos, 5);
    expect(c.read(receiptScanProvider).canAddPhoto, isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(vm.addShot(_jpeg), isTrue);
    expect(c.read(receiptScanProvider).canAddPhoto, isFalse);
  });

  test(
    'ReceiptParsingRepository.read rejects photos exceeding maxPhotos',
    () async {
      await GeminiKeyService().write('key-1', provider: AiProvider.groq);
      final api = ScriptedGeminiApi(
        (_) => ScriptedGeminiApi.groqText(jsonEncode(_answer)),
      );
      final repo = ReceiptParsingRepository(
        GeminiClient(api, GeminiKeyService(), provider: () => AiProvider.groq),
      );
      final result = await repo.read(
        List.filled(2, _jpeg),
        language: 'English',
        models: const ['qwen/qwen3.8-27b'],
        knownNames: const ['Milk'],
        fallbackCurrency: 'PLN',
        maxPhotos: 1,
      );
      expect(result, isA<NoReceipt>());
      expect((result as NoReceipt).outcome, isA<GeminiFailed>());
      expect(api.calls, isEmpty);
    },
  );
}
