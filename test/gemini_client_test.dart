import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/gemini_client.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:flutter_test/flutter_test.dart';

const _minuteQuota = 'GenerateRequestsPerMinutePerProjectPerModel-FreeTier';
const _dayQuota = 'GenerateRequestsPerDayPerProjectPerModel-FreeTier';
const _a = 'model-a';
const _b = 'model-b';

final _request = GeminiRequest(
  prompt: 'Name the item',
  schema: const {'type': 'OBJECT'},
  images: [
    Uint8List.fromList([1, 2, 3]),
  ],
);

/// A client over a script; [script] answers by model.
class Rig {
  Rig(
    this.script, {
    Duration hedgeAfter = const Duration(seconds: 4),
    AiProvider provider = AiProvider.google,
  }) : activeProvider = provider {
    api = ScriptedGeminiApi((call) => script(call));
    client = GeminiClient(
      api,
      keys,
      clock: () => now,
      hedgeAfter: hedgeAfter,
      provider: () => activeProvider,
    );
  }

  final Result<GeminiReply> Function(GeminiCall call) script;
  late final ScriptedGeminiApi api;
  late final GeminiClient client;
  final keys = GeminiKeyService();
  AiProvider activeProvider;
  var now = DateTime(2026, 11, 10, 12);

  Future<GeminiOutcome> ask(List<String> models, [GeminiRequest? request]) =>
      client.generate(request ?? _request, models);

  List<String> get asked => [for (final c in api.calls) c.model];
  void wait(Duration d) => now = now.add(d);
}

Future<Rig> rig(
  Result<GeminiReply> Function(GeminiCall call) script, {
  Duration hedgeAfter = const Duration(seconds: 4),
  AiProvider provider = AiProvider.google,
  String? accountId,
}) async {
  final r = Rig(script, hedgeAfter: hedgeAfter, provider: provider);
  await r.keys.write('key-1', provider: provider);
  if (accountId != null) await r.keys.writeAccountId(accountId);
  return r;
}

Result<GeminiReply> _ok(GeminiCall call) =>
    ScriptedGeminiApi.text('{"names":["Milk"]}');

