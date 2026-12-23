import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/settings_repository.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_rig.dart';

SettingsRepository repo() => SettingsRepository(SettingsService());

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults when nothing is stored', () async {
    final result = await repo().load();
    expect((result as Ok<AppSettings>).value, const AppSettings());
  });

  test(
    'saved values are read back by a new repository (app restart)',
    () async {
      const saved = AppSettings(
        autoSendEnabled: false,
        autoSendSeconds: 900,
        theme: ThemeChoice.dark,
      );
      expect(await repo().save(saved), isA<Ok<void>>());
      final result = await repo().load();
      expect((result as Ok<AppSettings>).value, saved);
    },
  );

  test('an unknown stored period or theme falls back to the default', () async {
    SharedPreferences.setMockInitialValues({
      'autoSendSeconds': 7,
      'theme': 'purple',
    });
    final result = await repo().load();
    expect((result as Ok<AppSettings>).value, const AppSettings());
  });

  test('the view model loads stored values and saves changes', () async {
    SharedPreferences.setMockInitialValues({'autoSendSeconds': 1800});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(settingsProvider).autoSendSeconds, 3600);
    await pumpEventQueue();
    expect(container.read(settingsProvider).autoSendSeconds, 1800);

    await container.read(settingsProvider.notifier).setTheme(ThemeChoice.dark);
    final stored = await repo().load();
    expect((stored as Ok<AppSettings>).value.theme, ThemeChoice.dark);
  });

  testWidgets('Settings opens from the menu with its settings', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    expect(find.text('60 min'), findsOneWidget);
    for (final key in [
      'autoSendPeriod',
      'themeTile',
      'textSizeTile',
      'versionRow',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
  });

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  /// Leaves Settings and the menu under it.
  Future<void> closeSettings(WidgetTester tester) async {
    await back(tester);
    if (find.byKey(const Key('menuTile')).hitTestable().evaluate().isEmpty) {
      await back(tester);
    }
  }

  testWidgets(
    'the period offers 30 s and the new period sets the next deadline',
    (tester) async {
      await pumpApp(tester);
      await openSettings(tester);
      await tapKey(tester, 'autoSendPeriod');
      expect(find.text('30 s'), findsOneWidget);
      expect(find.text('120 min'), findsOneWidget);
      await tapText(tester, '5 min');
      expect(find.text('5 min'), findsOneWidget);
      await closeSettings(tester);

      expect(find.text('5 min'), findsNothing);
      await tapText(tester, 'Milk');
      // Each side of the deck shows the time left in its title.
      expect(find.text('5 min'), findsWidgets);
    },
  );

  testWidgets('switching auto-send off stops the timer', (tester) async {
    final container = await pumpApp(tester);
    await tapText(tester, 'Milk');
    expect(container.read(idleTimersProvider), isNotEmpty);
    expect(find.text('60 min'), findsWidgets);

    await openSettings(tester);
    await tapKey(tester, 'autoSendSwitch');
    await closeSettings(tester);
    expect(container.read(idleTimersProvider), isEmpty);
    expect(find.text('60 min'), findsNothing);

    // A new mark does not start a countdown either.
    await tapText(tester, 'Buns');
    expect(container.read(idleTimersProvider), isEmpty);
  });
}
