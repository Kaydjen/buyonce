import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/data/services/gemini_api.dart';

/// One request the fake saw.
class GeminiCall {
  const GeminiCall(
    this.apiKey,
    this.model,
    this.body, {
    this.provider = AiProvider.google,
    this.accountId,
  });
  final String apiKey;
  final String model;
  final Map<String, Object?> body;
  final AiProvider provider;
  final String? accountId;

  Map<String, Object?>? get config =>
      body['generationConfig'] as Map<String, Object?>?;
}

/// A Gemini API that answers from a script: tests and debug runs without a key or a
/// network. [respond] gets every call and returns the reply (or a network failure).
class ScriptedGeminiApi implements GeminiApi {
  ScriptedGeminiApi(this.respond);

  final Result<GeminiReply> Function(GeminiCall call) respond;
  final calls = <GeminiCall>[];

  /// When set, `generate` waits for it before answering (to see the waiting state).
  Future<void>? gate;

  /// The same for one model: its answers wait for its gate (a slow model).
  final gates = <String, Future<void>>{};
  int warmUps = 0;
  final warmUpProviders = <AiProvider>[];

  @override
  Future<void> warmUp({AiProvider provider = AiProvider.google}) async {
    warmUps++;
    warmUpProviders.add(provider);
  }

  @override
  Future<Result<GeminiReply>> generate({
    required String apiKey,
    required String model,
    required Map<String, Object?> body,
    AiProvider provider = AiProvider.google,
    String? accountId,
    Duration? timeout,
  }) async {
    final call = GeminiCall(
      apiKey,
      model,
      body,
      provider: provider,
      accountId: accountId,
    );
    calls.add(call);
    if (gate != null) await gate;
    final slow = gates[model];
    if (slow != null) await slow;
    return respond(call);
  }

  /// Seen like a request to the Whisper model, the recording in its body.
  @override
  Future<Result<GeminiReply>> transcribe({
    required String apiKey,
    required AiProvider provider,
    required Uint8List audio,
    required String fileName,
    required String mimeType,
    String? accountId,
    Duration? timeout,
  }) => generate(
    apiKey: apiKey,
    model: provider.transcriptionModel,
    body: {'audio': audio, 'fileName': fileName, 'mimeType': mimeType},
    provider: provider,
    accountId: accountId,
    timeout: timeout,
  );

  /// A 200 answer of Whisper, on Groq or (with [cloudflare]) on Cloudflare.
  static Result<GeminiReply> transcript(
    String text, {
    bool cloudflare = false,
  }) => Ok(
    GeminiReply(
      200,
      cloudflare
          ? {
              'success': true,
              'result': {'text': text},
            }
          : {'text': text},
    ),
  );

  /// A 200 answer with [text] as the model's reply.
  static Result<GeminiReply> text(String text) => Ok(
    GeminiReply(200, {
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    }),
  );

  /// A 200 answer in OpenAI / Groq chat-completions shape.
  static Result<GeminiReply> groqText(
    String text, {
    Map<String, String> headers = const {},
  }) => Ok(
    GeminiReply(200, {
      'choices': [
        {
          'message': {'content': text},
        },
      ],
    }, headers: headers),
  );

  /// A 200 answer in Cloudflare Workers AI shape (OpenAI-wrapped or native `response`).
  static Result<GeminiReply> cloudflareText(
    String text, {
    bool wrapped = true,
    Map<String, String> headers = const {},
  }) => Ok(
    GeminiReply(
      200,
      wrapped
          ? {
              'success': true,
              'result': {
                'choices': [
                  {
                    'message': {'content': text},
                  },
                ],
              },
            }
          : {
              'result': {'response': text},
            },
      headers: headers,
    ),
  );

  /// An arbitrary HTTP reply with optional headers.
  static Result<GeminiReply> raw(
    int status,
    Map<String, Object?>? json, {
    Map<String, String> headers = const {},
  }) => Ok(GeminiReply(status, json, headers: headers));

  /// An error answer in Google's shape. [quotaId] and [retryDelay] ("16s") are added the
  /// way a 429 carries them.
  static Result<GeminiReply> error(
    int status,
    String message, {
    String? quotaId,
    String? retryDelay,
  }) => Ok(
    GeminiReply(status, {
      'error': {
        'code': status,
        'message': message,
        'details': [
          if (quotaId != null)
            {
              '@type': 'type.googleapis.com/google.rpc.QuotaFailure',
              'violations': [
                {'quotaId': quotaId},
              ],
            },
          if (retryDelay != null)
            {
              '@type': 'type.googleapis.com/google.rpc.RetryInfo',
              'retryDelay': retryDelay,
            },
        ],
      },
    }),
  );

  static const offline = Failure<GeminiReply>(GeminiNetworkError.offline);
  static const broken = Failure<GeminiReply>(GeminiNetworkError.failed);
}
