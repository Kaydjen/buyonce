import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/clip.dart';
import '../../core/utils/result.dart';
import '../../domain/models/ai_provider.dart';
import '../../domain/models/amount.dart';
import '../../domain/models/capture.dart';
import '../../domain/models/gemini_outcome.dart';
import '../../domain/models/money.dart';
import '../../domain/models/product_names.dart';
import '../../domain/models/receipt.dart';
import '../../domain/models/receipt_matching.dart';
import '../../presentation/view_models/settings/settings_view_model.dart';
import '../services/gemini_api.dart';
import '../services/gemini_key_service.dart';
import 'gemini_client.dart';

enum _Why { noKey, badKey, offline, limit, failed }

sealed class _Step<T> {
  const _Step();
}

final class _Done<T> extends _Step<T> {
  const _Done(this.value, this.provider);
  final T value;
  final AiProvider provider;
}

final class _Fail<T> extends _Step<T> {
  const _Fail(this.why, this.provider, {this.scope, this.retryIn});
  final _Why why;
  final AiProvider provider;
  final LimitScope? scope;
  final Duration? retryIn;

  _Fail<R> as<R>() => _Fail<R>(why, provider, scope: scope, retryIn: retryIn);
}

class _Credentials {
  const _Credentials(this.key, this.accountId);
  final String key;
  final String? accountId;
}

class _Limit {
  const _Limit(this.until, this.scope, this.credential);
  final DateTime until;
  final LimitScope scope;

  /// The key and account the limit was met with: another key has its own limits.
  final String credential;
}

/// One product line of an answer, before the app has decided how far to trust it.
class _Line {
  _Line({
    required this.names,
    required this.amount,
    this.printed,
    this.proposed,
    this.price,
    this.discount,
  });

  final String? printed;
  final List<String> names;

  /// The catalog product the model (or an equal name) points at.
  final String? proposed;
  Amount amount;
  Money? price;
  Money? discount;

  CaptureLine finish(String? match, CaptureTrust trust) => CaptureLine(
    printed: printed,
    names: List.unmodifiable(names),
    match: match,
    trust: match == null ? CaptureTrust.unknown : trust,
    amount: amount,
    price: price,
    discount: discount,
  );
}

class _Draft {
  const _Draft(this.kind, this.lines, {this.receipt, this.sumBroken = false});

  /// Null when the photo shows neither products nor a receipt.
  final CaptureKind? kind;
  final List<_Line> lines;
  final Receipt? receipt;

  /// The lines do not add up to the printed total.
  final bool sumBroken;
}

/// Turns a photo or a voice recording into products.
///
/// Every request goes to the chosen provider. When that is Groq and the request fails
/// (a limit, a cut or unusable answer, a refusal) it goes to Cloudflare, if that one is
/// configured; each request on its own. Limits are remembered per provider and model,
/// whatever provider is chosen meanwhile.
class CaptureRepository {
  CaptureRepository(
    this._api,
    this._keys, {
    AiProvider Function()? provider,
    DateTime Function()? clock,
  }) : _provider = provider ?? (() => AiProvider.groq),
       _now = clock ?? DateTime.now;

  final GeminiApi _api;
  final GeminiKeyService _keys;
  final AiProvider Function() _provider;
  final DateTime Function() _now;

  /// Most catalog names a prompt carries: a long catalog is cut, the answer does not
  /// need it all.
  static const maxKnownNames = 300;

  /// Most names the model gives for one product.
  static const maxNames = 3;

  /// The free Groq plan gives 1000 output tokens a minute.
  static const _groqPhotoTokens = 990;
  static const _groqVoiceTokens = 700;
  static const _groqMatchTokens = 400;
  static const _cloudflareTokens = 4096;

  /// The second opinion is only a bonus: it is not waited for long.
  static const secondOpinionTimeout = Duration(seconds: 10);
  static const _transcriptionTimeout = Duration(seconds: 30);

  static const _maxLines = 200;

  final _limits = <String, _Limit>{};

  AiProvider get _chosen => _provider().offeredOrDefault;

  /// Opens the connection while the camera or the microphone is starting.
  Future<void> warmUp() => _api.warmUp(provider: _chosen);

