import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';

/// The user's own AI provider keys, kept in the platform's encrypted storage (Android
/// Keystore), one set per device.
class GeminiKeyService {
  GeminiKeyService([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;

  static const _accountIdKey = 'cloudflareAccountId';

  static String _keyFor(AiProvider provider) => switch (provider) {
    AiProvider.google => 'geminiApiKey',
    AiProvider.groq => 'groqApiKey',
    AiProvider.cloudflare => 'cloudflareApiKey',
  };

  Future<Result<String?>> read([AiProvider provider = AiProvider.google]) =>
      _readKey(_keyFor(provider));

  Future<Result<void>> write(
    String value, {
    AiProvider provider = AiProvider.google,
  }) => _writeKey(_keyFor(provider), value);

  Future<Result<void>> delete([AiProvider provider = AiProvider.google]) =>
      _deleteKey(_keyFor(provider));

  Future<Result<String?>> readAccountId() => _readKey(_accountIdKey);

  Future<Result<void>> writeAccountId(String value) =>
      _writeKey(_accountIdKey, value);

  Future<Result<void>> deleteAccountId() => _deleteKey(_accountIdKey);

  Future<Result<void>> deleteAll() async {
    Result<void> outcome = const Ok(null);
    for (final key in [
      for (final p in AiProvider.values) _keyFor(p),
      _accountIdKey,
    ]) {
      final result = await _deleteKey(key);
      if (outcome is Ok<void> && result is Failure<void>) {
        outcome = result;
      }
    }
    return outcome;
  }

  Future<Result<String?>> _readKey(String key) async {
    try {
      return Ok(await _storage.read(key: key));
    } catch (e) {
      return Failure(e);
    }
  }

  Future<Result<void>> _writeKey(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      return const Ok(null);
    } catch (e) {
      return Failure(e);
    }
  }

  Future<Result<void>> _deleteKey(String key) async {
    try {
      await _storage.delete(key: key);
      return const Ok(null);
    } catch (e) {
      return Failure(e);
    }
  }
}

final geminiKeyServiceProvider = Provider((ref) => GeminiKeyService());
