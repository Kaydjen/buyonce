import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/data/services/in_memory_update_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:buyonce/presentation/view_models/update/update_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_rig.dart' show openGroupSettings;

const _step = Duration(milliseconds: 10);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  StyleVariant variant,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        updateCheckDelayProvider.overrideWithValue(_step),
        updateServiceProvider.overrideWithValue(
          InMemoryUpdateService(progressStep: _step),
        ),
      ],
      child: const BuyOnceApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  container.read(styleVariantProvider.notifier).select(variant);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Flat (design 1) and soft (design 7) build their icon buttons differently.
  for (final variant in [StyleVariant.d1, StyleVariant.d7]) {
    group('icon-only buttons are named in design ${variant.label}', () {
      testWidgets('the main screen', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, variant);
        // The update check finishes: the menu tile says so.
        await tester.pump(_step * 3);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Menu, update available'), findsOneWidget);
        expect(find.bySemanticsLabel('Tell the group'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('group settings', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, variant);
        await openGroupSettings(tester);
        for (final label in ['Copy code', 'Rename group']) {
          expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
        }
        handle.dispose();
      });
    });
  }
}
