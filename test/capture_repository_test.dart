import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/capture_repository.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/capture.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:buyonce/domain/models/money.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scripted_gemini_api.dart';

const _catalog = [
  'drożdżówka z budyniem',
  'Йогурт',
  'Serek homogenizowany brzoskwiniowy',
  'Serek homogenizowany waniliowy',
  'Яйця',
  'Крильця',
  'Банан',
  'Яблоко',
  'Картошка',
  'Молоко',
  'Авокадо',
];

// Answers the models really gave for test photos.
const _groqReceipt =
    '{"kind":"receipt","store":"SKLEP TESTOWY","currency":"PLN",'
    '"total":"206,13","lines":['
    '{"t":"Mleko 2% 1L","n":"Молоко","m":10,"ml":1000,"s":"3,49"},'
    '{"t":"Chleb wiejski","n":"Хліб","s":"5,99"},'
    '{"t":"Maslo extra 200g","n":"Масло","g":200,"s":"7,49"},'
    '{"t":"Jaja M 10szt","n":"Яйця","m":5,"c":10,"s":"10,99"},'
    '{"t":"Ser gouda 300g","n":"Сир","g":300,"s":"9,99"},'
    '{"t":"Jogurt nat 400g","n":"Йогурт","m":2,"g":400,"c":2,"s":"5,58"},'
    '{"t":"Banany kg","n":"Банани","m":7,"g":1240,"s":"7,43"},'
    '{"t":"Pomidory kg","n":"Помідори","g":860,"s":"7,73"},'
    '{"t":"Ziemniaki 2Kg","n":"Картопля","m":9,"g":2000,"s":"6,49"},'
    '{"t":"Cebula kg","n":"Цибуля","g":520,"s":"1,81"},'
    '{"t":"Marchew 1kg","n":"Морква","g":1000,"s":"2,99"},'
    '{"t":"Filet kurczak kg","n":"Філе курки","g":780,"s":"17,15"},'
    '{"t":"Szynka 150g","n":"Ковбаса","g":150,"s":"8,49"},'
    '{"t":"Ryz biały 1kg","n":"Рис","g":1000,"s":"5,49"},'
    '{"t":"Makaron 500g","n":"Макарони","g":500,"c":2,"s":"7,98"},'
    '{"t":"Cukier 1kg","n":"Цукор","g":1000,"s":"3,79"},'
    '{"t":"Olej 1L","n":"Олія","ml":1000,"s":"7,99"},'
    '{"t":"Kawa 250g","n":"Кава","g":250,"s":"16,99"},'
    '{"t":"Herbata 100t","n":"Чай","s":"9,49"},'
    '{"t":"Czekolada 100g","n":"Шоколад","g":100,"c":3,"s":"12,87"},'
    '{"t":"Woda 1,5L","n":"Вода","ml":1500,"c":6,"s":"11,94"},'
    '{"t":"Papier toa1 8r","n":"Папір туалетний","s":"13,99"},'
    '{"t":"Płyn do nacz 1L","n":"Засіб для посуду","ml":1000,"s":"6,99"},'
    '{"t":"Szampon 400ml","n":"Шампунь","ml":400,"s":"12,99"}]}';

/// A folded receipt: quantity lines only, no product names.
const _groqNameless =
    '{"kind":"receipt","store":"Lidl","currency":"RON","total":"58,76",'
    '"lines":[{"t":"BUC x 7,29","s":"7,29"},{"t":"BUC x 2,89","s":"2,89"},'
    '{"t":"BUC x 8,24","s":"8,24"},{"t":"BUC x 1,75","s":"1,75"},'
    '{"t":"BUC x 21,99","s":"21,99"},{"t":"BUC x 7,00","s":"7,00"},'
    '{"t":"BUC x 0,99","s":"0,99"},{"t":"BUC x 1,59","s":"1,59"},'
    '{"t":"BUC x 0,99","s":"0,99"},{"t":"BUC x 3,80","s":"3,80"}]}';

