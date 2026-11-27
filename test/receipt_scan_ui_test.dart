import 'dart:convert';

import 'package:buyonce/data/repositories/receipt_alias_repository.dart';
import 'package:buyonce/domain/models/receipt_matching.dart';
import 'package:buyonce/domain/models/receipt_review.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';

import 'receipt_fixtures.dart';

import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/widgets/card_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'receipt_scan_rig.dart';

void main() {
  testWidgets('the scan icon is in Shop, not in Plan', (tester) async {
    await openShop(tester);
    expect(find.byKey(const Key('scanReceipt')), findsOneWidget);
    expect(find.byKey(const Key('addProducts')), findsNothing);
    await tester.tap(find.byKey(const Key('tabPlan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanReceipt')), findsNothing);
    expect(find.byKey(const Key('addProducts')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tabShop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanReceipt')), findsOneWidget);
  });

  testWidgets('one shot: Read sends it and the review opens', (tester) async {
    final rig = await openShop(tester);
    await tapScan(tester);
    await shoot(tester);
    expect(rig.camera.taken, 1);
    expect(rig.container.read(receiptScanProvider).photos, 1);
    await readNow(tester);
    final parts =
        ((rig.api.calls.first.body['contents'] as List).single as Map)['parts']
            as List;
    expect(parts.length, 2); // prompt + one photo
    expect((parts[0] as Map)['text'], contains('Milk'));
    // The camera is gone, the review is on screen.
    expect(find.byKey(const Key('cameraShutter')), findsNothing);
    expect(find.byKey(const Key('boughtHeader')), findsOneWidget);
    expect(rig.camera.closed, isTrue);
    final review = rig.container.read(receiptReviewProvider)!;
    expect(review.store, 'Auchan');
    expect(review.fresh.single.name, 'Komin');
  });

  testWidgets('no key: the key dialog first, no camera', (tester) async {
    final rig = await openShop(tester, withKey: false);
    await tapScan(tester);
    expect(find.byType(CardDialog), findsOneWidget);
    expect(rig.camera.opened, 0);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(rig.camera.opened, 0);
  });

  group('review screen', () {
    // The reader and the second reader disagree about the milk line.
    final disagree = jsonEncode({
      'matches': [
        {'index': 0, 'evidence': 'MLEKO', 'match': null},
      ],
    });

    Future<ProviderContainer> openReview(
      WidgetTester tester, {
      String? answer,
      String? matcher,
    }) async {
      final rig = await openShop(
        tester,
        script: (call) =>
            receiptReply(call, answer ?? defaultAnswer, matcher: matcher),
      );
      await tapScan(tester);
      await shoot(tester);
      await readNow(tester);
      return rig.container;
    }

    testWidgets('opens after reading: the list against the receipt', (
      tester,
    ) async {
      final c = await openReview(tester);
      expect(find.text('Auchan'), findsOneWidget);
      // Milk is one of the four planned products and is on the receipt.
      expect(find.text('Bought 1 of 4'), findsOneWidget);
      expect(find.byKey(const Key('inCard')), findsOneWidget);
      expect(find.byKey(const Key('checkCard')), findsNothing);
      expect(find.text('Milk'), findsWidgets);
      // The printed text is beside the match, to check it against.
      expect(find.byKey(const Key('printed-r0')), findsOneWidget);
      expect(find.text('MLEKO'), findsOneWidget);
      // What the list wanted and the receipt does not show.
      expect(find.byKey(const Key('missingCard')), findsOneWidget);
      expect(find.text('Salad'), findsOneWidget);
      // The other line is folded away and nothing is asked about it.
      expect(find.text('1 more receipt lines'), findsOneWidget);
      expect(find.text('Komin'), findsNothing);
      expect(find.text('Check off 1'), findsOneWidget);
      expect(c.read(receiptScanProvider).reviewReady, isFalse);
    });

    testWidgets(
      'Check off writes the mark, the trace, the receipt; learns the pair',
      (tester) async {
        final c = await openReview(tester);
        await tester.tap(find.byKey(const Key('markReceipt')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('markReceipt')), findsNothing);
        expect(find.text('Marked: 1'), findsOneWidget);
        final s = c.read(listViewModelProvider).requireValue;
        final milk = s.products.firstWhere((p) => p.name == 'Milk');
        expect(s.products.any((p) => p.name == 'Komin'), isFalse);
        final trip = s.trips.firstWhere((t) => t.userId == s.userId);
        expect(trip.marks.single.productId, milk.id);
        expect(trip.marks.single.receiptText, 'MLEKO');
        expect(trip.marks.single.price?.minor, 1000);
        expect(trip.receipts.single.store, 'Auchan');
        expect(c.read(receiptReviewProvider), isNull);
        // The photos are gone with the review.
        expect(c.read(receiptScanProvider.notifier).photos, isEmpty);
        final learned = await c
            .read(receiptAliasRepositoryProvider)
            .load(c.read(activeGroupIdProvider)!);
        // A line the readers agreed on was not asked about: nothing is taught.
        expect(learned, isEmpty);
      },
    );

    testWidgets('a line that is not on the list is added only when ticked', (
      tester,
    ) async {
      final c = await openReview(tester);
      await tester.tap(find.byKey(const Key('moreLines')));
      await tester.pumpAndSettle();
      expect(find.text('Komin'), findsOneWidget);
      await tester.tap(find.byKey(const Key('check-r1')));
      await tester.pumpAndSettle();
      expect(find.text('Check off 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('markReceipt')));
      await tester.pumpAndSettle();
      final s = c.read(listViewModelProvider).requireValue;
      final komin = s.products.firstWhere((p) => p.name == 'Komin');
      expect(komin.planned, isFalse);
      expect(s.myMarkIds, contains(komin.id));
    });

    testWidgets('back writes nothing and drops the review and the photos', (
      tester,
    ) async {
      final c = await openReview(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inCard')), findsNothing);
      expect(c.read(receiptReviewProvider), isNull);
      expect(c.read(receiptScanProvider.notifier).photos, isEmpty);
      final s = c.read(listViewModelProvider).requireValue;
      expect(s.products.any((p) => p.name == 'Komin'), isFalse);
      expect(s.trips.where((t) => t.userId == s.userId), isEmpty);
    });

    testWidgets(
      'a doubtful match is shown first, unticked, with the printed text and its reading',
      (tester) async {
        final c = await openReview(tester, matcher: disagree);
        expect(find.byKey(const Key('checkCard')), findsOneWidget);
        expect(find.byKey(const Key('inCard')), findsNothing);
        // The card says what to do, the row is a question until it is ticked.
        expect(find.text('Check the name'), findsOneWidget);
        expect(find.text('Milk?'), findsOneWidget);
        expect(find.byKey(const Key('printed-r0')), findsOneWidget);
        expect(find.text('mleko = milk'), findsOneWidget);
        // Nothing is ticked, so the button is on screen but off.
        expect(find.text('Check off 0'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('markReceipt')))
              .onPressed,
          isNull,
        );
        expect(find.text('Bought 0 of 4'), findsOneWidget);
        // The user looks at it and agrees.
        await tester.tap(find.byKey(const Key('check-r0')));
        await tester.pumpAndSettle();
        expect(find.text('Check off 1'), findsOneWidget);
        expect(find.text('Milk?'), findsNothing);
        expect(find.text('Milk'), findsWidgets);
        expect(find.text('Bought 1 of 4'), findsOneWidget);
        expect(c.read(receiptReviewProvider)!.chosen.single.name, 'Milk');
      },
    );

    testWidgets('a wrong match: pick another product, or "None of these"', (
      tester,
    ) async {
      final c = await openReview(tester, matcher: disagree);
      await tester.tap(find.byKey(const Key('name-r0')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pickerSearch')), 'bread');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bread'));
      await tester.pumpAndSettle();
      var row = c.read(receiptReviewProvider)!.found.single;
      expect(row.name, 'Bread');
      expect(row.checked, isTrue); // chosen by hand: a decision
      expect(find.byKey(const Key('checkCard')), findsNothing);

      await tester.tap(find.byKey(const Key('name-r0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pickNone')));
      await tester.pumpAndSettle();
      final review = c.read(receiptReviewProvider)!;
      // "None of these" answers the question "not on the list": it stays, unticked.
      expect(review.questions.single.answer, ReviewAnswer.notOnList);
      expect(review.found.single.checked, isFalse);
      expect(review.fresh.every((r) => !r.checked), isTrue);
    });

    testWidgets('a tick without an answer teaches nothing', (tester) async {
      final c = await openReview(tester, matcher: disagree);
      c.read(receiptReviewProvider.notifier).toggle('r0');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('markReceipt')));
      await tester.pumpAndSettle();
      final learned = await c
          .read(receiptAliasRepositoryProvider)
          .load(c.read(activeGroupIdProvider)!);
      expect(learned, isEmpty);
    });

    testWidgets('the answer yes teaches the printed line', (tester) async {
      final c = await openReview(tester, matcher: disagree);
      c.read(receiptReviewProvider.notifier).answer('r0', ReviewAnswer.yes);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('markReceipt')));
      await tester.pumpAndSettle();
      final learned = await c
          .read(receiptAliasRepositoryProvider)
          .load(c.read(activeGroupIdProvider)!);
      expect(learned[printedKey('MLEKO')], isNotNull);
    });

    testWidgets(
      'a product the receipt does not show can be pointed at a line',
      (tester) async {
        final c = await openReview(tester);
        // "Salad" is wanted, the receipt shows no salad; the spare line is its.
        await tester.tap(find.byKey(const ValueKey('missing-seed4')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('link-r1')));
        await tester.pumpAndSettle();
        final review = c.read(receiptReviewProvider)!;
        expect(review.confirmed.map((r) => r.name), contains('Salad'));
        expect(review.fresh, isEmpty);
        expect(find.byKey(const ValueKey('missing-seed4')), findsNothing);
        expect(find.text('Bought 2 of 4'), findsOneWidget);
      },
    );

    testWidgets('the photos of the receipt open for checking', (tester) async {
      await openReview(tester);
      await tester.tap(find.byKey(const Key('viewReceipt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receiptPhotos')), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inCard')), findsOneWidget);
    });

    testWidgets(
      'a spare line is renamed in place; a catalog name moves it up',
      (tester) async {
        final c = await openReview(tester);
        await tester.tap(find.byKey(const Key('moreLines')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('name-r1')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Eggs');
        await tester.tap(find.widgetWithText(TextButton, 'Save'));
        await tester.pumpAndSettle();
        final review = c.read(receiptReviewProvider)!;
        expect(review.fresh, isEmpty);
        expect(review.confirmed.map((r) => r.name), ['Milk', 'Eggs']);
        expect(find.text('Check off 2'), findsOneWidget);
      },
    );
  });
}
