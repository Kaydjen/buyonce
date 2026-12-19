import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';
import '../services/gemini_key_service.dart';

enum GeminiKeyError { invalid }

class GeminiKeyRepository {
  GeminiKeyRepository(this._service);
  final GeminiKeyService _service;

  /// The stored key for [provider]; null when there is none or it cannot be read.
  Future<String?> load([AiProvider provider = AiProvider.google]) async =>
      _nonEmpty(await _service.read(provider));

  /// Saves the key without the spaces around it (a paste often brings them). A key
  /// with a space or a line break inside is not a key.
  Future<Result<String>> save(
    String input, {
    AiProvider provider = AiProvider.google,
  }) => _saveTrimmed(input, (v) => _service.write(v, provider: provider));

  Future<Result<void>> clear([AiProvider provider = AiProvider.google]) async {
    final keyResult = await _service.delete(provider);
    if (!provider.requiresAccountId) return keyResult;
    final idResult = await _service.deleteAccountId();
    if (keyResult is Failure<void>) return keyResult;
    return idResult;
  }

  /// The stored Cloudflare Account ID; null when absent or unreadable.
  Future<String?> loadAccountId() async =>
      _nonEmpty(await _service.readAccountId());

  Future<Result<String>> saveAccountId(String input) =>
      _saveTrimmed(input, _service.writeAccountId);

  Future<Result<void>> clearAccountId() => _service.deleteAccountId();

  Future<AiCredentials> loadCredentials(AiProvider provider) async {
    final apiKey = await load(provider);
    final accountId = provider.requiresAccountId ? await loadAccountId() : null;
    final stored = await _service.hasStored(provider);
    return AiCredentials(
      apiKey: apiKey,
      accountId: accountId,
      bundledOnly: (apiKey != null || accountId != null) && !stored,
    );
  }

  Future<Result<void>> clearAll() => _service.deleteAll();

  static String? _nonEmpty(Result<String?> result) => switch (result) {
    Ok(:final value) when value != null && value.isNotEmpty => value,
    _ => null,
  };

  Future<Result<String>> _saveTrimmed(
    String input,
    Future<Result<void>> Function(String value) writer,
  ) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) {
      return const Failure(GeminiKeyError.invalid);
    }
    return switch (await writer(trimmed)) {
      Ok() => Ok(trimmed),
      Failure(:final error) => Failure(error),
    };
  }
}

final geminiKeyRepositoryProvider = Provider(
  (ref) => GeminiKeyRepository(ref.watch(geminiKeyServiceProvider)),
);