const _cloudflareRomanian =
    '{"kind":"receipt","store":"Lidl","currency":"LEI","lines":['
    '{"t":"laururi natur","n":"Лавровий лист","s":"7,29"},'
    '{"t":"Cartofi albi","n":"Картопля","g":452,"s":"2,89"},'
    '{"t":"Rosii","n":"Помідори","g":824,"s":"4,32"},'
    '{"t":"Crisant cu crema cacao","n":"Крісант з какао кремом","s":"3,72"},'
    '{"t":"Banane de sandwich felii","n":"Банани скибочками","s":"21,99"},'
    '{"t":"Marar","n":"Кріп","s":"0,99"},{"t":"Chimen","n":"Кмин","s":"1,89"},'
    '{"t":"Curcuma macinata","n":"Куркума мелена","s":"0,99"},'
    '{"t":"Patrunjel","n":"Петрушка","s":"0,69"},'
    '{"t":"Muschi de porc feliat","n":"Свинина нарізана","s":"8,99"},'
    '{"t":"Condiment Bleu","n":"Приправа Блю","s":"17,29"}]}';

const _groqDiscount =
    '{"kind":"receipt","store":"Miskich Cen","currency":"PLN","total":"28,79",'
    '"lines":[{"t":"Podw ku Mega p kg","n":"Куриця","g":1620,"s":"22,65"},'
    '{"t":"Rabat","d":"4,85"},'
    '{"t":"JajaSerek M 10szt","n":"Яйця","c":1,"s":"17,93"},'
    '{"t":"SERZEBR UPUDATKOWANA C","s":"28,79"}]}';

const _cloudflareBananas =
    '{"kind":"items","lines":[{"t":"Yellow","n":"Банан","c":5}]}';

/// Cloudflare wraps a chat answer either way; Groq does not wrap it.
Result<GeminiReply> _reply(GeminiCall call, String text) =>
    call.provider == AiProvider.cloudflare
    ? ScriptedGeminiApi.cloudflareText(text)
    : ScriptedGeminiApi.groqText(text);

bool _whisper(GeminiCall call) => call.model.contains('whisper');

/// The request about printed lines that asks for a second opinion.
bool _secondOpinion(GeminiCall call) =>
    '${call.body}'.contains('Lines of a shop receipt');

class _Rig {
  _Rig(this.api, this.repository);
  final ScriptedGeminiApi api;
  final CaptureRepository repository;
  var chosen = AiProvider.groq;
  var now = DateTime(2026, 1, 1, 12);

  List<AiProvider> get asked => [for (final c in api.calls) c.provider];

  Future<CaptureResult> photo({Map<String, String> aliases = const {}}) =>
      repository.readPhoto(
        Uint8List.fromList([1]),
        catalog: _catalog,
        language: 'Ukrainian',
        fallbackCurrency: 'UAH',
        aliases: aliases,
      );

  Future<CaptureResult> voice({String? transcript}) => repository.readVoice(
    transcript == null ? Uint8List.fromList([1]) : null,
    catalog: _catalog,
    transcript: transcript,
  );
}

