import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';
import '../../domain/models/gemini_outcome.dart';
import '../../presentation/view_models/settings/settings_view_model.dart';
import '../services/gemini_api.dart';
import '../services/gemini_key_service.dart';

/// One question for the model: a prompt, optional JPEGs (one item photo, or the parts of
/// one receipt) and the JSON shape of the answer.
class GeminiRequest {
  const GeminiRequest({
    required this.prompt,
    required this.schema,
    this.images = const [],
  });
  final String prompt;

  /// Gemini's schema (`type`, `properties`, ...) of the JSON the answer must have.
  final Map<String, Object?> schema;
  final List<Uint8List> images;
}

/// What the client knows about one model since the key or the list last changed.
class _Health {
  /// The first rung of the request ladder to try: the lowest one that worked, or the
  /// first one that did not fail with a 400 so far.
  int rung = 0;
  bool unavailable = false; // 404
  bool noImages = false; // 400 about the image
  DateTime? skipUntil;
  LimitScope? skipScope;
}

sealed class _Attempt {
  const _Attempt();
}

final class _Answer extends _Attempt {
  const _Answer(this.text);
  final String text;
}

final class _Limit extends _Attempt {
  const _Limit(this.scope, this.retryIn);
  final LimitScope scope;
  final Duration? retryIn;
}

/// Overload, a slow answer, an empty answer: try the next model.
final class _Transient extends _Attempt {
  const _Transient();
}

/// The model cannot serve this request at all (unknown, or no images).
final class _Dead extends _Attempt {
  const _Dead();
}

final class _Stop extends _Attempt {
  const _Stop(this.outcome);
  final GeminiOutcome outcome;
}

/// Asks the models of a list in order until one answers, and remembers which ones are
/// limited or broken so the next request does not wait for them again.
///
/// A model that fails or is limited hands over to the next one at once; a model that is
/// only slow does too after [hedgeAfter]: the next model is asked as well and the first
/// answer wins (the slow request is not cancelled, so its outcome still updates what is
/// known about that model). A free-tier model now and then takes 20 s; this caps that.
///
/// Limits cannot be read in advance (the API has no such call), so they are learned from
/// the answers: a 429 skips that model until the limit lifts (a minute limit: the given
/// delay; a daily limit: one hour, then it is tried again), overload (500/503/504, a
/// timeout) skips it for 20 s, a 404 or an image refusal marks it for good. The memory
/// is dropped when the key or the list changes.
class GeminiClient {
  GeminiClient(
    this._api,
    this._keys, {
    DateTime Function()? clock,
    this.hedgeAfter = const Duration(seconds: 4),
    AiProvider Function()? provider,
  }) : _now = clock ?? DateTime.now,
       _provider = provider ?? (() => AiProvider.google);

  final GeminiApi _api;
  final GeminiKeyService _keys;
  final DateTime Function() _now;
  final AiProvider Function() _provider;

  /// How long a model may stay silent before the next one is asked too.
  final Duration hedgeAfter;

  static const overloadSkip = Duration(seconds: 20);
  static const dailySkip = Duration(hours: 1);
  static const unknownLimitSkip = Duration(seconds: 60);

  static final _fencePattern = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$');

  final _health = <String, _Health>{};
  AiProvider? _lastProvider;
  String? _lastKey;
  String? _lastAccountId;
  List<String>? _lastModels;

  /// Opens the connection to the active provider ahead of the first call.
  Future<void> warmUp() => _api.warmUp(provider: _provider());

  /// Forgets every limit and every mark.
  void reset() {
    _health.clear();
    _lastProvider = null;
    _lastKey = null;
    _lastAccountId = null;
    _lastModels = null;
  }

