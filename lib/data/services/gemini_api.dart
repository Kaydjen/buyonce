import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';

/// What an AI provider answered: the HTTP status, the JSON body (null when it was not
/// JSON), and lowercased response headers.
class GeminiReply {
  const GeminiReply(this.status, this.json, {this.headers = const {}});
  final int status;
  final Map<String, Object?>? json;
  final Map<String, String> headers;
}

/// Why no answer came at all.
enum GeminiNetworkError { offline, failed }

/// One call to an AI provider's generation endpoint. No decisions here: what a status
/// means is the client's business.
abstract interface class GeminiApi {
  /// [model] is the provider's model id (e.g. `gemini-3.5-flash-lite`,
  /// `qwen/qwen3.8-27b`, `@cf/google/gemma-4-26b-a4b-it`).
  Future<Result<GeminiReply>> generate({
    required String apiKey,
    required String model,
    required Map<String, Object?> body,
    AiProvider provider = AiProvider.google,
    String? accountId,
    Duration? timeout,
  });

  /// Speech to text with the Whisper model of [provider] (Groq or Cloudflare).
  Future<Result<GeminiReply>> transcribe({
    required String apiKey,
    required AiProvider provider,
    required Uint8List audio,
    required String fileName,
    required String mimeType,
    String? accountId,
    Duration? timeout,
  });

  /// Opens the connection ahead of the first call (while the camera is open), so the
  /// call does not pay for the TLS handshake. Never fails and never waits for long.
  Future<void> warmUp({AiProvider provider = AiProvider.google});
}

/// Internal: the connection broke (reset, closed); tried once more before it is reported.
class _BrokenConnection {
  const _BrokenConnection();
}

class HttpGeminiApi implements GeminiApi {
  HttpGeminiApi({
    this.timeout,
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.groqBaseUrl = 'https://api.groq.com/openai/v1',
    this.cloudflareBaseUrl = 'https://api.cloudflare.com/client/v4',
  });

  /// Optional override for all calls; when null each call uses [AiProvider.timeout].
  final Duration? timeout;
  final String baseUrl;
  final String groqBaseUrl;
  final String cloudflareBaseUrl;

  /// One client for all calls: its idle connections are kept, so a warmed-up connection
  /// is used by the next call (calls that overlap use one each).
  HttpClient? _client;