Future<_Rig> _rig(
  Result<GeminiReply> Function(GeminiCall call) respond, {
  bool cloudflare = true,
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  final keys = GeminiKeyService(null, const BundledAiKeys());
  await keys.write('groq-key', provider: AiProvider.groq);
  if (cloudflare) {
    await keys.write('cf-key', provider: AiProvider.cloudflare);
    await keys.writeAccountId('account');
  }
  final api = ScriptedGeminiApi(respond);
  late final _Rig rig;
  rig = _Rig(
    api,
    CaptureRepository(
      api,
      keys,
      provider: () => rig.chosen,
      clock: () => rig.now,
    ),
  );
  return rig;
}

Capture _capture(CaptureResult result) => (result as CaptureRead).capture;

CaptureLine _printed(Capture capture, String printed) =>
    capture.lines.singleWhere((l) => l.printed == printed);

String _receiptOf(List<String> lines, {String total = '2,00'}) =>
    '{"kind":"receipt","currency":"PLN","total":"$total",'
    '"lines":[${lines.join(',')}]}';

void main() {
  test('a name from the model is made fit for the list', () {
    const clean = CaptureRepository.cleanName;
    expect(clean('  Piątnica   Skyr '), 'Piątnica Skyr');
    expect(clean('Skyr.'), 'Skyr');
    expect(clean('ZIEMNIAKI MĄCZYSTE'), 'Ziemniaki mączyste');
    expect(clean('tołpa pianka'), 'tołpa pianka');
    expect(clean('USB'), 'USB');
    expect(clean('a' * 150), hasLength(100));
  });

  group('real answers', () {
    test('a whole receipt is read', () async {
      final r = await _rig((c) => _reply(c, _groqReceipt), cloudflare: false);
      final capture = _capture(await r.photo());

      expect(capture.kind, CaptureKind.receipt);
      expect(capture.lines, hasLength(24));
      expect(capture.receipt!.store, 'SKLEP TESTOWY');
      expect(capture.receipt!.total, const Money(20613, 'PLN'));
      // The ten eggs of a pack are not ten packs.
      expect(_printed(capture, 'Jaja M 10szt').amount, Amount.none);
      expect(
        _printed(capture, 'Woda 1,5L').amount,
        const Amount(count: 6, millilitres: 1500),
      );
      final potatoes = _printed(capture, 'Ziemniaki 2Kg');
      expect(potatoes.match, 'Картошка');
      expect(potatoes.trust, CaptureTrust.question);
      expect(potatoes.price, const Money(649, 'PLN'));
      expect(_printed(capture, 'Cebula kg').trust, CaptureTrust.unknown);
    });

    test('a receipt line is named in full in its own language', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          _receiptOf([
            '{"t":"Jogurt nat 400g","n":"Jogurt naturalny",'
                '"u":"Натуральний йогурт","s":"0,50"}',
            // Only a size and capitals: the printed text is no name of its own.
            '{"t":"MASLO 200g","n":"Masło","u":"Масло","s":"0,50"}',
            // Already in the app language: nothing to translate.
            '{"t":"Хліб","n":"Хліб","u":"Хліб","s":"0,50"}',
            // The translation finds the product of the list.
            '{"t":"Awokado","n":"Awokado","u":"Авокадо","s":"0,50"}',
          ]),
        ),
        cloudflare: false,
      );
      final lines = _capture(await r.photo()).lines;
      expect(lines.map((l) => l.names), [
        ['Jogurt naturalny', 'Натуральний йогурт', 'Jogurt nat 400g'],
        ['Masło', 'Масло'],
        ['Хліб'],
        ['Awokado', 'Авокадо'],
      ]);
      expect(lines.last.match, 'Авокадо');
    });

    test('millilitres given as grams are put right', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          _receiptOf([
            '{"t":"Olej 1L","n":"Олія","g":1000,"s":"1,00"}',
            '{"t":"Woda 1,5L","n":"Вода","c":6,"g":1500,"s":"1,00"}',
          ]),
        ),
      );
      final capture = _capture(await r.photo());
      expect(capture.lines.first.amount, const Amount(millilitres: 1000));
      expect(
        capture.lines.last.amount,
        const Amount(count: 6, millilitres: 1500),
      );
    });

    test('lines without names go to Cloudflare', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          c.provider == AiProvider.groq ? _groqNameless : _cloudflareRomanian,
        ),
      );
      final capture = _capture(await r.photo());
      expect(capture.lines, hasLength(11));
      expect(capture.lines.first.price, const Money(729, 'RON'));
      expect(r.asked, [AiProvider.groq, AiProvider.cloudflare]);
    });

    test('a receipt with no product to name is still a receipt', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          c.provider == AiProvider.groq
              ? _receiptOf(['{"t":"W25 KOMIN 585812h","s":"35,00"}'])
              : '{"kind":"receipt","store":"Auchan","currency":"PLN",'
                    '"total":"35,00"}',
        ),
      );
      final capture = _capture(await r.photo());
      expect(capture.kind, CaptureKind.receipt);
      expect(capture.lines, isEmpty);
      expect(capture.receipt!.total, const Money(3500, 'PLN'));
    });

    test('a tax line that repeats the total is not a product', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          '{"kind":"receipt","currency":"PLN","total":"28,79","lines":['
          '{"t":"Podu ku Mega p kg","n":"Крильця","s":"22,66","d":"4,86"},'
          '{"t":"JajaSerek M 10szt","n":"Яйця","s":"10,99"},'
          '{"t":"SPRZEDAZ OPODATKOWANA C","n":"Сир","s":"28,79"}]}',
        ),
      );
      final capture = _capture(await r.photo());
      expect(capture.lines.map((l) => l.printed), [
        'Podu ku Mega p kg',
        'JajaSerek M 10szt',
      ]);
    });

    test('a discount line lowers the product above it', () async {
      final r = await _rig((c) => _reply(c, _groqDiscount), cloudflare: false);
      final capture = _capture(await r.photo());
      expect(capture.lines, hasLength(2));
      expect(capture.lines.first.price, const Money(1780, 'PLN'));
      expect(capture.lines.first.discount, const Money(485, 'PLN'));
    });

    test('items are matched by name and trusted', () async {
      final r = await _rig((c) => _reply(c, _cloudflareBananas));
      r.chosen = AiProvider.cloudflare;
      final capture = _capture(await r.photo());
      expect(capture.kind, CaptureKind.items);
      expect(capture.receipt, isNull);
      final line = capture.lines.single;
      expect(line.match, 'Банан');
      expect(line.trust, CaptureTrust.known);
      expect(line.amount, const Amount(count: 5));
    });

    test('a package keeps its own language', () async {
      final r = await _rig(
        (c) => _reply(
          c,
          '{"kind":"items","lines":['
          '{"t":"MLEKO świeże","n":"Mleko świeże","u":"Молоко"},'
          '{"u":["Груша","Дуля"]},'
          // Not on the sticker: the model made the Polish name up.
          '{"t":"Dole","n":"Banany","u":"Банани","c":5}]}',
        ),
      );
      final lines = _capture(await r.photo()).lines;
      expect(lines.map((l) => l.names), [
        ['Mleko świeże', 'Молоко'],
        ['Груша', 'Дуля'],
        ['Банани'],
      ]);
      expect(lines.first.match, 'Молоко');
    });

    test('a photo without products is nothing', () async {
      final r = await _rig((c) => _reply(c, '{"kind":"none","lines":[]}'));
      expect(await r.photo(), isA<CaptureNothing>());
      expect(r.api.calls, hasLength(1));
    });
  });

  group('fallback', () {
    Result<GeminiReply> limited(GeminiCall c) =>
        c.provider == AiProvider.cloudflare
        ? _reply(c, _cloudflareBananas)
        : ScriptedGeminiApi.raw(
            429,
            {
              'error': {'message': 'Rate limit reached'},
            },
            headers: {'retry-after': '30'},
          );

    test('a limit is remembered across a change of provider', () async {
      final r = await _rig(limited);
      await r.photo();
      expect(r.asked, [AiProvider.groq, AiProvider.cloudflare]);

      r.chosen = AiProvider.cloudflare;
      await r.photo();
      r.chosen = AiProvider.groq;
      r.api.calls.clear();
      await r.photo();
      expect(r.asked, [AiProvider.cloudflare]);

      r.now = r.now.add(const Duration(seconds: 31));
      r.api.calls.clear();
      await r.photo();
      expect(r.asked, [AiProvider.groq, AiProvider.cloudflare]);
    });

    test('without Cloudflare the limit and its wait are reported', () async {
      final r = await _rig(limited, cloudflare: false);
      final problem = await r.photo() as CaptureLimited;
      expect(problem.provider, AiProvider.groq);
      expect(problem.scope, LimitScope.minute);
      expect(problem.retryIn, const Duration(seconds: 30));
    });

    test('the limit wins over a failure of Cloudflare', () async {
      final r = await _rig(
        (c) => c.provider == AiProvider.groq
            ? limited(c)
            : ScriptedGeminiApi.raw(500, null),
      );
      expect(await r.photo(), isA<CaptureLimited>());
    });

    test('a cut answer and a refusal go to Cloudflare', () async {
      for (final groq in [
        ScriptedGeminiApi.raw(200, {
          'choices': [
            {
              'finish_reason': 'length',
              'message': {'content': _cloudflareBananas},
            },
          ],
        }),
        ScriptedGeminiApi.raw(403, null),
      ]) {
        final r = await _rig(
          (c) => c.provider == AiProvider.groq
              ? groq
              : _reply(c, _cloudflareBananas),
        );
        expect(await r.photo(), isA<CaptureRead>());
        expect(r.asked, [AiProvider.groq, AiProvider.cloudflare]);
      }
    });

    test('no network, a bad key and a chosen Cloudflare end at once', () async {
      var r = await _rig((c) => ScriptedGeminiApi.offline);
      expect(await r.photo(), isA<CaptureOffline>());
      expect(r.api.calls, hasLength(1));

      r = await _rig((c) => ScriptedGeminiApi.raw(401, null));
      expect(await r.photo(), isA<CaptureBadKey>());
      expect(r.api.calls, hasLength(1));

      r = await _rig((c) => ScriptedGeminiApi.raw(500, null));
      r.chosen = AiProvider.cloudflare;
      expect(await r.photo(), isA<CaptureFailed>());
      expect(r.asked, [AiProvider.cloudflare]);
    });
  });

  group('voice', () {
    const items =
        '{"items":[{"name":"молоко","m":10},'
        '{"name":"Картопля","m":9,"grams":2000},'
        '{"name":"Молоко","m":10}]}';

    test('is heard first and then turned into products', () async {
      final r = await _rig(
        (c) => _whisper(c)
            ? ScriptedGeminiApi.transcript('молоко картопля два кіло')
            : _reply(c, items),
      );
      final capture = _capture(await r.voice());
      expect(capture.kind, CaptureKind.voice);
      expect(capture.transcript, 'молоко картопля два кіло');
      expect(capture.lines.map((l) => l.match), ['Молоко', 'Картошка']);
      expect(capture.lines.last.names, ['Картопля']);
      expect(capture.lines.last.amount, const Amount(grams: 2000));
    });

    test('a failure after hearing keeps the words', () async {
      var down = true;
      final r = await _rig((c) {
        if (_whisper(c)) {
          return ScriptedGeminiApi.transcript('молоко');
        }
        return down ? ScriptedGeminiApi.raw(500, null) : _reply(c, items);
      });
      final problem = await r.voice() as CaptureFailed;
      expect(problem.transcript, 'молоко');

      down = false;
      r.api.calls.clear();
      await r.voice(transcript: problem.transcript);
      expect(r.api.calls.where(_whisper), isEmpty);
    });

    test('each request falls back on its own', () async {
      final r = await _rig((c) {
        if (_whisper(c)) {
          return c.provider == AiProvider.groq
              ? ScriptedGeminiApi.raw(500, null)
              : ScriptedGeminiApi.transcript('молоко', cloudflare: true);
        }
        return _reply(c, items);
      });
      expect(await r.voice(), isA<CaptureRead>());
      expect(r.asked, [
        AiProvider.groq,
        AiProvider.cloudflare,
        AiProvider.groq,
      ]);
    });

    test('words without products are nothing', () async {
      final r = await _rig(
        (c) => _whisper(c)
            ? ScriptedGeminiApi.transcript('Дякую за перегляд!')
            : _reply(c, '{"items":[]}'),
      );
      expect(await r.voice(), isA<CaptureNothing>());
    });
  });

  group('trust of a receipt line', () {
    final receipt = _receiptOf([
      '{"t":"Ziemniaki 2kg","n":"Картопля","m":9,"s":"1,00"}',
      '{"t":"Mleko 2%","n":"Молоко","m":10,"s":"1,00"}',
    ]);

    Future<Capture> read(
      Result<GeminiReply> Function(GeminiCall) second, {
      String? answer,
      Map<String, String> aliases = const {},
      bool cloudflare = true,
    }) async {
      final r = await _rig(
        (c) => _secondOpinion(c) ? second(c) : _reply(c, answer ?? receipt),
        cloudflare: cloudflare,
      );
      return _capture(await r.photo(aliases: aliases));
    }

    test('two providers that agree are trusted', () async {
      final capture = await read(
        (c) => _reply(c, '{"lines":[{"i":0,"m":9},{"i":1,"m":2}]}'),
      );
      expect(capture.lines.first.trust, CaptureTrust.known);
      expect(capture.lines.last.trust, CaptureTrust.question);
      expect(capture.lines.last.match, 'Молоко');
    });

    test('a second opinion that fails leaves the question', () async {
      final capture = await read((c) => ScriptedGeminiApi.raw(500, null));
      expect(capture.lines.map((l) => l.trust), [
        CaptureTrust.question,
        CaptureTrust.question,
      ]);
    });

    test('agreement does not count when the sum is off', () async {
      final capture = await read(
        (c) => fail('no second opinion for a broken sum'),
        answer: _receiptOf([
          '{"t":"Ziemniaki 2kg","n":"Картопля","m":9,"s":"1,00"}',
        ], total: '5,00'),
      );
      expect(capture.lines.single.trust, CaptureTrust.question);
    });

    test('a confirmed alias and a printed name need no one else', () async {
      final capture = await read(
        (c) => fail('nothing is left to ask about'),
        answer: _receiptOf([
          '{"t":"Ziemniaki 2kg","n":"Картопля","s":"1,00"}',
          '{"t":"МОЛОКО 2% 1л","n":"Молоко","m":10,"s":"1,00"}',
        ]),
        aliases: const {'ziemniaki': 'Картошка'},
      );
      expect(capture.lines.map((l) => (l.match, l.trust)), [
        ('Картошка', CaptureTrust.known),
        ('Молоко', CaptureTrust.known),
      ]);
    });

    test('a number outside the catalog is no match', () async {
      final capture = await read(
        (c) => fail('no candidate to ask about'),
        answer: _receiptOf(['{"t":"Cos","n":"Щось","m":99,"s":"2,00"}']),
      );
      expect(capture.lines.single.match, isNull);
      expect(capture.lines.single.trust, CaptureTrust.unknown);
    });
  });
}
