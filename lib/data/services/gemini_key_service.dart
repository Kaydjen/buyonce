import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';

/// Optional AI provider keys injected at build time via `--dart-define-from-file`.
/// Empty in public builds; used only as a fallback when no key is stored on device.
class BundledAiKeys {
  const BundledAiKeys({
    this.googleApiKey = '',
    this.groqApiKey = '',
    this.cloudflareApiKey = '',
    this.cloudflareAccountId = '',
  });

  const BundledAiKeys.fromEnvironment()
    : googleApiKey = const String.fromEnvironment('BUYONCE_GOOGLE_API_KEY'),
      groqApiKey = const String.fromEnvironment('BUYONCE_GROQ_API_KEY'),
      cloudflareApiKey = const String.fromEnvironment(
        'BUYONCE_CLOUDFLARE_API_KEY',
      ),
      cloudflareAccountId = const String.fromEnvironment(
        'BUYONCE_CLOUDFLARE_ACCOUNT_ID',
      );

  final String googleApiKey;
  final String groqApiKey;
  final String cloudflareApiKey;
  final String cloudflareAccountId;

  String? keyFor(AiProvider provider) {
    final raw = switch (provider) {
      AiProvider.google => googleApiKey,
      AiProvider.groq => groqApiKey,
      AiProvider.cloudflare => cloudflareApiKey,
    }.trim();
    return raw.isEmpty ? null : raw;
  }

  String? get accountId {
    final raw = cloudflareAccountId.trim();
    return raw.isEmpty ? null : raw;
  }
}

/// The user's own AI provider keys, kept in the platform's encrypted storage (Android
/// Keystore), one set per device, with optional build-time fallback keys.
class GeminiKeyService {
  GeminiKeyService([FlutterSecureStorage? storage, BundledAiKeys? bundled])
    : _storage = storage ?? const FlutterSecureStorage(),
      _bundled = bundled ?? const BundledAiKeys.fromEnvironment();
  final FlutterSecureStorage _storage;
  final BundledAiKeys _bundled;

  static const _accountIdKey = 'cloudflareAccountId';

  static String _keyFor(AiProvider provider) => switch (provider) {
    AiProvider.google => 'geminiApiKey',
    AiProvider.groq => 'groqApiKey',
    AiProvider.cloudflare => 'cloudflareApiKey',
  };

  Future<Result<String?>> read([
    AiProvider provider = AiProvider.google,
  ]) async {
    final stored = await _readKey(_keyFor(provider));
    return switch (stored) {
      Ok(:final value) when value == null || value.isEmpty => Ok(
        _bundled.keyFor(provider),
      ),
      _ => stored,
    };
  }

  Future<Result<void>> write(
    String value, {
    AiProvider provider = AiProvider.google,
  }) => _writeKey(_keyFor(provider), value);

  Future<Result<void>> delete([AiProvider provider = AiProvider.google]) =>
      _deleteKey(_keyFor(provider));

  Future<Result<String?>> readAccountId() async {
    final stored = await _readKey(_accountIdKey);
    return switch (stored) {
      Ok(:final value) when value == null || value.isEmpty => Ok(
        _bundled.accountId,
      ),
      _ => stored,
    };
  }

  Future<Result<void>> writeAccountId(String value) =>
      _writeKey(_accountIdKey, value);

  Future<Result<void>> deleteAccountId() => _deleteKey(_accountIdKey);

  /// True when any credential for [provider] is stored in device secure storage
  /// (ignoring build-time fallback values).
  Future<bool> hasStored(AiProvider provider) async {
    final storedKey = await _readKey(_keyFor(provider));
    if (storedKey case Ok(:final value)
        when value != null && value.isNotEmpty) {
      return true;
    }
    if (!provider.requiresAccountId) return false;
    final storedAccount = await _readKey(_accountIdKey);
    return switch (storedAccount) {
      Ok(:final value) when value != null && value.isNotEmpty => true,
      _ => false,
    };
  }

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
