import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/gemini_key_repository.dart';
import 'package:buyonce/data/repositories/settings_repository.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/settings_service.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/presentation/view_models/settings/gemini_key_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AiProvider', () {
    test('exposes expected policies per provider', () {
      expect(AiProvider.google.displayName, 'Google');
      expect(AiProvider.google.maxReceiptPhotos, 5);
      expect(AiProvider.google.timeout, const Duration(seconds: 10));
      expect(AiProvider.google.requiresAccountId, isFalse);
      expect(AiProvider.google.hasFallback, isTrue);
      expect(AiProvider.google.models.map((m) => m.id), [
        'gemini-3.5-flash-lite',
        'gemini-3.1-flash-lite',
        'gemini-3.8-flash',
      ]);

      expect(AiProvider.groq.displayName, 'Groq');
      expect(AiProvider.groq.maxReceiptPhotos, 1);
      expect(AiProvider.groq.timeout, const Duration(seconds: 60));
      expect(AiProvider.groq.requiresAccountId, isFalse);
      expect(AiProvider.groq.hasFallback, isFalse);
      expect(AiProvider.groq.models.single.id, 'qwen/qwen3.8-27b');
      expect(AiProvider.groq.models.single.label, 'qwen3.8-27b');

      expect(AiProvider.cloudflare.displayName, 'Cloudflare');
      expect(AiProvider.cloudflare.maxReceiptPhotos, 5);
      expect(AiProvider.cloudflare.timeout, const Duration(seconds: 60));
      expect(AiProvider.cloudflare.requiresAccountId, isTrue);
      expect(AiProvider.cloudflare.hasFallback, isFalse);
      expect(
        AiProvider.cloudflare.models.single.id,
        '@cf/google/gemma-4-26b-a4b-it',
      );
      expect(AiProvider.cloudflare.models.single.label, 'gemma-4-26b-a4b-it');
    });

    test('defaultModelId, modelInfo, validModelId and orderedModels work as specified', () {
      expect(AiProvider.google.defaultModelId, 'gemini-3.5-flash-lite');
      expect(
        AiProvider.google.modelInfo('gemini-3.8-flash').label,
        'gemini-3.8-flash',
      );
      expect(
        AiProvider.google.modelInfo('unknown').id,
        'gemini-3.5-flash-lite',
      );
      expect(AiProvider.google.modelInfo(null).id, 'gemini-3.5-flash-lite');

      expect(
        AiProvider.google.validModelId('gemini-3.1-flash-lite'),
        'gemini-3.1-flash-lite',
      );
      expect(
        AiProvider.google.validModelId('unknown'),
        'gemini-3.5-flash-lite',
      );
      expect(AiProvider.google.validModelId(null), 'gemini-3.5-flash-lite');

      expect(AiProvider.google.orderedModels('gemini-3.8-flash'), [
        'gemini-3.8-flash',
        'gemini-3.5-flash-lite',
        'gemini-3.1-flash-lite',
      ]);
      expect(AiProvider.google.orderedModels('unknown'), [
        'gemini-3.5-flash-lite',
        'gemini-3.1-flash-lite',
        'gemini-3.8-flash',
      ]);
      expect(AiProvider.groq.orderedModels(null), ['qwen/qwen3.8-27b']);
      expect(AiProvider.cloudflare.orderedModels('unknown'), [
        '@cf/google/gemma-4-26b-a4b-it',
      ]);
    });
  });

  group('AiCredentials', () {
    test('isConfigured and hasAny follow requiresAccountId', () {
      const empty = AiCredentials();
      expect(empty.hasAny, isFalse);
      expect(empty.isConfigured(AiProvider.google), isFalse);
      expect(empty.isConfigured(AiProvider.cloudflare), isFalse);

      const keyOnly = AiCredentials(apiKey: 'secret');
      expect(keyOnly.hasAny, isTrue);
      expect(keyOnly.isConfigured(AiProvider.google), isTrue);
      expect(keyOnly.isConfigured(AiProvider.groq), isTrue);
      expect(keyOnly.isConfigured(AiProvider.cloudflare), isFalse);

      const accountOnly = AiCredentials(accountId: 'acc-1');
      expect(accountOnly.hasAny, isTrue);
      expect(accountOnly.isConfigured(AiProvider.cloudflare), isFalse);

      const full = AiCredentials(apiKey: 'secret', accountId: 'acc-1');
      expect(full.isConfigured(AiProvider.cloudflare), isTrue);

      const emptyStrings = AiCredentials(apiKey: '', accountId: '');
      expect(emptyStrings.hasAny, isFalse);
      expect(emptyStrings.isConfigured(AiProvider.google), isFalse);
      expect(emptyStrings.isConfigured(AiProvider.cloudflare), isFalse);
    });

    test('supports value equality and hashCode', () {
      const a = AiCredentials(apiKey: 'k', accountId: 'id');
      const b = AiCredentials(apiKey: 'k', accountId: 'id');
      const c = AiCredentials(apiKey: 'k', accountId: 'other');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('AppSettings AI fields', () {
    test('selectedModel, activeModels, copyWith and equality', () {
      const defaults = AppSettings();
      expect(defaults.aiProvider, AiProvider.groq);
      expect(defaults.selectedModel(), 'qwen/qwen3.8-27b');
      expect(
        defaults.selectedModel(AiProvider.google),
        'gemini-3.5-flash-lite',
      );
      expect(defaults.activeModels(), ['qwen/qwen3.8-27b']);

      final updated = defaults.copyWith(
        aiProvider: AiProvider.google,
        aiModels: const {AiProvider.google: 'gemini-3.8-flash'},
      );
      expect(updated.selectedModel(), 'gemini-3.8-flash');
      expect(updated.activeModels(), [
        'gemini-3.8-flash',
        'gemini-3.5-flash-lite',
        'gemini-3.1-flash-lite',
      ]);
      expect(updated, isNot(defaults));

      final copy = updated.copyWith();
      expect(copy, updated);
      expect(copy.hashCode, updated.hashCode);

      final groq = updated.copyWith(aiProvider: AiProvider.groq);
      expect(groq.selectedModel(), 'qwen/qwen3.8-27b');
      expect(groq.activeModels(), ['qwen/qwen3.8-27b']);
      expect(groq, isNot(updated));
    });
  });

  group('SettingsRepository AI persistence', () {
    test(
      'persists aiProvider and valid aiModels and removes unset ones',
      () async {
        final repo = SettingsRepository(SettingsService());
        final initial = AppSettings(
          aiProvider: AiProvider.cloudflare,
          aiModels: const {
            AiProvider.google: 'gemini-3.1-flash-lite',
            AiProvider.cloudflare: '@cf/google/gemma-4-26b-a4b-it',
          },
        );
        expect(await repo.save(initial), isA<Ok<void>>());
        final loaded = (await repo.load() as Ok<AppSettings>).value;
        expect(loaded, initial);

        // Saving without the google override removes its stored model entry.
        final narrowed = initial.copyWith(
          aiProvider: AiProvider.groq,
          aiModels: const {},
        );
        expect(await repo.save(narrowed), isA<Ok<void>>());
        final reloaded = (await repo.load() as Ok<AppSettings>).value;
        expect(reloaded, narrowed);
        expect(reloaded.aiModels, isEmpty);
      },
    );

    test('falls back when stored aiProvider or model is unknown', () async {
      SharedPreferences.setMockInitialValues({
        'aiProvider': 'anthropic',
        'aiModel.google': 'nonexistent-model',
        'aiModel.groq': 'qwen/qwen3.8-27b',
      });
      final loaded =
          (await SettingsRepository(SettingsService()).load()
                  as Ok<AppSettings>)
              .value;
      expect(loaded.aiProvider, AiProvider.groq);
      expect(loaded.aiModels, const {AiProvider.groq: 'qwen/qwen3.8-27b'});
      expect(loaded.selectedModel(), 'qwen/qwen3.8-27b');
    });

    test('a saved Google reads as Groq, which is offered instead', () async {
      SharedPreferences.setMockInitialValues({'aiProvider': 'google'});
      final loaded =
          (await SettingsRepository(SettingsService()).load()
                  as Ok<AppSettings>)
              .value;
      expect(loaded.aiProvider, AiProvider.groq);
      expect(AiProvider.offered, [AiProvider.groq, AiProvider.cloudflare]);
    });
  });

  group('SettingsViewModel AI actions', () {
    test('setAiProvider and setAiModel update state and persist', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(settingsProvider);
      await pumpEventQueue();

      final vm = container.read(settingsProvider.notifier);
      await vm.setAiProvider(AiProvider.groq);
      expect(container.read(settingsProvider).aiProvider, AiProvider.groq);

      await vm.setAiModel(AiProvider.google, 'gemini-3.8-flash');
      await vm.setAiModel(AiProvider.cloudflare, 'invalid-model');
      final state = container.read(settingsProvider);
      expect(state.aiModels, const {
        AiProvider.google: 'gemini-3.8-flash',
        AiProvider.cloudflare: '@cf/google/gemma-4-26b-a4b-it',
      });

      final stored =
          (await SettingsRepository(SettingsService()).load()
                  as Ok<AppSettings>)
              .value;
      expect(stored, state);
    });
  });

  group('AiCredentialsViewModel', () {
    test(
      'loads, saves key/accountId preserving peer field, and clears',
      () async {
        final repo = GeminiKeyRepository(GeminiKeyService());
        await repo.save('  cf-key-123  ', provider: AiProvider.cloudflare);
        await repo.saveAccountId('  acc-456  ');

        final container = ProviderContainer();
        addTearDown(container.dispose);

        final initial = await container.read(
          aiCredentialsProvider(AiProvider.cloudflare).future,
        );
        expect(
          initial,
          const AiCredentials(apiKey: 'cf-key-123', accountId: 'acc-456'),
        );

        final notifier = container.read(
          aiCredentialsProvider(AiProvider.cloudflare).notifier,
        );

        final badKey = await notifier.saveKey('bad key');
        expect(badKey, isA<Failure<void>>());
        expect(
          container.read(aiCredentialsProvider(AiProvider.cloudflare)).value,
          const AiCredentials(apiKey: 'cf-key-123', accountId: 'acc-456'),
        );

        expect(await notifier.saveKey('  cf-key-999 '), isA<Ok<void>>());
        expect(
          container.read(aiCredentialsProvider(AiProvider.cloudflare)).value,
          const AiCredentials(apiKey: 'cf-key-999', accountId: 'acc-456'),
        );

        final badId = await notifier.saveAccountId('  ');
        expect(badId, isA<Failure<void>>());
        expect(
          container.read(aiCredentialsProvider(AiProvider.cloudflare)).value,
          const AiCredentials(apiKey: 'cf-key-999', accountId: 'acc-456'),
        );

        expect(await notifier.saveAccountId(' acc-789 '), isA<Ok<void>>());
        expect(
          container.read(aiCredentialsProvider(AiProvider.cloudflare)).value,
          const AiCredentials(apiKey: 'cf-key-999', accountId: 'acc-789'),
        );

        await notifier.clear();
        expect(
          container.read(aiCredentialsProvider(AiProvider.cloudflare)).value,
          const AiCredentials(),
        );
        expect(await repo.load(AiProvider.cloudflare), isNull);
        expect(await repo.loadAccountId(), isNull);
      },
    );
  });
}