  HttpClient _open() => _client ??= HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 30);

  void close() {
    _client?.close(force: true);
    _client = null;
  }

  String _baseFor(AiProvider provider) => switch (provider) {
    AiProvider.google => baseUrl,
    AiProvider.groq => groqBaseUrl,
    AiProvider.cloudflare => cloudflareBaseUrl,
  };

  @override
  Future<void> warmUp({AiProvider provider = AiProvider.google}) async {
    try {
      final request = await _open().headUrl(Uri.parse(_baseFor(provider)));
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      await response.drain<void>();
    } catch (_) {
      // Only a head start: the real call connects by itself.
    }
  }

  @override
  Future<Result<GeminiReply>> generate({
    required String apiKey,
    required String model,
    required Map<String, Object?> body,
    AiProvider provider = AiProvider.google,
    String? accountId,
    Duration? timeout,
  }) {
    final effectiveTimeout = timeout ?? this.timeout ?? provider.timeout;
    final (uri, authHeader, authValue) = switch (provider) {
      AiProvider.google => (
        Uri.parse('$baseUrl/models/$model:generateContent'),
        'x-goog-api-key',
        apiKey,
      ),
      AiProvider.groq => (
        Uri.parse('$groqBaseUrl/chat/completions'),
        'authorization',
        'Bearer $apiKey',
      ),
      AiProvider.cloudflare => (
        Uri.parse('$cloudflareBaseUrl/accounts/$accountId/ai/run/$model'),
        'authorization',
        'Bearer $apiKey',
      ),
    };
    return _send(uri, authHeader, authValue, _json(body), effectiveTimeout);
  }

  @override
  Future<Result<GeminiReply>> transcribe({
    required String apiKey,
    required AiProvider provider,
    required Uint8List audio,
    required String fileName,
    required String mimeType,
    String? accountId,
    Duration? timeout,
  }) {
    final (uri, content) = switch (provider) {
      AiProvider.google => throw ArgumentError.value(provider, 'provider'),
      AiProvider.groq => (
        Uri.parse('$groqBaseUrl/audio/transcriptions'),
        _form(
          {'model': provider.transcriptionModel},
          audio,
          fileName,
          mimeType,
        ),
      ),
      AiProvider.cloudflare => (
        Uri.parse(
          '$cloudflareBaseUrl/accounts/$accountId/ai/run/'
          '${provider.transcriptionModel}',
        ),
        _json({'audio': base64Encode(audio)}),
      ),
    };
    return _send(
      uri,
      'authorization',
      'Bearer $apiKey',
      content,
      timeout ?? this.timeout ?? provider.timeout,
    );
  }

  static (ContentType, List<int>) _json(Map<String, Object?> body) =>
      (ContentType.json, utf8.encode(jsonEncode(body)));

  /// A `multipart/form-data` body with text [fields] and the file.
  static (ContentType, List<int>) _form(
    Map<String, String> fields,
    Uint8List file,
    String fileName,
    String mimeType,
  ) {
    final boundary = 'form-${DateTime.now().microsecondsSinceEpoch}';
    final bytes = BytesBuilder();
    void text(String value) => bytes.add(utf8.encode(value));
    for (final field in fields.entries) {
      text(
        '--$boundary\r\nContent-Disposition: form-data; name="${field.key}"'
        '\r\n\r\n${field.value}\r\n',
      );
    }
    text(
      '--$boundary\r\nContent-Disposition: form-data; name="file"; '
      'filename="$fileName"\r\nContent-Type: $mimeType\r\n\r\n',
    );
    bytes.add(file);
    text('\r\n--$boundary--\r\n');
    return (
      ContentType('multipart', 'form-data', parameters: {'boundary': boundary}),
      bytes.takeBytes(),
    );
  }

  /// A kept connection may have been closed by the server meanwhile: a broken
  /// connection is tried once more on a new one before it counts as "no network".
  Future<Result<GeminiReply>> _send(
    Uri uri,
    String authHeader,
    String authValue,
    (ContentType, List<int>) content,
    Duration timeout,
  ) async {
    var result = await _once(uri, authHeader, authValue, content, timeout);
    if (result case Failure(error: _BrokenConnection())) {
      close();
      result = await _once(uri, authHeader, authValue, content, timeout);
    }
    return switch (result) {
      Failure(error: _BrokenConnection()) => const Failure(
        GeminiNetworkError.offline,
      ),
      _ => result,
    };
  }

  Future<Result<GeminiReply>> _once(
    Uri uri,
    String authHeader,
    String authValue,
    (ContentType, List<int>) content,
    Duration timeout,
  ) async {
    HttpClientRequest? request;
    Future<Result<GeminiReply>> call() async {
      final opened = await _open().postUrl(uri);
      request = opened;
      opened.headers.set(authHeader, authValue);
      final (type, bytes) = content;
      opened.headers.contentType = type;
      opened.contentLength = bytes.length;
      opened.add(bytes);
      final response = await opened.close();
      final headers = <String, String>{};
      response.headers.forEach(
        (name, values) => headers[name.toLowerCase()] = values.join(', '),
      );
      final text = await response.transform(utf8.decoder).join();
      Map<String, Object?>? json;
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, Object?>) json = decoded;
      } catch (_) {}
      return Ok(GeminiReply(response.statusCode, json, headers: headers));
    }

    try {
      return await call().timeout(timeout);
    } on TimeoutException {
      request?.abort();
      return const Failure(GeminiNetworkError.failed);
    } on SocketException catch (e) {
      // No route or no DNS is "offline"; a connection that was reset is a broken one.
      return Failure(
        _isOffline(e) ? GeminiNetworkError.offline : const _BrokenConnection(),
      );
    } on HttpException {
      return const Failure(_BrokenConnection());
    } catch (_) {
      return const Failure(GeminiNetworkError.failed);
    }
  }

  static bool _isOffline(SocketException e) {
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return text.contains('host lookup') ||
        text.contains('unreachable') ||
        text.contains('refused') ||
        text.contains('no address associated');
  }
}

final geminiApiProvider = Provider<GeminiApi>((ref) {
  final api = HttpGeminiApi();
  ref.onDispose(api.close);
  return api;
});