void main() {
  test('no key: nothing is sent', () async {
    final r = Rig(_ok);
    expect(await r.ask([_a]), isA<GeminiNoKey>());
    expect(r.api.calls, isEmpty);
  });

  test('an empty list or blank ids: failed, nothing is sent', () async {
    final r = await rig(_ok);
    expect(await r.ask([]), isA<GeminiFailed>());
    expect(await r.ask([' ', '']), isA<GeminiFailed>());
    expect(r.api.calls, isEmpty);
  });

  test(
    'the first model answers; the request carries key, schema, image',
    () async {
      final r = await rig(_ok);
      final out = await r.ask(['models/$_a', _b]);
      expect(out, isA<GeminiOk>());
      expect((out as GeminiOk).text, '{"names":["Milk"]}');
      expect(out.model, _a);
      expect(r.asked, [_a]);
      final call = r.api.calls.single;
      expect(call.apiKey, 'key-1');
      expect(call.config!['responseSchema'], {'type': 'OBJECT'});
      expect(call.config!['thinkingConfig'], {'thinkingLevel': 'minimal'});
      final parts =
          ((call.body['contents'] as List).single as Map)['parts'] as List;
      expect((parts[0] as Map)['text'], 'Name the item');
      expect((parts[1] as Map)['inlineData'], {
        'mimeType': 'image/jpeg',
        'data': 'AQID',
      });
    },
  );

  test(
    'thought parts and a markdown fence are not part of the answer',
    () async {
      final r = await rig(
        (_) => Ok(
          GeminiReply(200, {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'thinking...', 'thought': true},
                    {'text': '```json\n{"names":["Tea"]}\n```'},
                  ],
                },
              },
            ],
          }),
        ),
      );
      expect(((await r.ask([_a])) as GeminiOk).text, '{"names":["Tea"]}');
    },
  );

  group('overload', () {
    test('a 503 moves on and the model rests 20 s', () async {
      final r = await rig(
        (c) => c.model == _a
            ? ScriptedGeminiApi.error(503, 'high demand')
            : _ok(c),
      );
      expect(((await r.ask([_a, _b])) as GeminiOk).model, _b);
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b]);
      r.wait(const Duration(seconds: 21));
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b, _a, _b]);
    });

    test('a broken connection and an empty answer count as overload', () async {
      final r = await rig(
        (c) => switch (c.model) {
          _a => ScriptedGeminiApi.broken,
          _b => ScriptedGeminiApi.text('  '),
          _ => _ok(c),
        },
      );
      expect(((await r.ask([_a, _b, 'model-c'])) as GeminiOk).model, 'model-c');
    });

    test('overload everywhere is a failure, not a limit', () async {
      final r = await rig((_) => ScriptedGeminiApi.error(503, 'high demand'));
      expect(await r.ask([_a, _b]), isA<GeminiFailed>());
    });
  });

  group('limits', () {
    test('a minute limit skips the model for the delay Google gives', () async {
      final r = await rig(
        (c) => c.model == _a
            ? ScriptedGeminiApi.error(
                429,
                'quota',
                quotaId: _minuteQuota,
                retryDelay: '16s',
              )
            : _ok(c),
      );
      expect(((await r.ask([_a, _b])) as GeminiOk).model, _b);
      r.wait(const Duration(seconds: 10));
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b]);
      r.wait(const Duration(seconds: 7));
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b, _a, _b]);
    });

    test(
      'a daily limit skips the model for an hour, then it is probed',
      () async {
        final r = await rig(
          (c) => c.model == _a
              ? ScriptedGeminiApi.error(
                  429,
                  'quota',
                  quotaId: _dayQuota,
                  retryDelay: '43985s',
                )
              : _ok(c),
        );
        await r.ask([_a, _b]);
        r.wait(const Duration(minutes: 59));
        await r.ask([_a, _b]);
        expect(r.asked, [_a, _b, _b]);
        r.wait(const Duration(minutes: 2));
        await r.ask([_a, _b]);
        expect(r.asked, [_a, _b, _b, _a, _b]);
      },
    );

    test('an unknown quota with no delay rests 60 s', () async {
      final r = await rig(
        (c) => c.model == _a ? ScriptedGeminiApi.error(429, 'quota') : _ok(c),
      );
      await r.ask([_a, _b]);
      r.wait(const Duration(seconds: 59));
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b]);
      r.wait(const Duration(seconds: 2));
      await r.ask([_a, _b]);
      expect(r.asked.where((m) => m == _a).length, 2);
    });

    test(
      'the only model limited: Limited with model, scope and wait',
      () async {
        final r = await rig(
          (_) => ScriptedGeminiApi.error(
            429,
            'quota',
            quotaId: _minuteQuota,
            retryDelay: '16s',
          ),
        );
        var out = await r.ask([_a]) as GeminiLimited;
        expect(out.model, _a);
        expect(out.scope, LimitScope.minute);
        expect(out.retryIn, const Duration(seconds: 16));
        // Asked again while it rests: no request, the wait shrinks.
        r.wait(const Duration(seconds: 6));
        out = await r.ask([_a]) as GeminiLimited;
        expect(r.asked, [_a]);
        expect(out.retryIn, const Duration(seconds: 10));
      },
    );

    test('every model limited: AllLimited with the shortest wait', () async {
      final r = await rig(
        (c) => ScriptedGeminiApi.error(
          429,
          'quota',
          quotaId: _minuteQuota,
          retryDelay: c.model == _a ? '40s' : '15s',
        ),
      );
      final out = await r.ask([_a, _b]) as GeminiAllLimited;
      expect(out.retryIn, const Duration(seconds: 15));
    });

    test('one limited and one overloaded is a failure', () async {
      final r = await rig(
        (c) => c.model == _a
            ? ScriptedGeminiApi.error(429, 'quota', quotaId: _dayQuota)
            : ScriptedGeminiApi.error(503, 'high demand'),
      );
      expect(await r.ask([_a, _b]), isA<GeminiFailed>());
    });

    test(
      'a dead model does not count: the one that is left is Limited',
      () async {
        final r = await rig(
          (c) => c.model == _a
              ? ScriptedGeminiApi.error(404, 'no longer available')
              : ScriptedGeminiApi.error(429, 'quota', quotaId: _dayQuota),
        );
        final out = await r.ask([_a, _b]);
        expect(out, isA<GeminiLimited>());
        expect((out as GeminiLimited).scope, LimitScope.day);
      },
    );
  });

  group('models that cannot serve', () {
    test('a 404 marks the model for good', () async {
      final r = await rig(
        (c) => c.model == _a
            ? ScriptedGeminiApi.error(404, 'no longer available')
            : _ok(c),
      );
      await r.ask([_a, _b]);
      r.wait(const Duration(days: 2));
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b]);
    });

    test('only unknown models: failed', () async {
      final r = await rig((_) => ScriptedGeminiApi.error(404, 'gone'));
      expect(await r.ask([_a, _b]), isA<GeminiFailed>());
    });

    test('a 400 about the image marks the model as text-only', () async {
      final r = await rig(
        (c) => c.model == _a
            ? ScriptedGeminiApi.error(400, 'Unable to process input image.')
            : _ok(c),
      );
      await r.ask([_a, _b]);
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _b]);
      // A request without an image still goes to it.
      await r.ask([_a], const GeminiRequest(prompt: 'p', schema: {}));
      expect(r.asked.last, _a);
    });
  });

  group('the key and the network stop everything', () {
    test('a 400 about the API key', () async {
      final r = await rig(
        (_) => ScriptedGeminiApi.error(400, 'API key not valid. Please pass.'),
      );
      expect(await r.ask([_a, _b]), isA<GeminiBadKey>());
      expect(r.asked, [_a]);
    });

    test('a 403', () async {
      final r = await rig((_) => ScriptedGeminiApi.error(403, 'denied'));
      expect(await r.ask([_a, _b]), isA<GeminiBadKey>());
      expect(r.asked, [_a]);
    });

    test('no network', () async {
      final r = await rig((_) => ScriptedGeminiApi.offline);
      expect(await r.ask([_a, _b]), isA<GeminiOffline>());
      expect(r.asked, [_a]);
    });
  });

  group('the request ladder', () {
    test('a refused thinking level drops it and is remembered', () async {
      final r = await rig(
        (c) => c.config!.containsKey('thinkingConfig')
            ? ScriptedGeminiApi.error(
                400,
                'Thinking level MINIMAL is not supported for this model.',
              )
            : _ok(c),
      );
      expect(await r.ask([_a]), isA<GeminiOk>());
      expect(r.api.calls.length, 2);
      expect(r.api.calls.last.config!['responseSchema'], isNotNull);
      await r.ask([_a]);
      // The second question starts on the rung that worked.
      expect(r.api.calls.length, 3);
      expect(r.api.calls.last.config!.containsKey('thinkingConfig'), isFalse);
    });

    test('no schema support: JSON is asked for in the prompt', () async {
      final r = await rig(
        (c) => c.config != null
            ? ScriptedGeminiApi.error(400, 'response_schema is not supported')
            : ScriptedGeminiApi.text('{"names":["Rice"]}'),
      );
      expect(((await r.ask([_a])) as GeminiOk).text, '{"names":["Rice"]}');
      expect(r.api.calls.length, 3);
      final last = r.api.calls.last;
      expect(last.config, isNull);
      final parts =
          ((last.body['contents'] as List).single as Map)['parts'] as List;
      expect((parts.first as Map)['text'], contains('JSON only'));
      expect((parts.first as Map)['text'], contains('OBJECT'));
    });

    test('a 400 on every rung is overload-like: next model', () async {
      final r = await rig(
        (c) => c.model == _a ? ScriptedGeminiApi.error(400, 'odd') : _ok(c),
      );
      expect(((await r.ask([_a, _b])) as GeminiOk).model, _b);
      expect(r.asked, [_a, _a, _a, _b]);
    });
  });

  group('what the client forgets', () {
    Future<Rig> limitedA() => rig(
      (c) => c.model == _a
          ? ScriptedGeminiApi.error(429, 'quota', quotaId: _dayQuota)
          : _ok(c),
    );

    test('a new key', () async {
      final r = await limitedA();
      await r.ask([_a, _b]);
      await r.keys.write('key-2');
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _a, _b]);
    });

    test('a changed list', () async {
      final r = await limitedA();
      await r.ask([_a, _b]);
      await r.ask([_b, _a]);
      expect(r.asked, [_a, _b, _b]);
      await r.ask([_a, _b, 'model-c']);
      expect(r.asked.where((m) => m == _a).length, 2);
    });

    test('reset', () async {
      final r = await limitedA();
      await r.ask([_a, _b]);
      r.client.reset();
      await r.ask([_a, _b]);
      expect(r.asked, [_a, _b, _a, _b]);
    });
  });

  group('a slow model does not hold the others back', () {
    const hedge = Duration(milliseconds: 40);
    Future<void> pause(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    test('a fast first model is the only one asked', () async {
      final r = await rig(_ok, hedgeAfter: hedge);
      expect(((await r.ask([_a, _b])) as GeminiOk).model, _a);
      await pause(120); // longer than the hedge delay
      expect(r.asked, [_a]);
    });

    test('a silent model: the next is asked too and answers first', () async {
      final slow = Completer<void>();
      final r = await rig(_ok, hedgeAfter: hedge);
      r.api.gates[_a] = slow.future;
      final watch = Stopwatch()..start();
      final out = await r.ask([_a, _b]) as GeminiOk;
      expect(out.model, _b);
      expect(watch.elapsedMilliseconds, lessThan(1000));
      expect(r.asked, [_a, _b]);
      slow.complete(); // the late answer of the first one changes nothing
      await pause(20);
      expect(r.asked, [_a, _b]);
    });

    test(
      'the first model answering before the delay ends the matter',
      () async {
        final r = await rig(_ok, hedgeAfter: const Duration(seconds: 5));
        final slow = Completer<void>();
        r.api.gates[_a] = slow.future;
        final future = r.ask([_a, _b]);
        await pause(20);
        slow.complete();
        expect(((await future) as GeminiOk).model, _a);
        expect(r.asked, [_a]);
      },
    );

    test('two silent models: the third answers', () async {
      final slowA = Completer<void>();
      final slowB = Completer<void>();
      final r = await rig(_ok, hedgeAfter: hedge);
      r.api.gates[_a] = slowA.future;
      r.api.gates[_b] = slowB.future;
      final out = await r.ask([_a, _b, 'model-c']) as GeminiOk;
      expect(out.model, 'model-c');
      expect(r.asked, [_a, _b, 'model-c']);
      slowA.complete();
      slowB.complete();
    });

    test(
      'a failing model hands over at once, without waiting for the delay',
      () async {
        final r = await rig(
          (c) => c.model == _a
              ? ScriptedGeminiApi.error(503, 'high demand')
              : _ok(c),
          hedgeAfter: const Duration(seconds: 30),
        );
        final watch = Stopwatch()..start();
        expect(((await r.ask([_a, _b])) as GeminiOk).model, _b);
        expect(watch.elapsedMilliseconds, lessThan(1000));
      },
    );

    test(
      'the slow model answering after the others failed still wins',
      () async {
        final slow = Completer<void>();
        final r = await rig(
          (c) => c.model == _a
              ? ScriptedGeminiApi.text('{"names":["Late"]}')
              : ScriptedGeminiApi.error(503, 'high demand'),
          hedgeAfter: hedge,
        );
        r.api.gates[_a] = slow.future;
        final future = r.ask([_a, _b]);
        await pause(120); // B was asked and failed meanwhile
        expect(r.asked, [_a, _b]);
        slow.complete();
        final out = await future as GeminiOk;
        expect(out.model, _a);
        expect(out.text, contains('Late'));
      },
    );

    test(
      'a limit that arrives late is remembered for the next question',
      () async {
        final slow = Completer<void>();
        final r = await rig(
          (c) => c.model == _a
              ? ScriptedGeminiApi.error(429, 'quota', quotaId: _dayQuota)
              : _ok(c),
          hedgeAfter: hedge,
        );
        r.api.gates[_a] = slow.future;
        expect(((await r.ask([_a, _b])) as GeminiOk).model, _b);
        slow.complete();
        await pause(30);
        r.api.gates.clear();
        await r.ask([_a, _b]);
        expect(r.asked, [_a, _b, _b]); // A is resting now, B is asked alone
      },
    );

    test(
      'everything silent or failing ends in one answer for the user',
      () async {
        final slow = Completer<void>();
        final r = await rig(
          (_) => ScriptedGeminiApi.error(503, 'high demand'),
          hedgeAfter: hedge,
        );
        r.api.gates[_a] = slow.future;
        final future = r.ask([_a, _b]);
        await pause(120);
        slow.complete();
        expect(await future, isA<GeminiFailed>());
      },
    );
  });

  group('toStandardJsonSchema', () {
    test('lowercases types, converts nullable, strips propertyOrdering', () {
      const geminiSchema = <String, Object?>{
        'type': 'OBJECT',
        'properties': {
          'store': {'type': 'STRING', 'nullable': true},
          'count': {'type': 'INTEGER', 'nullable': false},
          'amount': {'type': 'NUMBER'},
          'ok': {'type': 'BOOLEAN'},
          'lines': {
            'type': 'ARRAY',
            'items': {
              'type': 'OBJECT',
              'propertyOrdering': ['raw', 'price'],
              'properties': {
                'raw': {'type': 'STRING'},
                'price': {'type': 'STRING', 'nullable': true},
              },
              'required': ['raw'],
            },
          },
        },
        'required': ['lines'],
      };

      expect(GeminiClient.toStandardJsonSchema(geminiSchema), {
        'type': 'object',
        'properties': {
          'store': {
            'type': ['string', 'null'],
          },
          'count': {'type': 'integer'},
          'amount': {'type': 'number'},
          'ok': {'type': 'boolean'},
          'lines': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'raw': {'type': 'string'},
                'price': {
                  'type': ['string', 'null'],
                },
              },
              'required': ['raw'],
            },
          },
        },
        'required': ['lines'],
      });
    });
  });

  group('parseGroqRetryDelay', () {
    test('parses seconds, minutes+seconds, minutes, ms, and invalid', () {
      expect(
        GeminiClient.parseGroqRetryDelay('Please try again in 9.54s. Need'),
        const Duration(milliseconds: 9540),
      );
      expect(
        GeminiClient.parseGroqRetryDelay('try again in 1m2.5s.'),
        const Duration(milliseconds: 62500),
      );
      expect(
        GeminiClient.parseGroqRetryDelay('try again in 2m.'),
        const Duration(seconds: 120),
      );
      expect(
        GeminiClient.parseGroqRetryDelay('try again in 250ms'),
        const Duration(milliseconds: 250),
      );
      expect(GeminiClient.parseGroqRetryDelay('no delay here'), isNull);
      expect(GeminiClient.parseGroqRetryDelay('try again in soon.'), isNull);
    });
  });

  group('Groq wire', () {
    const qwen = 'qwen/qwen3.8-27b';

    test('builds body with temperature, reasoning_effort, response_format, and image_url', () async {
      final r = await rig(
        (_) => ScriptedGeminiApi.groqText('{"names":["Milk"]}'),
        provider: AiProvider.groq,
      );
      final out = await r.ask([qwen]);
      expect((out as GeminiOk).text, '{"names":["Milk"]}');
      final call = r.api.calls.single;
      expect(call.provider, AiProvider.groq);
      expect(call.body['model'], qwen);
      expect(call.body['temperature'], 0.4);
      expect(call.body['reasoning_effort'], 'none');
      expect(call.body['response_format'], {'type': 'json_object'});

      final messages = call.body['messages'] as List;
      final content = (messages.single as Map)['content'] as List;
      final textPart = (content[0] as Map)['text'] as String;
      expect(textPart, contains('JSON'));
      expect(textPart, contains('"type":"object"'));
      expect(content[1], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,AQID'},
      });

      // Text-only request uses plain string content and omits reasoning_effort for non-qwen3.
      await r.ask([
        'llama-3.3-70b',
      ], const GeminiRequest(prompt: 'Hi', schema: {'type': 'OBJECT'}));
      final textCall = r.api.calls.last;
      expect(textCall.body.containsKey('reasoning_effort'), isFalse);
      expect(
        ((textCall.body['messages'] as List).single as Map)['content'],
        isA<String>(),
      );
    });

    test('falls back from rung 0 to rung 1 when response_format fails and remembers it', () async {
      final r = await rig(
        (c) => c.body.containsKey('response_format')
            ? ScriptedGeminiApi.raw(400, {
                'error': {
                  'message': 'response_format json_object not supported',
                },
              })
            : ScriptedGeminiApi.groqText('{"names":["Bread"]}'),
        provider: AiProvider.groq,
      );
      expect(((await r.ask([qwen])) as GeminiOk).text, '{"names":["Bread"]}');
      expect(r.api.calls.length, 2);
      expect(r.api.calls[0].body.containsKey('response_format'), isTrue);
      expect(r.api.calls[1].body.containsKey('response_format'), isFalse);

      await r.ask([qwen]);
      expect(r.api.calls.length, 3);
      expect(r.api.calls[2].body.containsKey('response_format'), isFalse);
    });

    test('image/size 400 returns transient without retrying rung 1 or locking noImages', () async {
      final r = await rig(
        (c) => c.model == qwen
            ? ScriptedGeminiApi.raw(400, {
                'error': {'message': 'Image payload too large'},
              })
            : ScriptedGeminiApi.groqText('{"names":["Ok"]}'),
        provider: AiProvider.groq,
      );
      expect(await r.ask([qwen]), isA<GeminiFailed>());
      expect(r.api.calls.length, 1);

      // Model is not permanently marked noImages; after overloadSkip it is asked again with images.
      r.wait(GeminiClient.overloadSkip + const Duration(seconds: 1));
      expect(await r.ask([qwen]), isA<GeminiFailed>());
      expect(r.api.calls.length, 2);
    });

    test('parses string, content block list, and markdown fences', () async {
      var step = 0;
      final r = await rig((_) {
        step++;
        if (step == 1) {
          return ScriptedGeminiApi.groqText('```json\n{"names":["Tea"]}\n```');
        }
        return ScriptedGeminiApi.raw(200, {
          'choices': [
            {
              'message': {
                'content': [
                  {'type': 'text', 'text': '```json\n'},
                  {'type': 'text', 'text': '{"names":["Juice"]}'},
                  {'type': 'text', 'text': '\n```'},
                ],
              },
            },
          ],
        });
      }, provider: AiProvider.groq);
      expect(((await r.ask([qwen])) as GeminiOk).text, '{"names":["Tea"]}');
      expect(((await r.ask([qwen])) as GeminiOk).text, '{"names":["Juice"]}');
    });

    test('maps Groq 401, 403, 404, 413, 5xx, and 429 limits', () async {
      for (final status in [401, 403]) {
        final r = await rig(
          (_) => ScriptedGeminiApi.raw(status, {
            'error': {'message': 'bad key'},
          }),
          provider: AiProvider.groq,
        );
        expect(await r.ask([qwen]), isA<GeminiBadKey>());
      }

      // 404 marks unavailable.
      final r404 = await rig(
        (_) => ScriptedGeminiApi.raw(404, {
          'error': {'message': 'model_not_found'},
        }),
        provider: AiProvider.groq,
      );
      expect(await r404.ask([qwen]), isA<GeminiFailed>());
      r404.wait(const Duration(days: 1));
      expect(await r404.ask([qwen]), isA<GeminiFailed>());
      expect(r404.api.calls.length, 1);

      // 413 and 503 are transient (not bad key, not limited).
      for (final status in [413, 503]) {
        final r = await rig(
          (_) => ScriptedGeminiApi.raw(status, null),
          provider: AiProvider.groq,
        );
        expect(await r.ask([qwen]), isA<GeminiFailed>());
      }

      // 429 minute via retry-after header.
      final rHeader = await rig(
        (_) => ScriptedGeminiApi.raw(
          429,
          {
            'error': {'message': 'Try again in 20s'},
          },
          headers: {'retry-after': '7.5'},
        ),
        provider: AiProvider.groq,
      );
      final limHeader = await rHeader.ask([qwen]) as GeminiLimited;
      expect(limHeader.scope, LimitScope.minute);
      expect(limHeader.retryIn, const Duration(milliseconds: 7500));

      // 429 minute via message formats (ms, XmYs, Xs).
      for (final (msg, expected) in [
        ('Please try again in 250ms', const Duration(milliseconds: 250)),
        ('Please try again in 1m2.5s.', const Duration(milliseconds: 62500)),
        ('Please try again in 9.54s.', const Duration(milliseconds: 9540)),
      ]) {
        final rMsg = await rig(
          (_) => ScriptedGeminiApi.raw(429, {
            'error': {'message': msg},
          }),
          provider: AiProvider.groq,
        );
        final lim = await rMsg.ask([qwen]) as GeminiLimited;
        expect(lim.scope, LimitScope.minute);
        expect(lim.retryIn, expected);
      }

      // 429 day via "per day" message.
      final rPerDay = await rig(
        (_) => ScriptedGeminiApi.raw(429, {
          'error': {'message': 'Limit reached per day (RPD)'},
        }),
        provider: AiProvider.groq,
      );
      expect(
        (await rPerDay.ask([qwen]) as GeminiLimited).scope,
        LimitScope.day,
      );

      // 429 day via x-ratelimit-remaining-requests: 0.
      final rRemZero = await rig(
        (_) => ScriptedGeminiApi.raw(
          429,
          {
            'error': {'message': 'Rate limit'},
          },
          headers: {'x-ratelimit-remaining-requests': '0'},
        ),
        provider: AiProvider.groq,
      );
      expect(
        (await rRemZero.ask([qwen]) as GeminiLimited).scope,
        LimitScope.day,
      );
    });
  });

  group('Cloudflare wire', () {
    const cfModel = '@cf/google/gemma-4-26b-a4b-it';

    test(
      'missing account ID returns GeminiNoKey without calling API',
      () async {
        final r = await rig(
          (_) => ScriptedGeminiApi.cloudflareText('{"names":["Milk"]}'),
          provider: AiProvider.cloudflare,
        );
        expect(await r.ask([cfModel]), isA<GeminiNoKey>());
        expect(r.api.calls, isEmpty);
      },
    );

    test('builds body with max_tokens, chat_template_kwargs, schema, and image_url', () async {
      final r = await rig(
        (_) => ScriptedGeminiApi.cloudflareText('{"names":["Eggs"]}'),
        provider: AiProvider.cloudflare,
        accountId: 'acc-1',
      );
      final out = await r.ask([cfModel]) as GeminiOk;
      expect(out.text, '{"names":["Eggs"]}');
      final call = r.api.calls.single;
      expect(call.provider, AiProvider.cloudflare);
      expect(call.accountId, 'acc-1');
      expect(call.body['max_tokens'], 4096);
      expect(call.body['chat_template_kwargs'], {'enable_thinking': false});
      final content =
          ((call.body['messages'] as List).single as Map)['content'] as List;
      expect((content[0] as Map)['text'], contains('"type":"object"'));
      expect(content[1], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,AQID'},
      });
    });

    test('extracts all Cloudflare response shapes and strips fences', () async {
      final shapes = <Map<String, Object?>>[
        {
          'success': true,
          'result': {
            'choices': [
              {
                'message': {'content': '```json\n{"a":1}\n```'},
              },
            ],
          },
        },
        {
          'choices': [
            {
              'message': {
                'content': [
                  {'type': 'text', 'text': '{"a":2}'},
                ],
              },
            },
          ],
        },
        {
          'success': true,
          'result': {'response': '{"a":3}'},
        },
        {
          'success': true,
          'result': {'generated_text': '{"a":4}'},
        },
        {'response': '{"a":5}'},
      ];
      for (var i = 0; i < shapes.length; i++) {
        final r = await rig(
          (_) => ScriptedGeminiApi.raw(200, shapes[i]),
          provider: AiProvider.cloudflare,
          accountId: 'acc-1',
        );
        final out = await r.ask([cfModel]) as GeminiOk;
        expect(jsonDecode(out.text), {'a': i + 1});
      }
    });

    test(
      'maps success == false and HTTP errors (401/403/404/5007/429/4006)',
      () async {
        for (final status in [401, 403]) {
          final r = await rig(
            (_) => ScriptedGeminiApi.raw(status, {
              'success': false,
              'errors': [
                {'code': 10000, 'message': 'Authentication error'},
              ],
            }),
            provider: AiProvider.cloudflare,
            accountId: 'acc-1',
          );
          expect(await r.ask([cfModel]), isA<GeminiBadKey>());
        }

        // 404 or code 5007 marks model unavailable.
        final r5007 = await rig(
          (_) => ScriptedGeminiApi.raw(200, {
            'success': false,
            'errors': [
              {'code': 5007, 'message': 'No such model'},
            ],
          }),
          provider: AiProvider.cloudflare,
          accountId: 'acc-1',
        );
        expect(await r5007.ask([cfModel]), isA<GeminiFailed>());
        r5007.wait(const Duration(days: 1));
        expect(await r5007.ask([cfModel]), isA<GeminiFailed>());
        expect(r5007.api.calls.length, 1);

        // 429 / code 4006 daily neurons limit.
        final r4006 = await rig(
          (_) => ScriptedGeminiApi.raw(200, {
            'success': false,
            'errors': [
              {
                'code': 4006,
                'message': 'Daily free allocation of neurons exceeded',
              },
            ],
          }),
          provider: AiProvider.cloudflare,
          accountId: 'acc-1',
        );
        final limDay = await r4006.ask([cfModel]) as GeminiLimited;
        expect(limDay.scope, LimitScope.day);

        // 429 minute with Retry-After vs 20s default.
        final rMinHeader = await rig(
          (_) => ScriptedGeminiApi.raw(
            429,
            {
              'errors': [
                {'message': 'Rate limit exceeded'},
              ],
            },
            headers: {'retry-after': '15'},
          ),
          provider: AiProvider.cloudflare,
          accountId: 'acc-1',
        );
        final limMin = await rMinHeader.ask([cfModel]) as GeminiLimited;
        expect(limMin.scope, LimitScope.minute);
        expect(limMin.retryIn, const Duration(seconds: 15));

        final rMinDefault = await rig(
          (_) => ScriptedGeminiApi.raw(429, {
            'errors': [
              {'message': 'Too many requests'},
            ],
          }),
          provider: AiProvider.cloudflare,
          accountId: 'acc-1',
        );
        final limDefault = await rMinDefault.ask([cfModel]) as GeminiLimited;
        expect(limDefault.scope, LimitScope.minute);
        expect(limDefault.retryIn, const Duration(seconds: 20));
      },
    );
  });

  group('provider health reset and warmUp', () {
    test('health resets when provider or accountId changes, warmUp targets active provider', () async {
      final r = await rig(
        (c) => c.provider == AiProvider.cloudflare
            ? ScriptedGeminiApi.raw(404, {
                'errors': [
                  {'code': 5007},
                ],
              })
            : ScriptedGeminiApi.groqText('{"names":["Ok"]}'),
        provider: AiProvider.cloudflare,
        accountId: 'acc-1',
      );
      await r.keys.write('groq-key', provider: AiProvider.groq);
      await r.keys.write('cf-key', provider: AiProvider.cloudflare);

      await r.client.warmUp();
      expect(r.api.warmUpProviders, [AiProvider.cloudflare]);

      // Model fails with 404 on acc-1.
      expect(await r.ask(['shared-model']), isA<GeminiFailed>());
      expect(r.api.calls.length, 1);

      // Same provider + same accountId: cached as unavailable.
      expect(await r.ask(['shared-model']), isA<GeminiFailed>());
      expect(r.api.calls.length, 1);

      // Account ID changes -> health resets.
      await r.keys.writeAccountId('acc-2');
      expect(await r.ask(['shared-model']), isA<GeminiFailed>());
      expect(r.api.calls.length, 2);

      // Provider changes -> health resets and warmUp targets new provider.
      r.activeProvider = AiProvider.groq;
      await r.client.warmUp();
      expect(r.api.warmUpProviders, [AiProvider.cloudflare, AiProvider.groq]);
      expect(
        ((await r.ask(['shared-model'])) as GeminiOk).text,
        '{"names":["Ok"]}',
      );
      expect(r.api.calls.length, 3);
    });
  });
}
