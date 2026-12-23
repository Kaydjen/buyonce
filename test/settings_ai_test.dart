import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/gemini_key_repository.dart';
import 'package:buyonce/data/repositories/settings_repository.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/kit/kit_switches.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_rig.dart';

Future<ProviderContainer> _openAi(WidgetTester tester) async {
  final container = await pumpApp(tester);
  await openSettings(tester);
  await tapKey(tester, 'aiTile');
  return container;
}

/// Picks a provider in the switch; the tile behind the sheet names one too.
Future<void> _pick(WidgetTester tester, String provider) => tapAndSettle(
  tester,
  find.descendant(
    of: find.byType(KitTrackSwitch<AiProvider>),
    matching: find.text(provider),
  ),
);

Future<void> _save(WidgetTester tester, String row, String text) async {
  await tapKey(tester, row);
  await enterInDialog(tester, text);
  await tapDialog(tester, 'Save');
}

Finder _inRow(String row, String text) =>
    find.descendant(of: find.byKey(Key(row)), matching: find.text(text));

List<String> _overlapsIn(WidgetTester tester, Finder scope) {
  final texts = <(String, Rect)>[];
  for (final e
      in find
          .descendant(of: scope, matching: find.byType(RichText))
          .hitTestable()
          .evaluate()) {
    final box = e.renderObject;
    if (box is! RenderParagraph || !box.hasSize) continue;
    final text = box.text.toPlainText().trim();
    if (text.isEmpty) continue;
    texts.add((text, box.localToGlobal(Offset.zero) & box.size));
  }
  final found = <String>[];
  for (var i = 0; i < texts.length; i++) {
    for (var j = i + 1; j < texts.length; j++) {
      final cut = texts[i].$2.intersect(texts[j].$2);
      if (cut.width > 2 && cut.height > 4) {
        found.add('"${texts[i].$1}" over "${texts[j].$1}"');
      }
    }
  }
  return found;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('switching the provider changes the model and persists', (
    tester,
  ) async {
    await _openAi(tester);

    // Default: Groq. Google is not offered.
    expect(_inRow('aiModelRow', 'qwen3.8-27b'), findsOneWidget);
    expect(find.text(AiProvider.google.displayName), findsNothing);

    await _pick(tester, 'Cloudflare');
    expect(_inRow('aiModelRow', 'gemma-4-26b-a4b-it'), findsOneWidget);

    // Persisted in SettingsRepository.
    final stored =
        (await SettingsRepository(SettingsService()).load() as Ok<AppSettings>)
            .value;
    expect(stored.aiProvider, AiProvider.cloudflare);
    expect(
      stored.selectedModel(AiProvider.cloudflare),
      '@cf/google/gemma-4-26b-a4b-it',
    );
  });

  testWidgets(
    'per-provider credentials persist independently and Remove clears only active provider',
    (tester) async {
      final container = await _openAi(tester);
      final repo = container.read(geminiKeyRepositoryProvider);

      // Save the key of Groq, the default.
      await _save(tester, 'apiKeyRow', 'groq-key-1111');
      expect(find.text('••••1111'), findsOneWidget);
      expect(find.byKey(const Key('accountIdRow')), findsNothing);

      // Switch to Cloudflare: accountIdRow appears, add both key and Account ID.
      await _pick(tester, 'Cloudflare');
      await _save(tester, 'apiKeyRow', 'cf-key-2222');
      await _save(tester, 'accountIdRow', 'cf-acc-3333');
      expect(find.text('••••2222'), findsOneWidget);
      expect(find.text('••••3333'), findsOneWidget);

      // Remove clears Cloudflare only, preserving Groq.
      await tapKey(tester, 'apiKeyRemove');
      expect(await repo.load(AiProvider.cloudflare), isNull);
      expect(await repo.loadAccountId(), isNull);
      expect(await repo.load(AiProvider.groq), 'groq-key-1111');

      // Switch back to Groq: its key is still there.
      await _pick(tester, 'Groq');
      expect(find.text('••••1111'), findsOneWidget);
    },
  );

  for (final variant in [StyleVariant.d1, StyleVariant.d7]) {
    for (final theme in [ThemeChoice.light, ThemeChoice.dark]) {
      testWidgets(
        '360 dp at 1.5x text scale with Cloudflare holds in ${variant.name} ${theme.name}',
        (tester) async {
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = await _openAi(tester);
          container.read(styleVariantProvider.notifier).select(variant);
          final vm = container.read(settingsProvider.notifier);
          await vm.setTheme(theme);
          await vm.setTextScale(TextScaleChoice.larger);
          await vm.setAiProvider(AiProvider.cloudflare);
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.byKey(const Key('accountIdRow')));
          await tester.pumpAndSettle();
          final aiCard = find
              .ancestor(
                of: find.byKey(const Key('aiModelRow')),
                matching: find.byType(Column),
              )
              .first;
          expect(find.text('gemma-4-26b-a4b-it'), findsWidgets);
          expect(tester.takeException(), isNull);
          expect(_overlapsIn(tester, aiCard), isEmpty);
        },
      );
    }
  }

  testWidgets(
    'Settings > AI hides Remove for bundled-only key and reverts after removing manual override',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            geminiKeyServiceProvider.overrideWithValue(
              GeminiKeyService(
                null,
                const BundledAiKeys(groqApiKey: 'gsk-bundled-9999'),
              ),
            ),
          ],
          child: const BuyOnceApp(),
        ),
      );
      await tester.pumpAndSettle();
      await openSettings(tester);
      await tapKey(tester, 'aiTile');

      expect(find.text('••••9999'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsNothing);

      // Save a manual override: masked key updates and Remove appears.
      await _save(tester, 'apiKeyRow', 'gsk-manual-1234');
      expect(find.text('••••1234'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsOneWidget);

      // Remove clears the manual override and falls back to the bundled key.
      await tapKey(tester, 'apiKeyRemove');
      expect(find.text('••••9999'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsNothing);
    },
  );
}
