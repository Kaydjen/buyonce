import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:buyonce/core/utils/photo_fit.dart';
import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/group_repository.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/data/repositories/local_list_merger.dart';
import 'package:buyonce/data/services/in_memory_group_service.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/data/services/list_snapshot.dart';
import 'package:buyonce/data/services/photo_bytes_store.dart';
import 'package:buyonce/data/services/photo_service.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'widget_test.dart' show pumpApp, rowNamed;

/// A real 1 x 1 PNG, so `Image.memory` can draw it.
final tinyPng = Uint8List.fromList(
  img.encodePng(img.Image(width: 1, height: 1)),
);

Product product(String id, String name, String group, {bool photo = false}) =>
    Product(id: id, groupId: group, name: name, position: 1, hasPhoto: photo);

void main() {
  group('the list service keeps photos', () {
    test(
      'a photo sets the flag, reads back, is replaced and removed',
      () async {
        final lists = InMemoryListService(seed: false);
        final groups = GroupRepository(
          InMemoryGroupService(seed: false),
          lists,
        );
        final g = (await groups.ensurePersonal('me') as Ok).value;
        final repo = ListRepository(lists, groups, groupId: g.id);
        final milk = ((await repo.addProduct(
          'Milk',
          planned: true,
        )) as Ok<Product>).value;
        expect(milk.hasPhoto, isFalse);

        final first = Uint8List.fromList([1, 2, 3]);
        expect(await repo.setPhoto(milk.id, first), isA<Ok<void>>());
        var products = ((await repo.getProducts()) as Ok<List<Product>>).value;
        expect(products.single.hasPhoto, isTrue);
        expect(((await repo.getPhoto(milk.id)) as Ok<Uint8List?>).value, first);

        final second = Uint8List.fromList([4, 5]);
        await repo.setPhoto(milk.id, second);
        expect(
          ((await repo.getPhoto(milk.id)) as Ok<Uint8List?>).value,
          second,
        );

        await repo.removePhoto(milk.id);
        products = ((await repo.getProducts()) as Ok<List<Product>>).value;
        expect(products.single.hasPhoto, isFalse);
        expect(
          ((await repo.getPhoto(milk.id)) as Ok<Uint8List?>).value,
          isNull,
        );
      },
    );

    test('a photo of an unknown product is refused', () async {
      final lists = InMemoryListService(seed: false);
      final r = await lists.setPhoto('g', 'nope', Uint8List.fromList([1]));
      expect(r, isA<Failure<void>>());
    });

    test('the flag survives the saved snapshot', () {
      final s = ListSnapshot(
        products: [
          product('a', 'Milk', 'g', photo: true),
          product('b', 'Tea', 'g'),
        ],
        plans: const [],
        trips: const [],
      );
      final back = ListSnapshot.tryParse(s.toJson())!;
      expect(back.products.map((p) => p.hasPhoto), [true, false]);
    });
  });

  group('fitting a photo', () {
    test('a small photo is kept as it is', () async {
      final small = Uint8List.fromList(List.filled(1000, 7));
      expect(await fitProductPhoto(small), same(small));
    });

    test('something that is not an image and too big is refused', () async {
      final junk = Uint8List.fromList(List.filled(2000, 7));
      expect(await fitProductPhoto(junk, maxBytes: 1000), isNull);
      expect(await fitProductPhoto(Uint8List(0)), isNull);
    });

    test('a big image is encoded again under the limit', () async {
      final random = Random(1);
      final noisy = img.Image(width: 1600, height: 1200);
      for (final p in noisy) {
        p
          ..r = random.nextInt(256)
          ..g = random.nextInt(256)
          ..b = random.nextInt(256);
      }
      final big = Uint8List.fromList(img.encodeJpg(noisy, quality: 98));
      expect(big.length, greaterThan(productPhotoMaxBytes));
      final fitted = await tester0(() => fitProductPhoto(big));
      expect(fitted, isNotNull);
      expect(fitted!.length, lessThanOrEqualTo(productPhotoMaxBytes));
      expect(img.decodeImage(fitted), isNotNull);
    });
  });

  test('the file store writes, reads and deletes a photo', () async {
    final dir = await Directory.systemTemp.createTemp('photos');
    addTearDown(() => dir.delete(recursive: true));
    final store = FilePhotoBytesStore(root: () async => dir);
    expect(await store.read('g', 'p'), isNull);
    await store.write('g', 'p', Uint8List.fromList([1, 2, 3]));
    expect(await store.read('g', 'p'), [1, 2, 3]);
    await store.write('g', 'p', Uint8List.fromList([9]));
    expect(await store.read('g', 'p'), [9]);
    await store.delete('g', 'p');
    expect(await store.read('g', 'p'), isNull);
    // Nothing but the photo folder is left behind, and no temporary file.
    final left = Directory('${dir.path}/local_photos').listSync();
    expect(left, isEmpty);
  });

  group('signing in moves the photos of the local list', () {
    const local = 'personal-me';
    const cloudGroup = 'personal-uid-1';

    test(
      'a new product takes its photo, a known one only when it has none',
      () async {
        final local0 = InMemoryListService(seed: false);
        await local0.createProduct(product('a', 'Milk', local));
        await local0.createProduct(product('b', 'Bread', local));
        await local0.createProduct(product('c', 'Tea', local));
        await local0.setPhoto(local, 'a', Uint8List.fromList([1]));
        await local0.setPhoto(local, 'b', Uint8List.fromList([2]));
        await local0.setPhoto(local, 'c', Uint8List.fromList([3]));

        final cloud = InMemoryListService(seed: false);
        await cloud.createProduct(
          product('x', 'bread', cloudGroup),
        ); // no photo
        await cloud.createProduct(product('y', 'TEA', cloudGroup, photo: true));
        await cloud.setPhoto(cloudGroup, 'y', Uint8List.fromList([77]));

        await LocalListMerger(local: local0, cloud: cloud).merge('uid-1');

        final cloudProducts =
            ((await cloud.getProducts(cloudGroup)) as Ok<List<Product>>).value;
        final byName = {for (final p in cloudProducts) p.name.toLowerCase(): p};
        Future<Uint8List?> photoOf(Product p) async =>
            ((await cloud.getPhoto(cloudGroup, p.id)) as Ok<Uint8List?>).value;
        expect(await photoOf(byName['milk']!), [1]); // new product, photo moved
        expect(await photoOf(byName['bread']!), [2]); // known, had none
        expect(await photoOf(byName['tea']!), [77]); // known, keeps its own
        // The local copy and its photos are gone.
        expect(
          ((await local0.getPhoto(local, 'a')) as Ok<Uint8List?>).value,
          isNull,
        );
      },
    );
  });

  testWidgets(
    'the long-press menu takes a photo; the row shows the icon and opens it',
    (tester) async {
      final camera = ScriptedPhotoService([tinyPng]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [photoServiceProvider.overrideWithValue(camera)],
          child: const BuyOnceApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tabPlan')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photoIcon')), findsNothing);

      await tester.longPress(rowNamed('Bread'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menuPhoto')));
      await tester.pumpAndSettle();
      expect(camera.taken, 1);
      // The menu is closed and the row carries the photo icon.
      expect(find.byKey(const Key('menuPhoto')), findsNothing);
      expect(find.byKey(const Key('photoIcon')), findsOneWidget);

      await tester.tap(find.byKey(const Key('photoIcon')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('productPhoto')), findsOneWidget);

      // The viewer removes the photo and closes.
      await tester.tap(find.byKey(const Key('photoRemove')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('productPhoto')), findsNothing);
      expect(find.byKey(const Key('photoIcon')), findsNothing);
    },
  );

  testWidgets('a camera that fails leaves no photo and says so', (
    tester,
  ) async {
    final camera = ScriptedPhotoService(const [], error: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [photoServiceProvider.overrideWithValue(camera)],
        child: const BuyOnceApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabPlan')));
    await tester.pumpAndSettle();
    await tester.longPress(rowNamed('Bread'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menuPhoto')));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't save the photo"), findsOneWidget);
    expect(find.byKey(const Key('photoIcon')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a long press menu has four icons', (tester) async {
    await pumpApp(tester);
    await tester.longPress(rowNamed('Bread'));
    await tester.pumpAndSettle();
    for (final k in ['menuRename', 'menuAmount', 'menuPhoto', 'menuDelete']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
  });
}

/// Runs [body] with real time: the image work runs in an isolate.
Future<T> tester0<T>(Future<T> Function() body) => body();
