import 'dart:io';

import 'package:buyonce/core/theme/kit_tokens.dart';
import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_rig.dart';

KitTokens _colours(Brightness b) => KitTokens.of(b);

Color scaffoldColor(WidgetTester tester) =>
    tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor ??
    Theme.of(tester.element(find.byType(Scaffold).first))
        .scaffoldBackgroundColor;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('screens take colours from tokens, not from the palette or Colors', () {
    final offenders = <String>[];
    for (final file in Directory(
      'lib/presentation',
    ).listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      if (text.contains('theme/styles/') ||
          text.contains('AppColors') ||
          RegExp(r'\bColors\.').hasMatch(text) ||
          // Shapes and type come from the style too, never from the screens.
          RegExp(r'BorderRadius\.circular\(\s*[0-9]').hasMatch(text) ||
          RegExp(r'fontSize:|fontWeight:').hasMatch(text)) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty);
  });

  testWidgets('System / Light / Dark switch live and change every screen', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final vm = container.read(settingsProvider.notifier);

    await vm.setTheme(ThemeChoice.dark);
    await tester.pumpAndSettle();
    expect(scaffoldColor(tester), _colours(Brightness.dark).ground);

    await vm.setTheme(ThemeChoice.light);
    await tester.pumpAndSettle();
    expect(scaffoldColor(tester), _colours(Brightness.light).ground);

    // The main screen and Settings build in both themes without errors.
    for (final theme in [ThemeChoice.dark, ThemeChoice.light]) {
      await vm.setTheme(theme);
      await tester.pumpAndSettle();
      await openSettings(tester);
      expect(find.byKey(const Key('themeTile')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fresh install is Light even when the phone is dark', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
    await tester.pumpAndSettle();
    expect(scaffoldColor(tester), _colours(Brightness.light).ground);
    // System stays selectable: it follows the phone.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container
        .read(settingsProvider.notifier)
        .setTheme(ThemeChoice.system);
    await tester.pumpAndSettle();
    expect(scaffoldColor(tester), _colours(Brightness.dark).ground);
  });

  testWidgets('the sheet in Settings changes the theme', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
    await tester.pumpAndSettle();
    await openSettings(tester);
    for (final (name, brightness) in [
      ('Dark', Brightness.dark),
      ('Light', Brightness.light),
    ]) {
      await tapKey(tester, 'themeTile');
      await tapText(tester, name);
      expect(scaffoldColor(tester), _colours(brightness).ground);
    }
  });

  testWidgets(
    'every style variant builds the main screen and Settings in both themes',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
      await tester.pumpAndSettle();
      final container = containerOf(tester);
      await openSettings(tester);
      for (final variant in StyleVariant.values) {
        container.read(styleVariantProvider.notifier).select(variant);
        for (final theme in [ThemeChoice.dark, ThemeChoice.light]) {
          await container.read(settingsProvider.notifier).setTheme(theme);
          await tester.pumpAndSettle();
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
}
