import 'dart:async';
import 'dart:convert';

import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/receipt_alias_repository.dart';
import 'package:buyonce/data/services/identity.dart';
import 'package:buyonce/data/services/in_memory_list_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/domain/models/receipt_matching.dart';
import 'package:buyonce/domain/models/receipt_review.dart';
import 'package:buyonce/domain/models/trip.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_review_view_model.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:buyonce/presentation/widgets/accent_dot.dart';
import 'package:buyonce/presentation/widgets/plain_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'receipt_fixtures.dart';
import 'receipt_scan_rig.dart';

/// Milk, Bread and Eggs are doubtful (questions r0-r2), Cheese is sure (r3), Komin and
/// Juice are not on the list (r4, r5). Seed ids: Milk seed0, Bread seed1, Eggs seed2,
/// Cheese seed6, Butter seed7, Kefir seed8.
final manyLines = jsonEncode({
  'store': 'Auchan',
  'currency': 'PLN',
  'total': '52,50',
  'lines': [
    for (final (raw, match, price) in [
      ('MLEKO', 'Milk', '3,50'),
      ('CHLEB', 'Bread', '4,00'),
      ('JAJA', 'Eggs', '6,00'),
      ('SER', 'Cheese', '9,00'),
    ])
      {
        'raw': raw,
        'kind': 'item',
        'evidence': raw,
        'meaning': '$raw = $match',
        'match': match,
        'confidence': 'high',
        'price': price,
      },
    {'raw': 'KOMIN', 'kind': 'item', 'name': 'Komin', 'price': '25,00'},
    {'raw': 'SOK', 'kind': 'item', 'name': 'Juice', 'price': '5,00'},
  ],
});

/// The second reader disagrees about the first three lines and agrees about the cheese.
final manyMatcher = jsonEncode({
  'matches': [
    for (var i = 0; i < 3; i++)
      {
        'index': i,
        'evidence': ['MLEKO', 'CHLEB', 'JAJA'][i],
        'match': null,
      },
    {'index': 3, 'evidence': 'SER', 'match': 'Cheese'},
  ],
});

/// One question about the milk and one new line.
final oneMatcher = jsonEncode({
  'matches': [
    {'index': 0, 'evidence': 'MLEKO', 'match': null},
  ],
});

/// A list service whose trip writes can fail or wait.
class FlakyListService extends InMemoryListService {
  bool fail = false;
  Completer<void>? gate;

  Future<Result<void>> _guard(Future<Result<void>> Function() run) async {
    await gate?.future;
    if (fail) return const Failure('offline');
    return run();
  }

  @override
  Future<Result<void>> createTrip(Trip trip) =>
      _guard(() => super.createTrip(trip));

  @override
  Future<Result<void>> updateTripMarks(Trip trip) =>
      _guard(() => super.updateTripMarks(trip));
}

Future<Rig> openReview(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool dark = false,
  String? reading,
  String? matcher,
  Future<void> Function(Rig rig)? before,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final rig = await openShop(
    tester,
    script: (call) => receiptReply(
      call,
      reading ?? manyLines,
      matcher: matcher ?? (reading == null ? manyMatcher : null),
    ),
    overrides: overrides,
  );
  if (dark) {
    await rig.container
        .read(settingsProvider.notifier)
        .setTheme(ThemeChoice.dark);
    await tester.pumpAndSettle();
  }
  await before?.call(rig);
  await tester.pumpAndSettle();
  await tapScan(tester);
  await shoot(tester);
  await readNow(tester);
  return rig;
}

Future<void> markFor(Rig rig, String user, List<String> ids) async {
  await rig.container
      .read(listRepositoryProvider)
      .setMarks(ids, user, marked: true);
}

Future<void> tapKey(WidgetTester tester, Object key) async {
  await tester.tap(find.byKey(key is String ? Key(key) : key as Key));
  await tester.pumpAndSettle();
}

PlainButton button(WidgetTester tester, String key) =>
    tester.widget<PlainButton>(find.byKey(Key(key)));

bool raised(WidgetTester tester, String key) => button(tester, key).raised;

