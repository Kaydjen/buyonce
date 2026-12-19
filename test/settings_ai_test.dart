import 'package:buyonce/core/theme/app_theme.dart';
import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/gemini_key_repository.dart';
import 'package:buyonce/data/repositories/settings_repository.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/l10n/app_localizations.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:buyonce/presentation/widgets/anchored_dropdown.dart';
import 'package:buyonce/presentation/widgets/card_dialog.dart';
import 'package:buyonce/presentation/widgets/titled_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _openSettings(WidgetTester tester) async {
  await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menuButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('aiProviderButton')));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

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

  testWidgets('switching provider and model updates dropdowns and persists', (
    tester,
  ) async {
    await _openSettings(tester);

    // Default: Google, gemini-3.5-flash-lite.
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('gemini-3.5-flash-lite'), findsOneWidget);

    // Pick another Google model.
    await tester.tap(find.byKey(const Key('aiModelButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiModel-gemini-3.8-flash')));
    await tester.pumpAndSettle();
    expect(find.text('gemini-3.8-flash'), findsOneWidget);

    // Switch provider to Groq: model updates to Groq's model.
    await tester.tap(find.byKey(const Key('aiProviderButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiProvider-groq')));
    await tester.pumpAndSettle();
    expect(find.text('Groq'), findsOneWidget);
    expect(find.text('qwen3.8-27b'), findsOneWidget);

    // Switch provider to Cloudflare: model updates to Cloudflare's model.
    await tester.tap(find.byKey(const Key('aiProviderButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiProvider-cloudflare')));
    await tester.pumpAndSettle();
    expect(find.text('Cloudflare'), findsOneWidget);
    expect(find.text('gemma-4-26b-a4b-it'), findsOneWidget);

    // Persisted in SettingsRepository.
    final stored =
        (await SettingsRepository(SettingsService()).load() as Ok<AppSettings>)
            .value;
    expect(stored.aiProvider, AiProvider.cloudflare);
    expect(stored.selectedModel(AiProvider.google), 'gemini-3.8-flash');
    expect(
      stored.selectedModel(AiProvider.cloudflare),
      '@cf/google/gemma-4-26b-a4b-it',
    );
  });

  testWidgets(
    'AnchoredDropdown auto-flips below near top and above near bottom',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selected = 'a';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(StyleVariant.d1),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SafeArea(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AnchoredDropdown<String>(
                    key: const Key('topDropdown'),
                    items: const [
                      AnchoredDropdownItem('a', 'Alpha'),
                      AnchoredDropdownItem('b', 'Beta'),
                    ],
                    selected: selected,
                    onSelected: (v) => selected = v,
                  ),
                  AnchoredDropdown<String>(
                    key: const Key('bottomDropdown'),
                    items: const [
                      AnchoredDropdownItem('a', 'Alpha'),
                      AnchoredDropdownItem('b', 'Beta'),
                    ],
                    selected: selected,
                    onSelected: (v) => selected = v,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final topBtnRect = tester.getRect(find.byKey(const Key('topDropdown')));
      await tester.tap(find.byKey(const Key('topDropdown')));
      await tester.pumpAndSettle();
      final topMenuRect = tester.getRect(
        find.byKey(const Key('anchoredDropdownMenu')),
      );
      expect(topMenuRect.top, greaterThanOrEqualTo(topBtnRect.bottom));

      // Close menu.
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();

      final bottomBtnRect = tester.getRect(
        find.byKey(const Key('bottomDropdown')),
      );
      await tester.tap(find.byKey(const Key('bottomDropdown')));
      await tester.pumpAndSettle();
      final bottomMenuRect = tester.getRect(
        find.byKey(const Key('anchoredDropdownMenu')),
      );
      expect(bottomMenuRect.bottom, lessThanOrEqualTo(bottomBtnRect.top));
    },
  );

  testWidgets(
    'per-provider credentials persist independently and Remove clears only active provider',
    (tester) async {
      final container = await _openSettings(tester);
      final repo = container.read(geminiKeyRepositoryProvider);

      // Save Google key.
      await tester.tap(find.byKey(const Key('apiKeyRow')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(CardDialog),
          matching: find.byType(TextField),
        ),
        'goog-key-1111',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('••••1111'), findsOneWidget);
      expect(find.byKey(const Key('accountIdRow')), findsNothing);

      // Switch to Groq: no key shown yet, no accountIdRow.
      await tester.tap(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiProvider-groq')));
      await tester.pumpAndSettle();
      expect(find.text('Add'), findsOneWidget);
      expect(find.byKey(const Key('accountIdRow')), findsNothing);
      expect(find.byKey(const Key('apiKeyRemove')), findsNothing);

      // Switch to Cloudflare: accountIdRow appears, add both key and Account ID.
      await tester.tap(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiProvider-cloudflare')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('accountIdRow')), findsOneWidget);

      await tester.tap(find.byKey(const Key('apiKeyRow')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(CardDialog),
          matching: find.byType(TextField),
        ),
        'cf-key-2222',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('accountIdRow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('accountIdRow')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(CardDialog),
          matching: find.byType(TextField),
        ),
        'cf-acc-3333',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('••••2222'), findsOneWidget);
      expect(find.text('••••3333'), findsOneWidget);

      // Remove clears Cloudflare only, preserving Google.
      await tester.ensureVisible(find.byKey(const Key('apiKeyRemove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apiKeyRemove')));
      await tester.pumpAndSettle();
      expect(await repo.load(AiProvider.cloudflare), isNull);
      expect(await repo.loadAccountId(), isNull);
      expect(await repo.load(AiProvider.google), 'goog-key-1111');

      // Switch back to Google: Google key is still there.
      await tester.ensureVisible(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiProvider-google')));
      await tester.pumpAndSettle();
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

          final container = await _openSettings(tester);
          container.read(styleVariantProvider.notifier).select(variant);
          final vm = container.read(settingsProvider.notifier);
          await vm.setTheme(theme);
          await vm.setTextScale(TextScaleChoice.larger);
          await vm.setAiProvider(AiProvider.cloudflare);
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.byKey(const Key('accountIdRow')));
          await tester.pumpAndSettle();
          final aiCard = find.ancestor(
            of: find.byKey(const Key('aiProviderButton')),
            matching: find.byType(TitledCard),
          );
          expect(find.text('gemma-4-26b-a4b-it'), findsOneWidget);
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
      await tester.tap(find.byKey(const Key('menuButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('aiProviderButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiProvider-groq')));
      await tester.pumpAndSettle();

      expect(find.text('••••9999'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsNothing);

      // Save a manual override: masked key updates and Remove appears.
      await tester.tap(find.byKey(const Key('apiKeyRow')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(CardDialog),
          matching: find.byType(TextField),
        ),
        'gsk-manual-1234',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('••••1234'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsOneWidget);

      // Remove clears the manual override and falls back to the bundled key.
      await tester.ensureVisible(find.byKey(const Key('apiKeyRemove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apiKeyRemove')));
      await tester.pumpAndSettle();
      expect(find.text('••••9999'), findsOneWidget);
      expect(find.byKey(const Key('apiKeyRemove')), findsNothing);
    },
  );
}
