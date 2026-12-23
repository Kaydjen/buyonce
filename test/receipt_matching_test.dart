import 'package:buyonce/data/repositories/receipt_alias_repository.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/receipt_matching.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _catalog = [
  'Milk',
  'Eggs',
  'Картошка',
  'Serek homogenizowany brzoskwiniowy',
  'Serek homogenizowany waniliowy',
];

void main() {
  group('text helpers', () {
    test('foldText lowers and drops accents', () {
      expect(foldText('ŁĄKA Śliwka'), 'laka sliwka');
      expect(foldText('Яйця'), 'яйця');
    });

    test(
      'printedKey keeps the words, not the weights, prices and tax letters',
      () {
        expect(
          printedKey('JajaSciol M 10szt C 1 x10,99 10,99C'),
          printedKey('JajaSciol M 12szt C 1 x11,49 11,49C'),
        );
        expect(
          printedKey('Podu ku Mega p kg C 1,620 x13,99 22,65C'),
          'podu ku mega',
        );
        expect(printedKey('3001994  12,99 A'), '');
      },
    );

    test('look-alikes: shared words, not the same name', () {
      expect(
        areLookAlikes(
          'Serek homogenizowany brzoskwiniowy',
          'Serek homogenizowany waniliowy',
        ),
        isTrue,
      );
      expect(areLookAlikes('Молоко', 'Молоко безлактозне'), isTrue);
      expect(areLookAlikes('Milk', 'Eggs'), isFalse);
      expect(areLookAlikes('Milk', 'milk'), isFalse);
      expect(lookAlikesOf('Serek homogenizowany waniliowy', _catalog), [
        'Serek homogenizowany brzoskwiniowy',
      ]);
    });

    test('a look-alike is told apart only by a word the line really has', () {
      const peach = 'Serek homogenizowany brzoskwiniowy';
      final twins = lookAlikesOf(peach, _catalog);
      expect(tellsApart(peach, twins, 'SEREK HOMOG BRZOSK 150G'), isTrue);
      expect(tellsApart(peach, twins, 'SEREK HOMOG 150G'), isFalse);
      expect(tellsApart(peach, twins, 'SEREK WANIL'), isFalse);
    });

    test(
      'the shorter name is told apart by the longer one\'s missing word',
      () {
        const names = ['Cheese', 'Cottage cheese'];
        final twins = lookAlikesOf('Cheese', names);
        expect(twins, ['Cottage cheese']);
        expect(tellsApart('Cheese', twins, 'SER ZOLTY 200G'), isTrue);
        expect(tellsApart('Cheese', twins, 'COTTAGE CHEESE 200G'), isFalse);
        expect(tellsApart('Cheese', twins, 'COTTAG SER'), isFalse);
        // The longer name still needs its own word.
        final longer = lookAlikesOf('Cottage cheese', names);
        expect(tellsApart('Cottage cheese', longer, 'SER ZOLTY 200G'), isFalse);
        expect(tellsApart('Cottage cheese', longer, 'COTTAGE 200G'), isTrue);
      },
    );

    test('the shorter name needs every look-alike to be a longer name', () {
      const names = ['Cheese', 'Cottage cheese', 'Cheese spread'];
      final twins = lookAlikesOf('Cheese', names);
      expect(tellsApart('Cheese', twins, 'SER ZOLTY'), isTrue);
      expect(
        tellsApart('Cheese', ['Cheese pie', 'Goat milk'], 'SER ZOLTY'),
        isFalse,
      );
    });
  });

  group('learned pairs', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'a pair is kept per list, the newest wins, forgetting removes it',
      () async {
        final repo = ReceiptAliasRepository(SettingsService());
        expect(await repo.load('g1'), isEmpty);
        await repo.learn('g1', {'jaja': 'p1', 'mleko': 'p2'});
        await repo.learn('g2', {'jaja': 'other'});
        expect(await repo.load('g1'), {'jaja': 'p1', 'mleko': 'p2'});
        expect(await repo.load('g2'), {'jaja': 'other'});
        await repo.learn('g1', {'jaja': 'p3'});
        expect((await repo.load('g1'))['jaja'], 'p3');
        await repo.forget('g1', ['jaja', 'unknown']);
        expect(await repo.load('g1'), {'mleko': 'p2'});
        // A new object reads what an old one stored.
        expect(await ReceiptAliasRepository(SettingsService()).load('g1'), {
          'mleko': 'p2',
        });
      },
    );

    test(
      'the oldest pairs go past the limit; damaged data reads as empty',
      () async {
        final repo = ReceiptAliasRepository(SettingsService());
        await repo.learn('g', {
          for (var i = 0; i < ReceiptAliasRepository.maxPerList + 5; i++)
            'k$i': 'p$i',
        });
        final kept = await repo.load('g');
        expect(kept.length, ReceiptAliasRepository.maxPerList);
        expect(kept.containsKey('k0'), isFalse);
        expect(
          kept.containsKey('k${ReceiptAliasRepository.maxPerList + 4}'),
          isTrue,
        );

        SharedPreferences.setMockInitialValues({
          ReceiptAliasRepository.storeKey: '{not json',
        });
        expect(
          await ReceiptAliasRepository(SettingsService()).load('g'),
          isEmpty,
        );
        await ReceiptAliasRepository(SettingsService()).learn('g', {'a': 'b'});
        expect(await ReceiptAliasRepository(SettingsService()).load('g'), {
          'a': 'b',
        });
      },
    );
  });
}
