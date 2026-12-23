import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/gemini_client.dart';
import 'package:buyonce/data/repositories/gemini_key_repository.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:buyonce/main.dart';
import 'package:buyonce/presentation/view_models/settings/gemini_key_view_model.dart';
import 'package:buyonce/presentation/widgets/card_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openGemini(WidgetTester tester) async {
  await tester.pumpWidget(const ProviderScope(child: BuyOnceApp()));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menuButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('apiKeyRow')));
  await tester.pumpAndSettle();
}

void main() {
  group('GeminiKeyRepository', () {
    test(
      'saves the key without the spaces around it and reads it back',
      () async {
        final repo = GeminiKeyRepository(GeminiKeyService());
        expect(await repo.load(), isNull);
        final saved = await repo.save('  AIza-test-key-1234 \n');
        expect((saved as Ok<String>).value, 'AIza-test-key-1234');
        // A new service on the same storage = the app after a restart.
        expect(
          await GeminiKeyRepository(GeminiKeyService()).load(),
          'AIza-test-key-1234',
        );
      },
    );

    test('refuses an empty key and a key with a space inside', () async {
      final repo = GeminiKeyRepository(GeminiKeyService());
      for (final bad in ['', '   ', 'two words', 'a\nb']) {
        final result = await repo.save(bad);
        expect(result, isA<Failure<String>>(), reason: bad);
        expect((result as Failure<String>).error, GeminiKeyError.invalid);
      }
      expect(await repo.load(), isNull);
    });

    test('clear removes the key', () async {
      final repo = GeminiKeyRepository(GeminiKeyService());
      await repo.save('AIza-test-key-1234');
      await repo.clear();
      expect(await repo.load(), isNull);
    });

    test('keeps Google geminiApiKey backwards compatibility', () async {
      FlutterSecureStorage.setMockInitialValues({
        'geminiApiKey': 'legacy-google-key',
      });
      final repo = GeminiKeyRepository(GeminiKeyService());
      expect(await repo.load(), 'legacy-google-key');
      expect(await repo.load(AiProvider.google), 'legacy-google-key');
    });

    test('stores per-provider keys independently', () async {
      final repo = GeminiKeyRepository(GeminiKeyService());
      await repo.save('google-key', provider: AiProvider.google);
      await repo.save('groq-key', provider: AiProvider.groq);
      await repo.save('cf-key', provider: AiProvider.cloudflare);

      expect(await repo.load(AiProvider.google), 'google-key');
      expect(await repo.load(AiProvider.groq), 'groq-key');
      expect(await repo.load(AiProvider.cloudflare), 'cf-key');

      await repo.clear(AiProvider.groq);
      expect(await repo.load(AiProvider.google), 'google-key');
      expect(await repo.load(AiProvider.groq), isNull);
      expect(await repo.load(AiProvider.cloudflare), 'cf-key');
    });

    test('validates, stores and clears Cloudflare Account ID', () async {
      final repo = GeminiKeyRepository(GeminiKeyService());
      expect(await repo.loadAccountId(), isNull);

      for (final bad in ['', '   ', 'has space', 'a\nb']) {
        final result = await repo.saveAccountId(bad);
        expect(result, isA<Failure<String>>(), reason: bad);
        expect((result as Failure<String>).error, GeminiKeyError.invalid);
      }

      final saved = await repo.saveAccountId('  cf-account-123 \n');
      expect((saved as Ok<String>).value, 'cf-account-123');
      expect(await repo.loadAccountId(), 'cf-account-123');

      await repo.clearAccountId();
      expect(await repo.loadAccountId(), isNull);
    });

    test('loadCredentials and clear(cloudflare) handle Account ID and clearAll wipes all 4 keys', () async {
      final repo = GeminiKeyRepository(GeminiKeyService());
      await repo.save('google-key', provider: AiProvider.google);
      await repo.save('groq-key', provider: AiProvider.groq);
      await repo.save('cf-key', provider: AiProvider.cloudflare);
      await repo.saveAccountId('cf-account');

      // Account ID is only loaded for providers that require it.
      expect(
        await repo.loadCredentials(AiProvider.google),
        const AiCredentials(apiKey: 'google-key'),
      );
      expect(
        await repo.loadCredentials(AiProvider.cloudflare),
        const AiCredentials(apiKey: 'cf-key', accountId: 'cf-account'),
      );

      // Clearing Cloudflare also removes its Account ID, leaving others intact.
      expect(await repo.clear(AiProvider.cloudflare), isA<Ok<void>>());
      expect(await repo.load(AiProvider.cloudflare), isNull);
      expect(await repo.loadAccountId(), isNull);
      expect(await repo.load(AiProvider.google), 'google-key');
      expect(await repo.load(AiProvider.groq), 'groq-key');

      await repo.save('cf-key-2', provider: AiProvider.cloudflare);
      await repo.saveAccountId('cf-account-2');
      expect(await repo.clearAll(), isA<Ok<void>>());
      expect(await repo.load(AiProvider.google), isNull);
      expect(await repo.load(AiProvider.groq), isNull);
      expect(await repo.load(AiProvider.cloudflare), isNull);
      expect(await repo.loadAccountId(), isNull);
    });

    test('falls back to bundled keys, allows manual override, and reverts on clear', () async {
      const bundled = BundledAiKeys(
        googleApiKey: 'goog-bundled-1111',
        groqApiKey: 'groq-bundled-2222',
        cloudflareApiKey: 'cf-bundled-3333',
        cloudflareAccountId: 'cf-acc-4444',
      );
      final service = GeminiKeyService(null, bundled);
      final repo = GeminiKeyRepository(service);

      expect(await repo.load(AiProvider.google), 'goog-bundled-1111');
      expect(await repo.load(AiProvider.groq), 'groq-bundled-2222');
      expect(await repo.load(AiProvider.cloudflare), 'cf-bundled-3333');
      expect(await repo.loadAccountId(), 'cf-acc-4444');

      final cfCreds = await repo.loadCredentials(AiProvider.cloudflare);
      expect(cfCreds.bundledOnly, isTrue);
      expect(cfCreds.canRemove, isFalse);
      expect(cfCreds.isConfigured(AiProvider.cloudflare), isTrue);

      // Manual override replaces the bundled key and can be removed.
      await repo.save('groq-manual-9999', provider: AiProvider.groq);
      expect(await repo.load(AiProvider.groq), 'groq-manual-9999');
      final overridden = await repo.loadCredentials(AiProvider.groq);
      expect(overridden.bundledOnly, isFalse);
      expect(overridden.canRemove, isTrue);

      // Clearing the stored override reverts cleanly to the bundled key.
      await repo.clear(AiProvider.groq);
      expect(await repo.load(AiProvider.groq), 'groq-bundled-2222');
      final reverted = await repo.loadCredentials(AiProvider.groq);
      expect(reverted.bundledOnly, isTrue);
      expect(reverted.canRemove, isFalse);

      // GeminiClient uses bundled keys when secure storage is empty.
      final api = ScriptedGeminiApi((_) => ScriptedGeminiApi.groqText('{}'));
      final client = GeminiClient(
        api,
        service,
        provider: () => AiProvider.groq,
      );
      final outcome = await client.generate(
        const GeminiRequest(prompt: 'hi', schema: {}),
        AiProvider.groq.orderedModels(null),
      );
      expect(outcome, isA<GeminiOk>());
      expect(api.calls.single.apiKey, 'groq-bundled-2222');
    });

    test(
      'falls back to bundled keys, allows manual override, and reverts on clear',
      () async {
        const bundled = BundledAiKeys(
          googleApiKey: 'goog-bundled-1111',
          groqApiKey: 'groq-bundled-2222',
          cloudflareApiKey: 'cf-bundled-3333',
          cloudflareAccountId: 'cf-acc-4444',
        );
        final service = GeminiKeyService(null, bundled);
        final repo = GeminiKeyRepository(service);

        expect(await repo.load(AiProvider.google), 'goog-bundled-1111');
        expect(await repo.load(AiProvider.groq), 'groq-bundled-2222');
        expect(await repo.load(AiProvider.cloudflare), 'cf-bundled-3333');
        expect(await repo.loadAccountId(), 'cf-acc-4444');

        final cfCreds = await repo.loadCredentials(AiProvider.cloudflare);
        expect(cfCreds.bundledOnly, isTrue);
        expect(cfCreds.canRemove, isFalse);
        expect(cfCreds.isConfigured(AiProvider.cloudflare), isTrue);

        // Manual override replaces the bundled key and can be removed.
        await repo.save('groq-manual-9999', provider: AiProvider.groq);
        expect(await repo.load(AiProvider.groq), 'groq-manual-9999');
        final overridden = await repo.loadCredentials(AiProvider.groq);
        expect(overridden.bundledOnly, isFalse);
        expect(overridden.canRemove, isTrue);

        // Clearing the stored override reverts cleanly to the bundled key.
        await repo.clear(AiProvider.groq);
        expect(await repo.load(AiProvider.groq), 'groq-bundled-2222');
        final reverted = await repo.loadCredentials(AiProvider.groq);
        expect(reverted.bundledOnly, isTrue);
        expect(reverted.canRemove, isFalse);

        // GeminiClient uses bundled keys when secure storage is empty.
        final api = ScriptedGeminiApi((_) => ScriptedGeminiApi.groqText('{}'));
        final client = GeminiClient(
          api,
          service,
          provider: () => AiProvider.groq,
        );
        final outcome = await client.generate(
          const GeminiRequest(prompt: 'hi', schema: {}),
          AiProvider.groq.orderedModels(null),
        );
        expect(outcome, isA<GeminiOk>());
        expect(api.calls.single.apiKey, 'groq-bundled-2222');
      },
    );
  });

  test('maskedKey shows only the last four characters', () {
    expect(maskedKey('AIza-test-key-1234'), '••••1234');
  });

  testWidgets('Settings > AI: add, mask, replace-check and remove the key', (
    tester,
  ) async {
    await openGemini(tester);
    expect(find.text('AI'), findsOneWidget);
    expect(find.byKey(const Key('aiProviderButton')), findsOneWidget);
    expect(find.byKey(const Key('aiModelButton')), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.byKey(const Key('apiKeyRemove')), findsNothing);

    await tester.tap(find.byKey(const Key('apiKeyRow')));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(CardDialog),
      matching: find.byType(TextField),
    );
    // A key with a space inside is refused and the dialog stays.
    await tester.enterText(field, 'bad key');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('That is not an API key'), findsOneWidget);
    expect(find.byType(CardDialog), findsOneWidget);

    await tester.enterText(field, ' AIza-test-key-1234 ');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byType(CardDialog), findsNothing);
    expect(find.text('••••1234'), findsOneWidget);
    expect(find.text('AIza-test-key-1234'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(
      await container.read(geminiKeyRepositoryProvider).load(AiProvider.groq),
      'AIza-test-key-1234',
    );

    await tester.ensureVisible(find.byKey(const Key('apiKeyRemove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apiKeyRemove')));
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    expect(find.byKey(const Key('apiKeyRemove')), findsNothing);
    expect(await container.read(geminiKeyRepositoryProvider).load(AiProvider.groq), isNull);
  });
}