  /// Converts a Gemini schema (`OBJECT`, `nullable: true`, `propertyOrdering`) into a
  /// standard JSON Schema object for OpenAI-compatible prompts.
  @visibleForTesting
  static Map<String, Object?> toStandardJsonSchema(
    Map<String, Object?> schema,
  ) {
    final result = <String, Object?>{};
    final nullable = schema['nullable'] == true;
    for (final entry in schema.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key == 'nullable' || key == 'propertyOrdering') continue;
      if (key == 'type' && value is String) {
        final lower = value.toLowerCase();
        result['type'] = nullable ? [lower, 'null'] : lower;
      } else if (key == 'properties' && value is Map) {
        result['properties'] = {
          for (final prop in value.entries)
            if (prop.key is String)
              prop.key as String: prop.value is Map<String, Object?>
                  ? toStandardJsonSchema(prop.value! as Map<String, Object?>)
                  : prop.value is Map
                  ? toStandardJsonSchema(
                      Map<String, Object?>.from(prop.value! as Map),
                    )
                  : prop.value,
        };
      } else if (key == 'items' && value is Map) {
        result['items'] = value is Map<String, Object?>
            ? toStandardJsonSchema(value)
            : toStandardJsonSchema(Map<String, Object?>.from(value));
      } else if (value is List) {
        result[key] = _convertSchemaList(value);
      } else if (value is Map) {
        result[key] = value is Map<String, Object?>
            ? toStandardJsonSchema(value)
            : toStandardJsonSchema(Map<String, Object?>.from(value));
      } else {
        result[key] = value;
      }
    }
    return result;
  }

  static List<Object?> _convertSchemaList(List<Object?> items) => [
    for (final item in items)
      if (item is Map<String, Object?>)
        toStandardJsonSchema(item)
      else if (item is Map)
        toStandardJsonSchema(Map<String, Object?>.from(item))
      else if (item is List)
        _convertSchemaList(item)
      else
        item,
  ];

  /// Extracts a retry duration from Groq's "... try again in 9.54s." messages
  /// (also `1m2.5s`, `2m`, `250ms`), clamped to `0..3600` seconds.
  @visibleForTesting
  static Duration? parseGroqRetryDelay(String body) {
    final idx = body.toLowerCase().indexOf('try again in ');
    if (idx < 0) return null;
    final rest = body.substring(idx + 'try again in '.length).trimLeft();
    if (rest.isEmpty) return null;
    final rawToken = rest.split(RegExp(r'\s+')).first;
    final token = rawToken.replaceAll(RegExp(r'''[.,'"]+$'''), '');
    if (token.isEmpty) return null;

    double? seconds;
    if (token.endsWith('ms')) {
      final v = double.tryParse(token.substring(0, token.length - 2));
      if (v != null) seconds = v / 1000.0;
    } else if (token.endsWith('m') && !token.contains('s')) {
      final m = double.tryParse(token.substring(0, token.length - 1));
      if (m != null) seconds = m * 60.0;
    } else if (token.endsWith('s')) {
      final withoutS = token.substring(0, token.length - 1);
      final mIndex = withoutS.indexOf('m');
      if (mIndex >= 0) {
        final m = double.tryParse(withoutS.substring(0, mIndex));
        final sPart = withoutS.substring(mIndex + 1);
        final s = sPart.isEmpty ? 0.0 : double.tryParse(sPart);
        if (m != null && s != null) seconds = m * 60.0 + s;
      } else {
        seconds = double.tryParse(withoutS);
      }
    }
    if (seconds == null || seconds.isNaN || seconds.isInfinite) return null;
    final clamped = seconds.clamp(0.0, 3600.0);
    return Duration(milliseconds: (clamped * 1000).round());
  }

  Future<GeminiOutcome> generate(
    GeminiRequest request,
    List<String> models,
  ) async {
    final provider = _provider();
    final stored = await _keys.read(provider);
    final key = switch (stored) {
      Ok(:final value) => value,
      Failure() => null,
    };
    if (key == null || key.isEmpty) return const GeminiNoKey();

    String? accountId;
    if (provider.requiresAccountId) {
      final storedAccount = await _keys.readAccountId();
      accountId = switch (storedAccount) {
        Ok(:final value) => value,
        Failure() => null,
      };
      if (accountId == null || accountId.isEmpty) return const GeminiNoKey();
    }

    final ids = [
      for (final m in models)
        if (m.trim().isNotEmpty)
          provider == AiProvider.google
              ? m.trim().replaceFirst('models/', '')
              : m.trim(),
    ];
    if (ids.isEmpty) return const GeminiFailed();
    if (provider != _lastProvider ||
        key != _lastKey ||
        accountId != _lastAccountId ||
        !_sameList(ids, _lastModels)) {
      _health.clear();
      _lastProvider = provider;
      _lastKey = key;
      _lastAccountId = accountId;
      _lastModels = ids;
    }

    final hasImage = request.images.isNotEmpty;
    final start = _now();
    var live = 0;
    final limits = <(String, LimitScope, Duration?)>[];
    final queue = <String>[];
    for (final model in ids) {
      final health = _health.putIfAbsent(model, _Health.new);
      if (health.unavailable || (hasImage && health.noImages)) continue;
      live++;
      final until = health.skipUntil;
      if (until != null && until.isAfter(start)) {
        // Skipped without a request. Only a limit is reported to the user.
        if (health.skipScope != null) {
          limits.add((model, health.skipScope!, until.difference(start)));
        }
        continue;
      }
      queue.add(model);
    }

    final done = Completer<GeminiOutcome>();
    var inFlight = 0;
    Timer? hedge;

    void launch() {
      if (done.isCompleted || queue.isEmpty) return;
      final model = queue.removeAt(0);
      final health = _health.putIfAbsent(model, _Health.new);
      inFlight++;
      hedge?.cancel();
      hedge = queue.isEmpty ? null : Timer(hedgeAfter, launch);
      _ask(provider, key, accountId, model, health, request)
          .catchError((Object _) => const _Transient() as _Attempt)
          .then((attempt) {
            inFlight--;
            final now = _now();
            switch (attempt) {
              case _Answer(:final text):
                health.skipUntil = null;
                health.skipScope = null;
                if (!done.isCompleted) done.complete(GeminiOk(text, model));
              case _Stop(:final outcome):
                if (!done.isCompleted) done.complete(outcome);
              case _Limit(:final scope, :final retryIn):
                health.skipScope = scope;
                final wait = scope == LimitScope.day
                    ? dailySkip
                    : retryIn ?? unknownLimitSkip;
                health.skipUntil = now.add(wait > dailySkip ? dailySkip : wait);
                limits.add((model, scope, retryIn));
              case _Transient():
                health.skipScope = null;
                health.skipUntil = now.add(overloadSkip);
              case _Dead():
                live--;
            }
            if (done.isCompleted) return;
            // Nobody is asking any more: the next model starts at once.
            if (inFlight == 0 && queue.isNotEmpty) launch();
            if (inFlight == 0 && queue.isEmpty && !done.isCompleted) {
              done.complete(_failure(live, limits));
            }
          });
    }

    if (queue.isEmpty) return _failure(live, limits);
    launch();
    final outcome = await done.future;
    hedge?.cancel();
    return outcome;
  }

  /// Nothing answered. A limit is told to the user only when it is the reason: every
  /// usable model is limited.
  GeminiOutcome _failure(
    int live,
    List<(String, LimitScope, Duration?)> limits,
  ) {
    if (live > 0 && limits.length == live) {
      if (live == 1) {
        final (model, scope, retryIn) = limits.single;
        return GeminiLimited(model, scope, retryIn);
      }
      final waits = [
        for (final l in limits)
          if (l.$3 != null) l.$3!,
      ];
      waits.sort();
      return GeminiAllLimited(waits.isEmpty ? null : waits.first);
    }
    return const GeminiFailed();
  }

  Future<_Attempt> _ask(
    AiProvider provider,
    String key,
    String? accountId,
    String model,
    _Health health,
    GeminiRequest request,
  ) => switch (provider) {
    AiProvider.google => _askGoogle(key, model, health, request),
    AiProvider.groq => _askGroq(key, model, health, request),
    AiProvider.cloudflare => _askCloudflare(
      key,
      accountId!,
      model,
      health,
      request,
    ),
  };

  /// Google Gemini wire: schema + minimal thinking, then schema only, then JSON asked for
  /// in the prompt. A 400 that is not about the key or the image moves to the next rung;
  /// the rung that works is remembered.
  Future<_Attempt> _askGoogle(
    String key,
    String model,
    _Health health,
    GeminiRequest request,
  ) async {
    for (var rung = health.rung; rung < 3; rung++) {
      final result = await _api.generate(
        apiKey: key,
        model: model,
        body: _googleBody(request, rung),
        provider: AiProvider.google,
        timeout: AiProvider.google.timeout,
      );
      final GeminiReply reply;
      switch (result) {
        case Failure(error: GeminiNetworkError.offline):
          return const _Stop(GeminiOffline());
        case Failure():
          return const _Transient();
        case Ok(:final value):
          reply = value;
      }
      final status = reply.status;
      if (status == 200) {
        final text = _googleAnswerText(reply.json);
        if (text == null) return const _Transient();
        health.rung = rung;
        return _Answer(text);
      }
      final message = _errorMessage(reply.json);
      if (status == 429) return _googleLimit(reply.json);
      if (status == 401 || status == 403) return const _Stop(GeminiBadKey());
      if (status == 404) {
        health.unavailable = true;
        return const _Dead();
      }
      if (status == 400) {
        final text = message.toLowerCase();
        if (text.contains('api key')) return const _Stop(GeminiBadKey());
        // "Thinking level ... not supported", a schema the model does not take: next rung.
        final aboutRequestShape =
            text.contains('thinking') ||
            text.contains('schema') ||
            text.contains('mime');
        if (!aboutRequestShape &&
            request.images.isNotEmpty &&
            (text.contains('image') || text.contains('media'))) {
          health.noImages = true;
          return const _Dead();
        }
        health.rung = rung + 1;
        continue;
      }
      // 500, 502, 503, 504, 408 and anything unexpected.
      return const _Transient();
    }
    return const _Transient();
  }

  /// Groq OpenAI-compatible wire: `response_format: json_object`, then without it if
  /// rejected.
  Future<_Attempt> _askGroq(
    String key,
    String model,
    _Health health,
    GeminiRequest request,
  ) async {
    final messages = _openAiMessages(request);
    for (var rung = health.rung.clamp(0, 1); rung < 2; rung++) {
      final body = <String, Object?>{
        'model': model,
        'temperature': 0.4,
        if (model.startsWith('qwen/qwen3')) 'reasoning_effort': 'none',
        if (rung == 0) 'response_format': {'type': 'json_object'},
        'messages': messages,
      };
      final result = await _api.generate(
        apiKey: key,
        model: model,
        body: body,
        provider: AiProvider.groq,
        timeout: AiProvider.groq.timeout,
      );
      final GeminiReply reply;
      switch (result) {
        case Failure(error: GeminiNetworkError.offline):
          return const _Stop(GeminiOffline());
        case Failure():
          return const _Transient();
        case Ok(:final value):
          reply = value;
      }
      final status = reply.status;
      if (status == 200) {
        final text = _choicesText(reply.json);
        if (text == null) return const _Transient();
        health.rung = rung;
        return _Answer(text);
      }
      final message = _errorMessage(reply.json);
      if (status == 429) {
        final remaining = reply.headers['x-ratelimit-remaining-requests']
            ?.trim();
        if (remaining == '0' || message.toLowerCase().contains('per day')) {
          return const _Limit(LimitScope.day, null);
        }
        final retryIn =
            _parseRetryAfter(reply.headers) ??
            parseGroqRetryDelay(message) ??
            const Duration(seconds: 1);
        return _Limit(LimitScope.minute, retryIn);
      }
      if (status == 401 || status == 403) return const _Stop(GeminiBadKey());
      if (status == 404) {
        health.unavailable = true;
        return const _Dead();
      }
      if (status == 400) {
        final lower = message.toLowerCase();
        if (lower.contains('api key')) return const _Stop(GeminiBadKey());
        final aboutFormat =
            lower.contains('response_format') ||
            lower.contains('json') ||
            lower.contains('schema');
        final isImageOrSize =
            lower.contains('image') ||
            lower.contains('media') ||
            lower.contains('size') ||
            lower.contains('payload') ||
            lower.contains('too large');
        if (!aboutFormat && request.images.isNotEmpty && isImageOrSize) {
          return const _Transient();
        }
        if (rung == 0) {
          health.rung = 1;
          continue;
        }
        return const _Transient();
      }
      return const _Transient();
    }
    return const _Transient();
  }

  /// Cloudflare Workers AI wire: single request with `enable_thinking: false` and
  /// `max_tokens: 4096`.
  Future<_Attempt> _askCloudflare(
    String key,
    String accountId,
    String model,
    _Health health,
    GeminiRequest request,
  ) async {
    final body = <String, Object?>{
      'messages': _openAiMessages(request),
      'max_tokens': 4096,
      'chat_template_kwargs': {'enable_thinking': false},
    };
    final result = await _api.generate(
      apiKey: key,
      model: model,
      body: body,
      provider: AiProvider.cloudflare,
      accountId: accountId,
      timeout: AiProvider.cloudflare.timeout,
    );
    final GeminiReply reply;
    switch (result) {
      case Failure(error: GeminiNetworkError.offline):
        return const _Stop(GeminiOffline());
      case Failure():
        return const _Transient();
      case Ok(:final value):
        reply = value;
    }
    final json = reply.json;
    if (reply.status == 200 && json?['success'] != false) {
      final text = _cloudflareAnswerText(json);
      if (text == null) return const _Transient();
      return _Answer(text);
    }

    final errors = json?['errors'];
    final first = errors is List && errors.isNotEmpty && errors.first is Map
        ? errors.first as Map
        : null;
    final code = first?['code'];
    final message = first?['message'] is String
        ? first!['message'] as String
        : '';
    final low = message.toLowerCase();

    if (reply.status == 429 || code == 4006) {
      if (code == 4006 ||
          low.contains('daily') ||
          low.contains('neurons') ||
          low.contains('free allocation')) {
        return const _Limit(LimitScope.day, null);
      }
      final retryIn =
          _parseRetryAfter(reply.headers) ?? const Duration(seconds: 20);
      return _Limit(LimitScope.minute, retryIn);
    }
    if (reply.status == 401 || reply.status == 403) {
      return const _Stop(GeminiBadKey());
    }
    if (reply.status == 404 || code == 5007 || low.contains('no such model')) {
      health.unavailable = true;
      return const _Dead();
    }
    return const _Transient();
  }

  Map<String, Object?> _googleBody(GeminiRequest request, int rung) {
    final prompt = rung < 2
        ? request.prompt
        : '${request.prompt}\n\nAnswer with JSON only, no other text, '
              'in this shape: ${jsonEncode(request.schema)}';
    return {
      'contents': [
        {
          'parts': [
            {'text': prompt},
            for (final image in request.images)
              {
                'inlineData': {
                  'mimeType': 'image/jpeg',
                  'data': base64Encode(image),
                },
              },
          ],
        },
      ],
      if (rung < 2)
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseSchema': request.schema,
          if (rung == 0) 'thinkingConfig': {'thinkingLevel': 'minimal'},
        },
    };
  }

  List<Map<String, Object?>> _openAiMessages(GeminiRequest request) {
    final schemaJson = jsonEncode(toStandardJsonSchema(request.schema));
    final prompt =
        '${request.prompt}\n\nAnswer with valid JSON only, no other text, '
        'matching this JSON schema: $schemaJson';
    final Object content = request.images.isEmpty
        ? prompt
        : [
            {'type': 'text', 'text': prompt},
            for (final image in request.images)
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/jpeg;base64,${base64Encode(image)}',
                },
              },
          ];
    return [
      {'role': 'user', 'content': content},
    ];
  }

  static String? _cleanText(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final match = _fencePattern.firstMatch(trimmed);
    final inner = (match?.group(1) ?? trimmed).trim();
    return inner.isEmpty ? null : inner;
  }

  static String? _contentText(Object? content) {
    if (content is String) return _cleanText(content);
    if (content is List) {
      final buffer = StringBuffer();
      for (final block in content) {
        if (block is Map && block['text'] is String) {
          buffer.write(block['text'] as String);
        }
      }
      return _cleanText(buffer.toString());
    }
    return null;
  }

  static String? _choicesText(Object? container) {
    if (container is! Map) return null;
    final choices = container['choices'];
    if (choices is! List || choices.isEmpty) return null;
    for (final choice in choices) {
      if (choice is! Map) continue;
      final message = choice['message'];
      if (message is! Map) continue;
      final text = _contentText(message['content']);
      if (text != null) return text;
    }
    return null;
  }

  /// The last non-thought text part, without a markdown fence around it.
  String? _googleAnswerText(Map<String, Object?>? json) {
    final candidates = json?['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final content = (candidates.first as Map?)?['content'];
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) return null;
    String? text;
    for (final part in parts) {
      if (part is Map && part['thought'] != true && part['text'] is String) {
        text = part['text'] as String;
      }
    }
    return _cleanText(text);
  }

  String? _cloudflareAnswerText(Map<String, Object?>? json) {
    if (json == null) return null;
    final result = json['result'];
    return _choicesText(result) ??
        _choicesText(json) ??
        (result is Map
            ? _contentText(result['response']) ??
                  _contentText(result['generated_text'])
            : null) ??
        _contentText(json['response']);
  }

  String _errorMessage(Map<String, Object?>? json) {
    final error = json?['error'];
    final message = error is Map ? error['message'] : null;
    return message is String ? message : '';
  }

  static Duration? _parseRetryAfter(Map<String, String> headers) {
    final raw = headers['retry-after']?.trim();
    if (raw == null || raw.isEmpty) return null;
    final seconds = double.tryParse(raw);
    if (seconds == null || seconds.isNaN || seconds.isInfinite) return null;
    final clamped = seconds.clamp(0.0, 3600.0);
    return Duration(milliseconds: (clamped * 1000).round());
  }

  /// Minute or day, by the quota id Google names; the delay is the one it asks for.
  _Limit _googleLimit(Map<String, Object?>? json) {
    final error = json?['error'];
    final details = error is Map ? error['details'] : null;
    String quotaId = '';
    Duration? retryIn;
    if (details is List) {
      for (final d in details) {
        if (d is! Map) continue;
        final type = '${d['@type']}';
        if (type.endsWith('QuotaFailure')) {
          final violations = d['violations'];
          if (violations is List && violations.isNotEmpty) {
            final first = violations.first;
            if (first is Map) quotaId = '${first['quotaId']}';
          }
        } else if (type.endsWith('RetryInfo')) {
          retryIn = _parseDelay('${d['retryDelay']}');
        }
      }
    }
    final scope = quotaId.contains('PerDay')
        ? LimitScope.day
        : quotaId.contains('PerMinute')
        ? LimitScope.minute
        : LimitScope.unknown;
    return _Limit(scope, retryIn);
  }

  /// "16s", "12.5s": seconds as Google writes a duration; null when unreadable.
  Duration? _parseDelay(String text) {
    final match = RegExp(r'^(\d+(?:\.\d+)?)s$').firstMatch(text);
    if (match == null) return null;
    return Duration(
      milliseconds: (double.parse(match.group(1)!) * 1000).ceil(),
    );
  }

  bool _sameList(List<String> a, List<String>? b) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final geminiClientProvider = Provider(
  (ref) => GeminiClient(
    ref.watch(geminiApiProvider),
    ref.watch(geminiKeyServiceProvider),
    provider: () => ref.read(settingsProvider).aiProvider,
  ),
);