bool buttonOn(WidgetTester tester, String key) =>
    button(tester, key).onPressed != null;

String labelOf(WidgetTester tester, String key) => tester
    .widget<Text>(
      find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
    )
    .data!;

bool markOn(WidgetTester tester) =>
    tester
        .widget<FilledButton>(find.byKey(const Key('markReceipt')))
        .onPressed !=
    null;

String markLabel(WidgetTester tester) => tester
    .widget<Text>(
      find
          .descendant(
            of: find.byKey(const Key('markReceipt')),
            matching: find.byType(Text),
          )
          .first,
    )
    .data!;

String countOf(WidgetTester tester, String group) =>
    tester.widget<Text>(find.byKey(Key('count-$group'))).data!;

Finder inside(String key, IconData icon) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byIcon(icon));

bool ticked(WidgetTester tester, String id) =>
    inside('check-$id', Icons.check).evaluate().isNotEmpty;

ReceiptReview reviewOf(Rig rig) => rig.container.read(receiptReviewProvider)!;

Future<void> next(WidgetTester tester) => tapKey(tester, 'next');

void main() {
  // The shipped look; the other tests are pinned to design 1.
  setUp(() {
    defaultStyleVariant = StyleVariant.d7;
    addTearDown(() => defaultStyleVariant = StyleVariant.d1);
  });

  group('screen 1, the questions', () {
    testWidgets('opens first, one accent dot, every question shows its line', (
      tester,
    ) async {
      await openReview(tester);
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      expect(find.text('CHECK 3 ITEMS'), findsOneWidget);
      expect(find.byType(AccentDot), findsOneWidget);
      for (final (id, raw, name) in [
        ('r0', 'MLEKO', 'Milk'),
        ('r1', 'CHLEB', 'Bread'),
        ('r2', 'JAJA', 'Eggs'),
      ]) {
        expect(
          tester.widget<Text>(find.byKey(ValueKey('printed-$id'))).data,
          raw,
        );
        expect(find.text('Is this your $name?'), findsOneWidget);
        expect(labelOf(tester, 'other-$id'), 'No, other');
        expect(labelOf(tester, 'yes-$id'), 'Yes');
        expect(raised(tester, 'other-$id'), isFalse);
        expect(raised(tester, 'yes-$id'), isFalse);
      }
      // The sure line and the new ones are not asked about.
      expect(find.text('Is this your Cheese?'), findsNothing);
      expect(buttonOn(tester, 'allYes'), isTrue);
      expect(buttonOn(tester, 'next'), isTrue);
    });

    testWidgets('an answer stays visible and can be changed', (tester) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'yes-r0');
      expect(raised(tester, 'yes-r0'), isTrue);
      expect(raised(tester, 'other-r0'), isFalse);
      expect(reviewOf(rig).answerOf('r0'), ReviewAnswer.yes);

      // Change it: another product.
      await tapKey(tester, 'other-r0');
      await tapKey(tester, const ValueKey('pick-seed8'));
      expect(labelOf(tester, 'other-r0'), 'Other: Kefir');
      expect(raised(tester, 'other-r0'), isTrue);
      expect(raised(tester, 'yes-r0'), isFalse);
      expect(reviewOf(rig).found.first.name, 'Kefir');

      // And back to yes; the list of questions never shrinks.
      await tapKey(tester, 'yes-r0');
      expect(labelOf(tester, 'other-r0'), 'No, other');
      expect(raised(tester, 'yes-r0'), isTrue);
      expect(find.text('CHECK 3 ITEMS'), findsOneWidget);
      expect(find.byKey(const ValueKey('question-r0')), findsOneWidget);
    });

    testWidgets('the picker: planned first, no taken or partner products, last '
        '"None of these"', (tester) async {
      final rig = await openReview(
        tester,
        before: (rig) => markFor(rig, 'partner', ['seed7']),
      );
      await tapKey(tester, 'other-r0');
      double y(String id) =>
          tester.getTopLeft(find.byKey(ValueKey('pick-$id'))).dy;
      // Planned: Milk (the guess itself), Buns, Salad, Frozen vegetables; then the rest.
      expect(y('seed0'), lessThan(y('seed3')));
      expect(y('seed3'), lessThan(y('seed4')));
      expect(y('seed4'), lessThan(y('seed5')));
      expect(y('seed5'), lessThan(y('seed8')));
      // Taken by other lines (Bread, Eggs, Cheese) and marked by the partner (Butter).
      for (final id in ['seed1', 'seed2', 'seed6', 'seed7']) {
        expect(find.byKey(ValueKey('pick-$id')), findsNothing);
      }
      expect(
        tester.getTopLeft(find.byKey(const Key('pickNone'))).dy,
        greaterThan(y('seed8')),
      );
      expect(reviewOf(rig).pickableFor('r0').map((p) => p.id).take(4), [
        'seed0',
        'seed3',
        'seed4',
        'seed5',
      ]);
      // Search.
      await tester.enterText(find.byKey(const Key('pickerSearch')), 'kef');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pick-seed8')), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-seed3')), findsNothing);
    });

    testWidgets('picking the guess itself is "Yes"; "None of these" is "Not on '
        'the list"', (tester) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'other-r0');
      await tapKey(tester, const ValueKey('pick-seed0'));
      expect(reviewOf(rig).answerOf('r0'), ReviewAnswer.yes);
      expect(raised(tester, 'yes-r0'), isTrue);

      await tapKey(tester, 'other-r1');
      await tapKey(tester, 'pickNone');
      expect(reviewOf(rig).answerOf('r1'), ReviewAnswer.notOnList);
      expect(labelOf(tester, 'other-r1'), 'Not on the list');
      expect(raised(tester, 'other-r1'), isTrue);
      expect(raised(tester, 'yes-r1'), isFalse);
      // It stays a question, and the line is not ticked on the next screen.
      expect(find.byKey(const ValueKey('question-r1')), findsOneWidget);
      await next(tester);
      expect(ticked(tester, 'r1'), isFalse);
    });

    testWidgets('the picker adds a typed name as a new product', (
      tester,
    ) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'other-r1');
      expect(find.byKey(const Key('pickAdd')), findsNothing);
      // A name of the list is no new product.
      await tester.enterText(find.byKey(const Key('pickerSearch')), 'eggs');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pickAdd')), findsNothing);
      await tester.enterText(find.byKey(const Key('pickerSearch')), 'Halva');
      await tester.pumpAndSettle();
      expect(find.text('Add "Halva"'), findsOneWidget);
      await tapKey(tester, const Key('pickAdd'));
      expect(reviewOf(rig).answerOf('r1'), const ReviewAnswer.newName('Halva'));
      expect(labelOf(tester, 'other-r1'), 'Other: Halva');
      await next(tester);
      expect(reviewOf(rig).row('r1')!.isNew, isTrue);
      expect(reviewOf(rig).row('r1')!.checked, isTrue);
    });

    testWidgets('All yes: off with fewer than two open, keeps other answers', (
      tester,
    ) async {
      final rig = await openReview(tester);
      expect(buttonOn(tester, 'allYes'), isTrue);
      await tapKey(tester, 'other-r0');
      await tapKey(tester, const ValueKey('pick-seed8'));
      await tapKey(tester, 'allYes');
      final review = reviewOf(rig);
      expect(review.answerOf('r0').kind, AnswerKind.other);
      expect(review.answerOf('r1'), ReviewAnswer.yes);
      expect(review.answerOf('r2'), ReviewAnswer.yes);
      // Nothing is open any more: screen 2 opens; back there, the button is off.
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(buttonOn(tester, 'allYes'), isFalse);
      expect(find.byKey(const Key('allYes')), findsOneWidget);
    });

    testWidgets('the last open answer opens screen 2 at once; a changed answer '
        'after back stays', (tester) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'yes-r0');
      await tapKey(tester, 'other-r1');
      await tapKey(tester, 'pickNone');
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      await tapKey(tester, 'yes-r2');
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      await tapKey(tester, 'yes-r1');
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      expect(reviewOf(rig).answerOf('r1'), ReviewAnswer.yes);
    });

    testWidgets('All yes goes off as the open questions run out', (
      tester,
    ) async {
      await openReview(tester);
      await tapKey(tester, 'yes-r0');
      expect(buttonOn(tester, 'allYes'), isTrue); // two open
      await tapKey(tester, 'yes-r1');
      expect(buttonOn(tester, 'allYes'), isFalse); // one open
    });

    testWidgets('Next is always on and shows screen 2 with nothing answered', (
      tester,
    ) async {
      final rig = await openReview(tester);
      expect(buttonOn(tester, 'next'), isTrue);
      await next(tester);
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(find.byKey(const Key('questionsPage')), findsNothing);
      expect(reviewOf(rig).openQuestions, 3);
      expect(ticked(tester, 'r0'), isFalse);
      expect(ticked(tester, 'r3'), isTrue);
    });

    testWidgets('no question: screen 2 opens first', (tester) async {
      await openReview(tester, reading: defaultAnswer);
      expect(find.byKey(const Key('questionsPage')), findsNothing);
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(find.text('FOUND ON THE RECEIPT'), findsOneWidget);
    });

    testWidgets('back asks "Leave without marking?"; Cancel stays, Leave drops '
        'the review', (tester) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'yes-r0');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('problemTitle'))).data,
        'Leave without marking?',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      expect(raised(tester, 'yes-r0'), isTrue);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'problemAction');
      expect(find.byKey(const Key('questionsPage')), findsNothing);
      expect(find.byKey(const Key('scanReceipt')), findsOneWidget);
      expect(rig.container.read(receiptReviewProvider), isNull);
      expect(rig.container.read(receiptScanProvider.notifier).photos, isEmpty);
      final s = rig.container.read(listViewModelProvider).requireValue;
      expect(s.trips.where((t) => t.userId == s.userId), isEmpty);
    });
  });

  group('screen 2, found on the receipt', () {
    testWidgets('"Known products" is open, "New products" is closed', (
      tester,
    ) async {
      await openReview(tester);
      await next(tester);
      expect(find.text('FOUND ON THE RECEIPT'), findsOneWidget);
      expect(find.text('Known products'), findsOneWidget);
      expect(find.text('New products'), findsOneWidget);
      for (final id in ['r0', 'r1', 'r2', 'r3']) {
        expect(find.byKey(ValueKey('row-$id')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('row-r4')), findsNothing);
      expect(countOf(tester, 'fromList'), '1 of 4');
      expect(countOf(tester, 'notFromList'), '0 of 2');
      await tapKey(tester, const ValueKey('groupOpen-notFromList'));
      expect(find.byKey(const ValueKey('row-r4')), findsOneWidget);
      expect(find.byKey(const ValueKey('row-r5')), findsOneWidget);
      await tapKey(tester, const ValueKey('groupOpen-fromList'));
      expect(find.byKey(const ValueKey('row-r0')), findsNothing);
      // Opening and closing changes no tick.
      expect(countOf(tester, 'fromList'), '1 of 4');
    });

    testWidgets('a row shows the name, the printed line and the amount', (
      tester,
    ) async {
      await openReview(
        tester,
        reading: jsonEncode({
          'store': 'Auchan',
          'currency': 'PLN',
          'lines': [
            {
              'raw': 'MLEKO 2x',
              'kind': 'item',
              'evidence': 'MLEKO 2x',
              'meaning': 'mleko = milk',
              'match': 'Milk',
              'confidence': 'high',
              'count': 2,
              'price': '7,00',
            },
          ],
        }),
      );
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('name-r0'))).data,
        'Milk',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('printed-r0'))).data,
        'MLEKO 2x',
      );
      expect(find.byKey(const ValueKey('amount-r0')), findsOneWidget);
      // The tick and the name are in the same row.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('row-r0')),
          matching: find.byKey(const Key('check-r0')),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the group checkbox is tri-state and acts on the rows', (
      tester,
    ) async {
      final rig = await openReview(tester);
      await next(tester);
      // One of four: "some".
      expect(inside('groupTick-fromList', Icons.remove), findsOneWidget);
      expect(markLabel(tester), 'Mark as bought: 1');
      // Not all ticked: a tap ticks all.
      await tapKey(tester, const Key('groupTick-fromList'));
      expect(countOf(tester, 'fromList'), '4');
      expect(inside('groupTick-fromList', Icons.check), findsOneWidget);
      expect(markLabel(tester), 'Mark as bought: 4');
      for (final id in ['r0', 'r1', 'r2', 'r3']) {
        expect(ticked(tester, id), isTrue);
      }
      expect(reviewOf(rig).groupTick(ReviewGroup.fromList), GroupTick.all);
      // All ticked: a tap unticks all.
      await tapKey(tester, const Key('groupTick-fromList'));
      expect(countOf(tester, 'fromList'), '0 of 4');
      expect(inside('groupTick-fromList', Icons.check), findsNothing);
      expect(inside('groupTick-fromList', Icons.remove), findsNothing);
      expect(markLabel(tester), 'Nothing to mark');
      // The other group is separate.
      await tapKey(tester, const Key('groupTick-notFromList'));
      expect(countOf(tester, 'notFromList'), '2');
      expect(markLabel(tester), 'Mark as bought: 2');
    });

    testWidgets('a whole row toggles; a new line has no "new" tag', (
      tester,
    ) async {
      await openReview(tester);
      await next(tester);
      await tapKey(tester, const ValueKey('groupOpen-notFromList'));
      expect(find.text('new'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('name-r4')));
      await tester.pumpAndSettle();
      expect(ticked(tester, 'r4'), isTrue);
      expect(find.text('new'), findsNothing);
      expect(countOf(tester, 'notFromList'), '1 of 2');
      expect(markLabel(tester), 'Mark as bought: 2');
      expect(inside('groupTick-notFromList', Icons.remove), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('printed-r4')));
      await tester.pumpAndSettle();
      expect(ticked(tester, 'r4'), isFalse);
      expect(find.text('new'), findsNothing);
    });

    testWidgets('ticking a question line says yes; a line answered "not on the '
        'list" becomes a new line', (tester) async {
      final rig = await openReview(tester);
      await next(tester);
      await tester.tap(find.byKey(const ValueKey('name-r0')));
      await tester.pumpAndSettle();
      expect(reviewOf(rig).answerOf('r0'), ReviewAnswer.yes);
      expect(countOf(tester, 'fromList'), '2 of 4');
      expect(markLabel(tester), 'Mark as bought: 2');
      // Back to screen 1: the answer is kept and shows.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      expect(raised(tester, 'yes-r0'), isTrue);
      await tapKey(tester, 'other-r1');
      await tapKey(tester, 'pickNone');
      await next(tester);
      // "None of these" made it a new line: not under the rejected name, and a tick
      // adds it as new instead of saying yes.
      final r1 = reviewOf(rig).row('r1')!;
      expect(r1.isNew, isTrue);
      expect(reviewOf(rig).found.any((r) => r.id == 'r1'), isFalse);
      await tapKey(tester, const ValueKey('groupOpen-notFromList'));
      await tester.tap(find.byKey(const ValueKey('name-r1')));
      await tester.pumpAndSettle();
      expect(reviewOf(rig).answerOf('r1'), ReviewAnswer.notOnList);
      expect(ticked(tester, 'r1'), isTrue);
    });

    testWidgets('my earlier mark and the partner\'s are not shown or counted; '
        'mine still takes the price', (tester) async {
      final rig = await openReview(
        tester,
        before: (rig) async {
          await markFor(rig, rig.container.read(currentUserIdProvider), [
            'seed6',
          ]);
          await markFor(rig, 'partner', ['seed2']);
        },
      );
      // The partner's Eggs is no question.
      expect(find.text('CHECK 2 ITEMS'), findsOneWidget);
      expect(find.text('Is this your Eggs?'), findsNothing);
      await next(tester);
      expect(find.text('FOUND ON THE RECEIPT'), findsOneWidget);
      expect(find.byKey(const ValueKey('row-r2')), findsNothing);
      expect(find.byKey(const ValueKey('row-r3')), findsNothing);
      expect(countOf(tester, 'fromList'), '0 of 2');
      await tapKey(tester, const Key('groupTick-fromList'));
      expect(countOf(tester, 'fromList'), '2');
      await tapKey(tester, const Key('groupTick-fromList'));
      await tester.tap(find.byKey(const ValueKey('name-r0')));
      await tester.pumpAndSettle();
      expect(markLabel(tester), 'Mark as bought: 1');
      await tapKey(tester, 'markReceipt');
      expect(find.text('Marked: 1'), findsOneWidget);
      final s = rig.container.read(listViewModelProvider).requireValue;
      final trip = s.trips.firstWhere((t) => t.userId == s.userId);
      expect(
        trip.marks.map((m) => m.productId),
        unorderedEquals(['seed6', 'seed0']),
      );
      expect(
        trip.marks.firstWhere((m) => m.productId == 'seed6').price,
        isNotNull,
      );
    });

    testWidgets(
      'everything already mine: "Already marked as bought", the button '
      'closes, no toast, prices attached',
      (tester) async {
        final rig = await openReview(
          tester,
          reading: jsonEncode({
            'currency': 'PLN',
            'lines': [
              {
                'raw': 'SER',
                'kind': 'item',
                'evidence': 'SER',
                'meaning': 'SER = Cheese',
                'match': 'Cheese',
                'confidence': 'high',
                'price': '9,00',
              },
            ],
          }),
          matcher: jsonEncode({
            'matches': [
              {'index': 0, 'evidence': 'SER', 'match': 'Cheese'},
            ],
          }),
          before: (rig) => markFor(
            rig,
            rig.container.read(currentUserIdProvider),
            ['seed6'],
          ),
        );
        expect(find.byKey(const Key('summaryPage')), findsOneWidget);
        expect(find.text('ALREADY MARKED AS BOUGHT'), findsOneWidget);
        expect(find.text('Known products'), findsNothing);
        expect(markLabel(tester), 'Nothing to mark');
        expect(find.byType(AccentDot), findsNothing);
        await tapKey(tester, 'markReceipt');
        expect(find.byKey(const Key('summaryPage')), findsNothing);
        expect(find.textContaining('Marked'), findsNothing);
        final s = rig.container.read(listViewModelProvider).requireValue;
        final mark = s.trips
            .firstWhere((t) => t.userId == s.userId)
            .marks
            .single;
        expect(mark.productId, 'seed6');
        expect(mark.price, isNotNull);
      },
    );

    testWidgets('long press on a new line renames it', (tester) async {
      final rig = await openReview(tester);
      await next(tester);
      await tapKey(tester, const ValueKey('groupOpen-notFromList'));
      await tester.longPress(find.byKey(const ValueKey('name-r4')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Tomato juice');
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Tomato juice'), findsOneWidget);
      expect(reviewOf(rig).fresh.first.name, 'Tomato juice');
      // A long press on a line from the list renames nothing.
      await tester.longPress(find.byKey(const ValueKey('name-r3')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('an empty group is not shown; a single group is open', (
      tester,
    ) async {
      // Only new lines: one group, open.
      await openReview(
        tester,
        reading: jsonEncode({
          'currency': 'PLN',
          'total': '30,00',
          'lines': [
            {'raw': 'KOMIN', 'kind': 'item', 'name': 'Komin', 'price': '25,00'},
            {'raw': 'SOK', 'kind': 'item', 'name': 'Juice', 'price': '5,00'},
          ],
        }),
        matcher: jsonEncode({'matches': []}),
      );
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(find.text('Known products'), findsNothing);
      expect(find.byKey(const ValueKey('groupOpen-fromList')), findsNothing);
      expect(find.text('New products'), findsOneWidget);
      expect(find.byKey(const ValueKey('row-r0')), findsOneWidget);
      expect(find.byKey(const ValueKey('row-r1')), findsOneWidget);
    });

    testWidgets('only known products: no group header, the rows stand alone', (
      tester,
    ) async {
      await openReview(
        tester,
        reading: jsonEncode({
          'currency': 'PLN',
          'total': '3,50',
          'lines': [
            {
              'raw': 'MLEKO',
              'kind': 'item',
              'evidence': 'MLEKO',
              'meaning': 'MLEKO = Milk',
              'match': 'Milk',
              'confidence': 'high',
              'price': '3,50',
            },
          ],
        }),
        matcher: jsonEncode({
          'matches': [
            {'index': 0, 'evidence': 'MLEKO', 'match': 'Milk'},
          ],
        }),
      );
      expect(find.text('Known products'), findsNothing);
      expect(find.byKey(const ValueKey('group-fromList')), findsNothing);
      expect(find.text('New products'), findsNothing);
      expect(find.byKey(const ValueKey('row-r0')), findsOneWidget);
      // The row still toggles.
      await tester.tap(find.byKey(const ValueKey('name-r0')));
      await tester.pumpAndSettle();
      expect(markLabel(tester), 'Nothing to mark');
    });

    testWidgets('the button says what is written: N, one dot; "Nothing to '
        'mark" is on, no dot', (tester) async {
      final rig = await openReview(
        tester,
        reading: defaultAnswer,
        matcher: oneMatcher,
      );
      // Milk is a question, nothing is ticked.
      await next(tester);
      expect(markLabel(tester), 'Nothing to mark');
      expect(markOn(tester), isTrue);
      expect(find.byType(AccentDot), findsNothing);
      await tester.tap(find.byKey(const ValueKey('name-r0')));
      await tester.pumpAndSettle();
      expect(markLabel(tester), 'Mark as bought: 1');
      expect(markOn(tester), isTrue);
      expect(find.byType(AccentDot), findsOneWidget);
      expect(reviewOf(rig).checkedCount, 1);
    });

    testWidgets('"Nothing to mark" closes the review without marking and '
        'without a dialog', (tester) async {
      final rig = await openReview(
        tester,
        reading: defaultAnswer,
        matcher: oneMatcher,
      );
      await next(tester);
      await tapKey(tester, 'markReceipt');
      expect(find.byKey(const Key('summaryPage')), findsNothing);
      expect(find.text('Leave without marking?'), findsNothing);
      final s = rig.container.read(listViewModelProvider).requireValue;
      expect(
        s.trips.where((t) => t.userId == s.userId && t.marks.isNotEmpty),
        isEmpty,
      );
    });

    testWidgets('Mark writes exactly N, closes, and the toast says N', (
      tester,
    ) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'yes-r0');
      await next(tester);
      await tapKey(tester, const ValueKey('groupOpen-notFromList'));
      await tester.tap(find.byKey(const ValueKey('name-r4')));
      await tester.pumpAndSettle();
      expect(markLabel(tester), 'Mark as bought: 3'); // Milk, Cheese, Komin
      expect(find.text('New products go to the list'), findsOneWidget);
      await tapKey(tester, 'markReceipt');
      expect(find.byKey(const Key('summaryPage')), findsNothing);
      expect(find.text('Marked: 3'), findsOneWidget);
      final s = rig.container.read(listViewModelProvider).requireValue;
      final trip = s.trips.firstWhere((t) => t.userId == s.userId);
      expect(trip.marks.length, 3);
      expect(s.products.any((p) => p.name == 'Komin'), isTrue);
      expect(s.products.any((p) => p.name == 'Juice'), isFalse);
      expect(trip.receipts.single.store, 'Auchan');
      expect(rig.container.read(receiptReviewProvider), isNull);
      expect(rig.container.read(receiptScanProvider.notifier).photos, isEmpty);
    });

    testWidgets('the answers teach, a plain tick does not', (tester) async {
      final rig = await openReview(tester);
      await tapKey(tester, 'yes-r0');
      await tapKey(tester, 'other-r1');
      await tapKey(tester, 'pickNone');
      await next(tester);
      await tapKey(tester, 'markReceipt');
      final learned = await rig.container
          .read(receiptAliasRepositoryProvider)
          .load(rig.container.read(activeGroupIdProvider)!);
      expect(learned[printedKey('MLEKO')], isNotNull);
      expect(learned.containsKey(printedKey('JAJA')), isFalse);
    });

    testWidgets('back goes to screen 1 with the answers; without questions it '
        'asks to leave', (tester) async {
      await openReview(tester);
      await tapKey(tester, 'yes-r2');
      await next(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
      expect(find.byKey(const Key('problemTitle')), findsNothing);
      expect(raised(tester, 'yes-r2'), isTrue);
      expect(labelOf(tester, 'other-r2'), 'No, other');
    });

    testWidgets('no questions: back asks, Cancel stays', (tester) async {
      await openReview(tester, reading: defaultAnswer);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('problemTitle')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
    });

    testWidgets('a failed write keeps the screen; Try again writes', (
      tester,
    ) async {
      final service = FlakyListService()..fail = true;
      final rig = await openReview(
        tester,
        overrides: [inMemoryListServiceProvider.overrideWithValue(service)],
      );
      await next(tester);
      await tapKey(tester, 'markReceipt');
      expect(
        tester.widget<Text>(find.byKey(const Key('problemTitle'))).data,
        "Couldn't mark",
      );
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('problemAction')),
                matching: find.byType(Text),
              ),
            )
            .data,
        'Try again',
      );
      // Cancel: still here, the button works again.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(markOn(tester), isTrue);
      expect(find.text('Marked: 1'), findsNothing);
      // The dialog is the only notice: no general "Couldn't save" toast on top.
      expect(find.text("Couldn't save, try again"), findsNothing);
      // Again, then the connection is back.
      await tapKey(tester, 'markReceipt');
      service.fail = false;
      await tapKey(tester, 'problemAction');
      expect(find.byKey(const Key('summaryPage')), findsNothing);
      expect(find.text('Marked: 1'), findsOneWidget);
      final s = rig.container.read(listViewModelProvider).requireValue;
      expect(s.trips.firstWhere((t) => t.userId == s.userId).marks.length, 1);
    });

    testWidgets('while it writes, back is blocked and the button is off', (
      tester,
    ) async {
      final service = FlakyListService()..gate = Completer<void>();
      await openReview(
        tester,
        overrides: [inMemoryListServiceProvider.overrideWithValue(service)],
      );
      await next(tester);
      await tester.tap(find.byKey(const Key('markReceipt')));
      await tester.pump();
      await tester.pageBack();
      await tester.pump();
      expect(find.byKey(const Key('problemTitle')), findsNothing);
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(markOn(tester), isFalse);
      expect(find.byType(AccentDot), findsNothing);
      service.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsNothing);
      expect(find.text('Marked: 1'), findsOneWidget);
    });

    testWidgets('the photos of the receipt open for checking', (tester) async {
      await openReview(tester);
      await tapKey(tester, 'viewReceipt');
      expect(find.byKey(const Key('receiptPhotos')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('questionsPage')), findsOneWidget);
    });
  });

  group('layout', () {
    for (final size in [const Size(360, 640), const Size(412, 915)]) {
      for (final dark in [false, true]) {
        testWidgets('no overflow at ${size.width.toInt()}x'
            '${size.height.toInt()}, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          await openReview(
            tester,
            size: size,
            dark: dark,
            before: (rig) => markFor(rig, 'partner', ['seed7']),
          );
          expect(tester.takeException(), isNull);
          await tapKey(tester, 'other-r0');
          expect(tester.takeException(), isNull);
          await tapKey(tester, const ValueKey('pick-seed8'));
          expect(tester.takeException(), isNull);
          await next(tester);
          expect(tester.takeException(), isNull);
          await tapKey(tester, const ValueKey('groupOpen-notFromList'));
          expect(tester.takeException(), isNull);
          await tapKey(tester, const Key('groupTick-fromList'));
          expect(tester.takeException(), isNull);
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('problemTitle')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
