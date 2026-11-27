import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/widgets/card_dialog.dart';
import 'package:flutter/material.dart';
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
    // No question for this receipt: "Found on the receipt" opens first.
    expect(find.byKey(const Key('summaryPage')), findsOneWidget);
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
}