  /// [jpeg] is one photo of items or of a receipt. [catalog] are the product names, the
  /// ones that matter most first; [aliases] are pairs the user confirmed before (printed
  /// key -> catalog name); [language] is the English name of the app language;
  /// [fallbackCurrency] (ISO code) is used when a receipt shows none.
  Future<CaptureResult> readPhoto(
    Uint8List jpeg, {
    required List<String> catalog,
    required String language,
    required String fallbackCurrency,
    Map<String, String> aliases = const {},
  }) async {
    final known = catalog.take(maxKnownNames).toList();
    final content = [
      {'type': 'text', 'text': photoPrompt(language, known)},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(jpeg)}'},
      },
    ];
    final step = await _withFallback(
      (provider) => _chat<_Draft>(
        provider,
        [
          {'role': 'user', 'content': content},
        ],
        groqTokens: _groqPhotoTokens,
        parse: (text) => _parsePhoto(
          text,
          provider,
          catalog: known,
          fallbackCurrency: fallbackCurrency,
        ),
      ),
    );
    if (step case _Fail()) return _problem(step);
    final done = step as _Done<_Draft>;
    final draft = done.value;
    final kind = draft.kind;
    if (kind == null || (draft.lines.isEmpty && kind != CaptureKind.receipt)) {
      return const CaptureNothing();
    }
    final lines = kind == CaptureKind.receipt
        ? await _trustReceipt(draft, known, aliases, done.provider)
        : [
            for (final line in draft.lines)
              line.finish(line.proposed, CaptureTrust.known),
          ];
    return CaptureRead(
      Capture(kind: kind, lines: lines, receipt: draft.receipt),
    );
  }

  /// Reads a recording: first into text, then the text into products. With
  /// [transcript] (from a failed attempt) the first step is skipped and [audio] may be
  /// null.
  Future<CaptureResult> readVoice(
    Uint8List? audio, {
    required List<String> catalog,
    String fileName = 'voice.m4a',
    String mimeType = 'audio/mp4',
    String? transcript,
  }) async {
    var heard = transcript;
    if (heard == null) {
      if (audio == null || audio.isEmpty) return const CaptureNothing();
      final step = await _withFallback(
        (provider) => _transcribe(provider, audio, fileName, mimeType),
      );
      if (step case _Fail()) return _problem(step);
      heard = (step as _Done<String>).value;
    }
    heard = heard.trim();
    if (heard.isEmpty) return const CaptureNothing();

    final known = catalog.take(maxKnownNames).toList();
    List<Map<String, Object?>> messages(AiProvider provider) => [
      {
        'role': 'system',
        'content': provider == AiProvider.cloudflare
            ? '${voiceRules(known)}$_dictionaryForm'
            : voiceRules(known),
      },
      {
        'role': 'user',
        'content': 'Transcript (may have recognition errors): $heard',
      },
    ];
    final step = await _withFallback(
      (provider) => _chat<List<CaptureLine>>(
        provider,
        messages(provider),
        groqTokens: _groqVoiceTokens,
        // Copying out what was said: no room for variation.
        temperature: 0,
        parse: (text) => _parseVoice(text, known),
      ),
    );
    if (step case _Fail()) return _problem(step, transcript: heard);
    final lines = (step as _Done<List<CaptureLine>>).value;
    // Speech recognition makes up short phrases out of silence: no products in them
    // means nothing was said.
    if (lines.isEmpty) return const CaptureNothing();
    return CaptureRead(
      Capture(kind: CaptureKind.voice, lines: lines, transcript: heard),
    );
  }

  static String photoPrompt(String language, List<String> catalog) {
    final (milk, bananas, yogurt, pasta) = language == 'Ukrainian'
        ? ('Молоко', 'Банани', 'Натуральний йогурт', 'Макарони')
        : ('Milk', 'Bananas', 'Plain yogurt', 'Pasta');
    return 'The photo shows either one shop receipt or grocery / household items. '
        'Answer only JSON on one line, without spaces, like '
        '{"kind":"receipt","store":"Lidl","currency":"PLN","total":"12,34","lines":['
        '{"t":"Mleko 2% 1L","n":"Mleko","u":"$milk","m":4,"ml":1000,"s":"3,49"},'
        '{"t":"Banany kg","n":"Banany","u":"$bananas","g":1240,"s":"7,43"},'
        '{"t":"Jog nat 400g","n":"Jogurt naturalny","u":"$yogurt","g":400,"s":"2,79"},'
        '{"t":"Rabat","d":"1,20"},'
        '{"t":"Makaron 500g","n":"Makaron","u":"$pasta","c":2,"g":500,"s":"7,98"}]}. '
        'kind = receipt, items or none. Leave out every field that is unknown. Fields '
        'of a line: '
        't = the product text copied as printed, without quantity and price. '
        'n = always present for a product, capitalised, no size, percent or shop code. '
        'For kind receipt n is the name in the language of the receipt, never '
        'translated: the printed words with every shortened word written out in full '
        'and its accents restored; a word you cannot complete stays as printed. '
        'u = n translated into $language, a short everyday name; left out when n is '
        'in $language already. '
        'For kind items n is the printed words that say what the product is, short, in '
        'the language of the package, never translated, never the brand alone. Only '
        'when no such words can be read (loose fruit, a sticker with a brand) n is '
        'left out and u is a list of 1 to 3 different names, most likely first. '
        'm = the number of the same product in the catalog, only when surely the same: '
        'a wrong m is much worse than none, so abbreviated, garbled or merely similar '
        'text has no m. '
        'c = units bought, only when more than 1. g, ml = the size of ONE unit when '
        'printed, or the whole weighed quantity (1,240 kg = 1240, 0,860 kg = 860). '
        's = the line total as printed. d = only on a discount line under a product: '
        'its amount. '
        'Receipt: every bought product once, top to bottom, none left out, equal lines '
        'stay separate. The quantity line ("2 x 3,99", "0,452 KG x 8,24") may stand '
        'above or below its product: it belongs to that product and is never a product '
        'itself. Leave out totals, taxes, payments, vouchers, bags, deposits. '
        'Items: one line per different product in front, c = how many are visible, no '
        's; t = the words on the package that name it. '
        'Never invent a product or repeat one name for lines you cannot read: leave '
        'such a line out. '
        'Neither receipt nor product: kind none, lines []. '
        'Catalog: ${_numbered(catalog)}';
  }

  /// The Cloudflare model otherwise keeps the case and number heard in the sentence.
  static const _dictionaryForm =
      ' Give every name in its dictionary form, singular, not the form used in the '
      'sentence: "три булки" = "Булка", "кіло цукру" = "Цукор", "пачка масла" = '
      '"Масло", "two apples" = "Apple".';

  static String voiceRules(List<String> catalog) =>
      'The speaker names products for a shared shopping list, in Ukrainian, Russian, '
      'English or a mix. Return only JSON: {"items":[{"name":string,"m":integer|null,'
      '"pieces":integer|null,"grams":integer|null,"ml":integer|null}]}. name = the '
      'product in the language it was spoken in, nominative, capitalised, without the '
      'amount. Never translate a name: a Russian word stays Russian, an English one '
      'English, also when the catalog uses another language. pieces = the count, '
      'only if said; grams / ml = weight / volume of one piece, only if said (half a kilo = 500). Never invent a product or an amount. '
      'If the speaker corrects themselves, use the correction. Ignore speech that is '
      'not about products; no products = empty items. An approximate amount ("about '
      '200 grams") counts as said: use the number. The transcript may lack commas: an '
      'amount can stand before or after its product, give every amount to one product.'
      '${catalog.isEmpty ? ' m is always null.' : ' m = the number of the same '
                'product in the catalog, also when it is named there in another '
                'language or form; only when surely the same, else null. Catalog: '
                '${_numbered(catalog)}'}';

  static String matchPrompt(Map<int, String> lines, List<String> catalog) =>
      'Lines of a shop receipt, as "number: printed text":\n'
      '${[for (final e in lines.entries) '${e.key}: ${e.value}'].join('\n')}\n'
      'Answer only JSON on one line: {"lines":[{"i":0,"m":3}]}. i = the number of the '
      'line. m = the number of the product of the catalog that the line is, only when '
      'surely the same: a wrong m is much worse than none, so abbreviated, garbled or '
      'merely similar text has no m. The receipt may be in another language than the '
      'catalog. Catalog: ${_numbered(catalog)}';

  static String _numbered(List<String> catalog) =>
      [for (var i = 0; i < catalog.length; i++) '${i + 1}=${catalog[i]}']
          .join('; ');

  Future<_Step<T>> _withFallback<T>(
    Future<_Step<T>> Function(AiProvider provider) attempt,
  ) async {
    final primary = _chosen;
    final first = await attempt(primary);
    if (first is! _Fail<T> ||
        primary != AiProvider.groq ||
        first.why == _Why.noKey ||
        first.why == _Why.badKey ||
        first.why == _Why.offline) {
      return first;
    }
    final second = await attempt(AiProvider.cloudflare);
    if (second is! _Fail<T>) return second;
    return _moreUseful(first, second);
  }

  /// A limit, with the shortest wait, tells the user the most.
  static _Fail<T> _moreUseful<T>(_Fail<T> first, _Fail<T> second) {
    if (second.why == _Why.noKey) return first;
    if (first.why == _Why.limit) {
      final a = first.retryIn;
      final b = second.retryIn;
      final sooner =
          second.why == _Why.limit && b != null && (a == null || b < a);
      return sooner ? second : first;
    }
    return second.why == _Why.failed ? first : second;
  }

  CaptureProblem _problem<T>(_Step<T> step, {String? transcript}) {
    final fail = step as _Fail<T>;
    return switch (fail.why) {
      _Why.noKey => CaptureNoKey(fail.provider, transcript: transcript),
      _Why.badKey => CaptureBadKey(fail.provider, transcript: transcript),
      _Why.offline => CaptureOffline(transcript: transcript),
      _Why.limit => CaptureLimited(
        fail.provider,
        fail.scope ?? LimitScope.unknown,
        fail.retryIn,
        transcript: transcript,
      ),
      _Why.failed => CaptureFailed(transcript: transcript),
    };
  }

  Future<_Credentials?> _credentials(AiProvider provider) async {
    final key = switch (await _keys.read(provider)) {
      Ok(:final value) => value,
      Failure() => null,
    };
    if (key == null || key.isEmpty) return null;
    if (!provider.requiresAccountId) return _Credentials(key, null);
    final account = switch (await _keys.readAccountId()) {
      Ok(:final value) => value,
      Failure() => null,
    };
    if (account == null || account.isEmpty) return null;
    return _Credentials(key, account);
  }

  /// Sends one request unless the model is known to be limited, and sorts out what a
  /// failure means. [accept] reads a 200 reply; null = unusable.
  Future<_Step<T>> _call<T>(
    AiProvider provider,
    String model, {
    required Future<Result<GeminiReply>> Function(_Credentials credentials)
    send,
    required T? Function(Map<String, Object?> json) accept,
  }) async {
    final credentials = await _credentials(provider);
    if (credentials == null) return _Fail(_Why.noKey, provider);
    final slot = '${provider.name}/$model';
    final credential = '${credentials.key} ${credentials.accountId}';
    final limit = _limits[slot];
    if (limit != null &&
        limit.credential == credential &&
        limit.until.isAfter(_now())) {
      return _Fail(
        _Why.limit,
        provider,
        scope: limit.scope,
        retryIn: limit.scope == LimitScope.day
            ? null
            : limit.until.difference(_now()),
      );
    }

    final GeminiReply reply;
    switch (await send(credentials)) {
      case Failure(error: GeminiNetworkError.offline):
        return _Fail(_Why.offline, provider);
      case Failure():
        return _Fail(_Why.failed, provider);
      case Ok(:final value):
        reply = value;
    }
    final json = reply.json;
    final status = reply.status;
    if (status == 200 && json != null && json['success'] != false) {
      final value = accept(json);
      return value == null
          ? _Fail(_Why.failed, provider)
          : _Done(value, provider);
    }

    final (code, message) = _error(json);
    final low = message.toLowerCase();
    if (status == 429 || code == 4006) {
      final day = provider == AiProvider.groq
          ? reply.headers['x-ratelimit-remaining-requests']?.trim() == '0' ||
                low.contains('per day')
          : code == 4006 ||
                low.contains('daily') ||
                low.contains('neurons') ||
                low.contains('free allocation');
      final scope = day ? LimitScope.day : LimitScope.minute;
      final retryIn = day
          ? null
          : GeminiClient.parseRetryAfter(reply.headers) ??
                GeminiClient.parseGroqRetryDelay(message);
      final wait = day
          ? GeminiClient.dailySkip
          : retryIn ?? GeminiClient.unknownLimitSkip;
      _limits[slot] = _Limit(_now().add(wait), scope, credential);
      return _Fail(_Why.limit, provider, scope: scope, retryIn: retryIn);
    }
    // Groq answers 403 also to whole networks: that is a refusal, not a bad key.
    if (status == 401 || (status == 403 && provider == AiProvider.cloudflare)) {
      return _Fail(_Why.badKey, provider);
    }
    return _Fail(_Why.failed, provider);
  }

  static (Object?, String) _error(Map<String, Object?>? json) {
    final errors = json?['errors'];
    final first = errors is List && errors.isNotEmpty
        ? errors.first
        : json?['error'];
    if (first is! Map) return (null, '');
    final message = first['message'];
    return (first['code'], message is String ? message : '');
  }

  Future<_Step<T>> _chat<T>(
    AiProvider provider,
    List<Map<String, Object?>> messages, {
    required int groqTokens,
    required T? Function(String text) parse,
    double temperature = 0.2,
    Duration? timeout,
  }) {
    final model = provider.defaultModelId;
    final body = <String, Object?>{
      'messages': messages,
      'temperature': temperature,
      if (provider == AiProvider.groq) ...{
        'model': model,
        'reasoning_effort': 'none',
        'max_tokens': groqTokens,
        'response_format': {'type': 'json_object'},
      } else ...{
        'max_tokens': _cloudflareTokens,
        'chat_template_kwargs': {'enable_thinking': false},
      },
    };
    return _call<T>(
      provider,
      model,
      send: (c) => _api.generate(
        apiKey: c.key,
        accountId: c.accountId,
        model: model,
        body: body,
        provider: provider,
        timeout: timeout ?? provider.timeout,
      ),
      accept: (json) {
        final result = json['result'];
        final holder = result is Map && result['choices'] != null
            ? result
            : json;
        final choices = holder['choices'];
        if (choices is List &&
            choices.isNotEmpty &&
            choices.first is Map &&
            (choices.first as Map)['finish_reason'] == 'length') {
          return null; // cut
        }
        final text =
            GeminiClient.choicesText(holder) ??
            (result is Map
                ? GeminiClient.contentText(result['response'])
                : null);
        return text == null ? null : parse(text);
      },
    );
  }

  Future<_Step<String>> _transcribe(
    AiProvider provider,
    Uint8List audio,
    String fileName,
    String mimeType,
  ) => _call<String>(
    provider,
    provider.transcriptionModel,
    send: (c) => _api.transcribe(
      apiKey: c.key,
      accountId: c.accountId,
      provider: provider,
      audio: audio,
      fileName: fileName,
      mimeType: mimeType,
      timeout: _transcriptionTimeout,
    ),
    accept: (json) {
      final result = json['result'];
      final text = result is Map ? result['text'] : json['text'];
      return text is String ? text : null;
    },
  );

  static Map<Object?, Object?>? _object(String text) {
    final from = text.indexOf('{');
    final to = text.lastIndexOf('}');
    if (from < 0 || to < from) return null;
    try {
      final json = jsonDecode(text.substring(from, to + 1));
      return json is Map ? json : null;
    } catch (_) {
      return null;
    }
  }

  static int? _whole(Object? v) =>
      v is num && v == v.toInt() ? v.toInt() : null;

  /// A name as the model wrote it, made fit for the list: spaces and the product limit
  /// ([ProductNames.normalize]), no closing punctuation, sentence case when it shouted.
  static String cleanName(String raw) => _unshout(
    ProductNames.normalize(raw).replaceAll(RegExp(r'[.,;:!]+$'), ''),
  );

  /// "ZIEMNIAKI" -> "Ziemniaki": a name of four or more letters with no lower-case letter is lowered and
  /// its first letter raised. Mixed case ("tołpa", "Piątnica Skyr") stays as it is.
  static String _unshout(String name) {
    final letters = name.runes
        .map(String.fromCharCode)
        .where((c) => c.toLowerCase() != c.toUpperCase())
        .toList();
    if (letters.length < 4 || letters.any((c) => c == c.toLowerCase())) {
      return name;
    }
    final lower = name.toLowerCase();
    final first = lower.runes.first;
    return String.fromCharCode(first).toUpperCase() +
        String.fromCharCodes(lower.runes.skip(1));
  }

  static String _name(Object? v) {
    if (v is! String) return '';
    final name = cleanName(v);
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(name)) return '';
    final first = String.fromCharCode(name.runes.first);
    return first.toUpperCase() + name.substring(first.length);
  }

  /// The catalog product with number [number] (from 1), else the one named [name].
  static String? _proposal(Object? number, String name, List<String> catalog) {
    final i = _whole(number);
    if (i != null && i >= 1 && i <= catalog.length) return catalog[i - 1];
    return catalog.where((n) => ProductNames.same(n, name)).firstOrNull;
  }

  static List<CaptureLine>? _parseVoice(String text, List<String> catalog) {
    final items = _object(text)?['items'];
    if (items is! List) return null;
    final lines = <_Line>[];
    for (final item in items.take(_maxLines)) {
      if (item is! Map) continue;
      final name = _name(item['name']);
      if (name.isEmpty) continue;
      lines.add(
        _Line(
          names: [name],
          proposed: _proposal(item['m'], name, catalog),
          amount: Amount.none.copyWith(
            count: _whole(item['pieces']),
            grams: _whole(item['grams']),
            millilitres: _whole(item['ml']),
          ),
        ),
      );
    }
    // A product said twice is one product, not twice as many.
    return [
      for (final line in _merge(lines, addCounts: false))
        line.finish(line.proposed, CaptureTrust.known),
    ];
  }

  static List<_Line> _merge(List<_Line> lines, {required bool addCounts}) {
    final merged = <String, _Line>{};
    for (final line in lines) {
      final key = ProductNames.normalize(line.proposed ?? line.names.first)
          .toLowerCase();
      final same = merged[key];
      if (same == null) {
        merged[key] = line;
        continue;
      }
      final a = same.amount;
      final b = line.amount;
      same.amount = Amount.none.copyWith(
        count: addCounts
            ? a.count + b.count
            : (a.count > b.count ? a.count : b.count),
        grams: a.grams ?? b.grams,
        millilitres: a.millilitres ?? b.millilitres,
      );
    }
    return merged.values.toList();
  }

  static final _size = RegExp(
    r'(?<![\d.,])(\d+(?:[.,]\d+)?)\s*(kg|g|ml|l|кг|г|мл|л)(?![\p{L}\d])',
    caseSensitive: false,
    unicode: true,
  );
  static final _pack = RegExp(
    r'(\d+)\s*(?:szt|шт|pcs)(?![\p{L}\d])',
    caseSensitive: false,
    unicode: true,
  );

  /// The amount of a line, checked against what the printed text says: models take
  /// millilitres for grams, and the size of a pack for the number of packs.
  static Amount _checkedAmount(Map line, String? printed) {
    var count = _whole(line['c']) ?? 1;
    var grams = _whole(line['g']);
    var millilitres = _whole(line['ml']);
    final text = printed ?? '';

    final pack = _pack.firstMatch(text);
    if (pack != null && int.tryParse(pack[1]!) == count) count = 1;

    final sizes = _size.allMatches(text).toList();
    if (sizes.length == 1) {
      final value = double.parse(sizes.single[1]!.replaceAll(',', '.'));
      final unit = sizes.single[2]!.toLowerCase();
      final volume = const ['ml', 'l', 'мл', 'л'].contains(unit);
      final big = const ['kg', 'l', 'кг', 'л'].contains(unit);
      final size = (big ? value * 1000 : value).round();
      // A number in the right unit stays: it may be a weighed quantity.
      if (volume) {
        millilitres ??= size;
        grams = null;
      } else {
        grams ??= size;
        millilitres = null;
      }
    }
    return Amount.none.copyWith(
      count: count,
      grams: grams,
      millilitres: millilitres,
    );
  }

  static _Draft? _parsePhoto(
    String text,
    AiProvider provider, {
    required List<String> catalog,
    required String fallbackCurrency,
  }) {
    final json = _object(text);
    if (json == null) return null;
    final kind = switch (json['kind']) {
      'receipt' => CaptureKind.receipt,
      'items' => CaptureKind.items,
      'none' => null,
      _ => null,
    };
    if (json['kind'] == 'none') return const _Draft(null, []);
    // Left out like any other field that has nothing to say.
    final raw = json['lines'] ?? const [];
    if (kind == null || raw is! List) return null;
    final receipt = kind == CaptureKind.receipt;

    var currency = fallbackCurrency;
    if (json['currency'] case final String code) {
      final upper = code.trim().toUpperCase();
      // Romanian receipts print "LEI".
      if (RegExp(r'^[A-Z]{3}$').hasMatch(upper)) {
        currency = upper == 'LEI' ? 'RON' : upper;
      }
    }
    Money? money(Object? v) =>
        v is String || v is num ? parseMoney('$v', currency) : null;

    final lines = <_Line>[];
    var products = 0;
    var unattached = 0;
    // The product a discount line would belong to.
    _Line? above;
    for (final item in raw.take(_maxLines)) {
      if (item is! Map) continue;
      final printed = item['t'] is String
          ? clip((item['t'] as String).trim(), 200)
          : null;
      final total = money(item['s']);
      final off = money(item['d'])?.minor.abs();
      if (receipt &&
          ((off != null && total == null) || (total?.minor ?? 0) < 0)) {
        final amount = off ?? total!.minor.abs();
        final target = above;
        final price = target?.price;
        if (target != null && price != null && amount <= price.minor) {
          target.price = price.copyWith(minor: price.minor - amount);
          target.discount = Money(
            (target.discount?.minor ?? 0) + amount,
            currency,
          );
        } else {
          unattached += amount;
        }
        continue;
      }
      products++;

      final names = <String>[];
      // The name in the language of the receipt or package, then the app language.
      for (final candidate in [
        for (final field in [item['n'], item['u']])
          if (field is! List)
            field
          else if (receipt)
            field.firstOrNull
          else
            ...field,
      ]) {
        final name = _name(candidate);
        if (name.isNotEmpty &&
            !names.any((x) => ProductNames.same(x, name)) &&
            names.length < maxNames) {
          names.add(name);
        }
      }
      // Loose fruit: a name in some other language that nothing in the photo says.
      if (!receipt &&
          names.length > 1 &&
          item['n'] is String &&
          item['u'] != null &&
          !_sharesWord(printed ?? '', names.first)) {
        names.removeAt(0);
      }
      var proposed = _proposal(item['m'], names.firstOrNull ?? '', catalog);
      if (names.length > 1) {
        proposed ??= _proposal(null, names[1], catalog);
      }
      if (names.isEmpty) {
        above = null;
        continue;
      }
      if (receipt && printed != null) {
        final asPrinted = ProductNames.normalize(printed);
        if (_saysMore(asPrinted, names)) names.add(asPrinted);
      }
      var price = total;
      Money? discount;
      if (price != null && off != null && off > 0 && off <= price.minor) {
        price = price.copyWith(minor: price.minor - off);
        discount = Money(off, currency);
      }
      final line = _Line(
        printed: printed == null || printed.isEmpty ? null : printed,
        names: names,
        proposed: proposed,
        amount: _checkedAmount(item, printed),
        price: receipt ? price : null,
        discount: receipt ? discount : null,
      );
      lines.add(line);
      above = line;
    }

    final unnamed = products - lines.length;
    if (products > 0 && lines.isEmpty) return null;
    if (!receipt) return _Draft(kind, _merge(lines, addCounts: true));
    final total = money(json['total']);
    if (total != null) _dropRestatedTotal(lines, total.minor.abs(), unattached);
    // Lines of quantities without their products: another reader does better. A receipt
    // on which even that one names nothing is still a receipt, if its total was read.
    if (provider == AiProvider.groq
        ? lines.isEmpty || unnamed * 3 > products
        : lines.isEmpty && total == null) {
      return null;
    }

    var sumBroken = false;
    if (total != null) {
      final sum = lines.fold<int>(0, (s, l) => s + (l.price?.minor ?? 0));
      sumBroken =
          lines.any((l) => l.price == null) ||
          sum - unattached != total.minor.abs();
    }
    final store = json['store'] is String
        ? ProductNames.normalize(json['store'] as String)
        : '';
    return _Draft(
      kind,
      lines,
      sumBroken: sumBroken,
      receipt: Receipt(
        store: store.isEmpty ? null : clip(store, 60),
        total: total?.copyWith(minor: total.minor.abs()),
        discount: unattached > 0 ? Money(unattached, currency) : null,
      ),
    );
  }

  /// Removes a tax or sum line read as a product: it costs the whole total while the
  /// other lines already add up to it.
  static void _dropRestatedTotal(List<_Line> lines, int total, int unattached) {
    if (lines.length < 2) return;
    final sum = lines.fold<int>(0, (s, l) => s + (l.price?.minor ?? 0));
    final i = lines.lastIndexWhere((l) => l.price?.minor == total);
    if (i >= 0 && sum - total - unattached == total) lines.removeAt(i);
  }

  static bool _sharesWord(String printed, String name) {
    final read = printedKey(printed).split(' ').toSet();
    return printedKey(name)
        .split(' ')
        .any((w) => w.isNotEmpty && read.contains(w));
  }

  /// Is the printed text a name of its own (shortened, a local word), and not one of
  /// [names] with a size, other capitals or missing accents?
  static bool _saysMore(String printed, List<String> names) {
    final key = printedKey(printed);
    return key.isNotEmpty && !names.any((n) => printedKey(n) == key);
  }

  /// Does the printed text carry the whole of [name], word for word?
  static bool _holds(String printed, String name) {
    String words(String s) =>
        ' ${foldText(s).split(RegExp(r'[^\p{L}\d]+', unicode: true)).where((w) => w.isNotEmpty).join(' ')} ';
    final wanted = words(name);
    return wanted.trim().isNotEmpty && words(printed).contains(wanted);
  }

  static bool _ruledOut(String name, String printed, List<String> catalog) {
    final twins = lookAlikesOf(name, catalog);
    return twins.isEmpty || tellsApart(name, twins, printed);
  }

  Future<List<CaptureLine>> _trustReceipt(
    _Draft draft,
    List<String> catalog,
    Map<String, String> aliases,
    AiProvider reader,
  ) async {
    final result = <CaptureLine>[];
    // Lines where a second opinion can make a difference.
    final open = <int, _Line>{};
    for (var i = 0; i < draft.lines.length; i++) {
      final line = draft.lines[i];
      final printed = line.printed ?? '';
      final key = printedKey(printed);
      final learned = aliases[key];
      final confirmed = learned == null
          ? null
          : catalog.where((n) => ProductNames.same(n, learned)).firstOrNull;
      final same = key.isEmpty
          ? null
          : catalog.where((n) => printedKey(n) == key).firstOrNull;
      final proposed = line.proposed;
      if (confirmed != null) {
        result.add(line.finish(confirmed, CaptureTrust.known));
      } else if (same != null) {
        result.add(line.finish(same, CaptureTrust.known));
      } else if (proposed != null &&
          _holds(printed, proposed) &&
          _ruledOut(proposed, printed, catalog)) {
        result.add(line.finish(proposed, CaptureTrust.known));
      } else {
        if (proposed != null && printed.isNotEmpty) open[i] = line;
        result.add(line.finish(proposed, CaptureTrust.question));
      }
    }
    // With a broken sum a line may be doubled or lost: nothing is taken on agreement.
    if (open.isEmpty || draft.sumBroken) return result;

    final other = reader == AiProvider.groq
        ? AiProvider.cloudflare
        : AiProvider.groq;
    final step = await _chat<Map<int, String>>(
      other,
      [
        {
          'role': 'user',
          'content': matchPrompt({
            for (final e in open.entries) e.key: e.value.printed!,
          }, catalog),
        },
      ],
      groqTokens: _groqMatchTokens,
      timeout: secondOpinionTimeout,
      parse: (text) => _parseMatches(text, catalog),
    );
    if (step is! _Done<Map<int, String>>) return result;
    for (final MapEntry(key: i, value: line) in open.entries) {
      final proposed = line.proposed!;
      final second = step.value[i];
      if (second != null &&
          ProductNames.same(second, proposed) &&
          _ruledOut(proposed, line.printed!, catalog)) {
        result[i] = line.finish(proposed, CaptureTrust.known);
      }
    }
    return result;
  }

  static Map<int, String>? _parseMatches(String text, List<String> catalog) {
    final lines = _object(text)?['lines'];
    if (lines is! List) return null;
    final result = <int, String>{};
    for (final item in lines) {
      if (item is! Map) continue;
      final i = _whole(item['i']);
      final name = _proposal(item['m'], '', catalog);
      if (i != null && name != null) result[i] = name;
    }
    return result;
  }
}

final captureRepositoryProvider = Provider(
  (ref) => CaptureRepository(
    ref.watch(geminiApiProvider),
    ref.watch(geminiKeyServiceProvider),
    // Read on every request: a change of provider keeps the memory of limits.
    provider: () => ref.read(settingsProvider).aiProvider,
  ),
);
