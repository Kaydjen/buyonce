import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/result.dart';
import '../../../data/repositories/gemini_key_repository.dart';
import '../../../domain/models/ai_provider.dart';

/// Credentials (API key and optional Account ID) for one [AiProvider].
class AiCredentialsViewModel extends AsyncNotifier<AiCredentials> {
  AiCredentialsViewModel(this.provider);
  final AiProvider provider;

  @override
  Future<AiCredentials> build() =>
      ref.watch(geminiKeyRepositoryProvider).loadCredentials(provider);

  Future<Result<void>> saveKey(String input) async {
    final current = state.value ?? await future;
    final result = await ref
        .read(geminiKeyRepositoryProvider)
        .save(input, provider: provider);
    return switch (result) {
      Ok(:final value) => () {
        state = AsyncData(
          AiCredentials(apiKey: value, accountId: current.accountId),
        );
        return const Ok<void>(null);
      }(),
      Failure(:final error) => Failure(error),
    };
  }

  Future<Result<void>> saveAccountId(String input) async {
    final current = state.value ?? await future;
    final result = await ref
        .read(geminiKeyRepositoryProvider)
        .saveAccountId(input);
    return switch (result) {
      Ok(:final value) => () {
        state = AsyncData(
          AiCredentials(apiKey: current.apiKey, accountId: value),
        );
        return const Ok<void>(null);
      }(),
      Failure(:final error) => Failure(error),
    };
  }

  Future<void> clear() async {
    final repo = ref.read(geminiKeyRepositoryProvider);
    final result = await repo.clear(provider);
    if (result is Ok<void>) {
      state = AsyncData(await repo.loadCredentials(provider));
    }
  }
}

final aiCredentialsProvider =
    AsyncNotifierProvider.family<
      AiCredentialsViewModel,
      AiCredentials,
      AiProvider
    >(AiCredentialsViewModel.new);

/// The key as the settings row shows it: only its last four characters.
String maskedKey(String key) =>
    '••••${key.length > 4 ? key.substring(key.length - 4) : key}';
