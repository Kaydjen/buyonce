import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'photo_names_test.dart' show openAdd;
import 'product_photo_test.dart' show tinyPng;

void main() {
  testWidgets('the photo taken for a name becomes the photo of the added product', (
    tester,
  ) async {
    await openAdd(
      tester,
      photos: [tinyPng],
      script: (_) => ScriptedGeminiApi.text('{"names":["Skyr"]}'),
    );
    await tester.tap(find.byKey(const Key('photoButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chip-Skyr')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addCommit')));
    await tester.pumpAndSettle();
    // Back on the list: the new product carries the photo icon.
    expect(find.text('Skyr'), findsWidgets);
    expect(find.byKey(const Key('photoIcon')), findsOneWidget);
  });

  testWidgets('a draft removed before adding takes its photo with it', (
    tester,
  ) async {
    await openAdd(
      tester,
      photos: [tinyPng],
      script: (_) => ScriptedGeminiApi.text('{"names":["Skyr"]}'),
    );
    await tester.tap(find.byKey(const Key('photoButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chip-Skyr')));
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('remove-Skyr')));
    await tester.pumpAndSettle();
    // The same name typed again is a plain draft without a photo.
    await tester.enterText(find.byKey(const Key('draftField')), 'Skyr');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addCommit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('photoIcon')), findsNothing);
  });
}
