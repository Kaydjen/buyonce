import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/settings_repository.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/app_settings.dart';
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
        theme: ThemeChoice.dark,
        textScale: TextScaleChoice.large,
      );
      expect(await repo().save(saved), isA<Ok<void>>());
      final result = await repo().load();
      expect((result as Ok<AppSettings>).value, saved);
    },
  );

  test(
    'an unknown theme falls back; settings of old versions are ignored',
    () async {
      SharedPreferences.setMockInitialValues({
        'autoSendEnabled': true,
        'autoSendSeconds': 1800,
        'theme': 'purple',
      });
      final result = await repo().load();
      expect((result as Ok<AppSettings>).value, const AppSettings());
    },
  );

  test('the view model loads stored values and saves changes', () async {
    SharedPreferences.setMockInitialValues({'textScale': 'large'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(settingsProvider), const AppSettings());
    await pumpEventQueue();
    expect(container.read(settingsProvider).textScale, TextScaleChoice.large);

    await container.read(settingsProvider.notifier).setTheme(ThemeChoice.dark);
    final stored = await repo().load();
    expect((stored as Ok<AppSettings>).value.theme, ThemeChoice.dark);
  });

  testWidgets('Settings opens from the menu with its settings', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    for (final key in ['themeTile', 'textSizeTile', 'versionRow']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
  });
}
