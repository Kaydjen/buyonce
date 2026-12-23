import 'package:buyonce/data/services/camera_permission.dart';
import 'package:buyonce/data/services/receipt_camera.dart';
import 'package:buyonce/data/repositories/receipt_alias_repository.dart';
import 'package:buyonce/data/services/microphone_permission.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/capture.dart';
import 'package:buyonce/domain/models/gemini_outcome.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/receipt_matching.dart';
import 'package:buyonce/presentation/capture/new_product_card.dart';
import 'package:buyonce/presentation/view_models/capture/capture_context.dart';
import 'package:buyonce/presentation/view_models/capture/voice_view_model.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_state.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:buyonce/presentation/view_models/session/session.dart';
import 'package:buyonce/presentation/home/home_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_rig.dart';

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _Products extends ListViewModel {
  @override
  Future<ListState> build() async => const ListState(
    products: [
      Product(id: 'a', groupId: 'g', name: 'Rare', position: 1),
      Product(id: 'b', groupId: 'g', name: 'Often', position: 2, usage: 9),
      Product(
        id: 'c',
        groupId: 'g',
        name: 'Wanted',
        position: 3,
        planned: true,
      ),
      Product(id: 'd', groupId: 'g', name: 'Sometimes', position: 4, usage: 3),
    ],
  );
}

void main() {
  testWidgets('one product: its names, a typed one, and Add to plan', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(
        capture([
          line(
            'Oat milk',
            names: ['Oat milk', 'Oat drink'],
            amount: const Amount(count: 2),
          ),
        ]),
      ),
    );
    await rig.open(tester);
    await rig.say(tester);
    expect(find.text('Choose name'), findsOneWidget);
    expect(find.text('2 pcs'), findsOneWidget);
    await _tap(tester, find.textContaining('Oat drink'));
    await _tap(tester, find.text('Enter my own'));
    await tester.enterText(find.byType(TextField), 'Oat cream');
    await _tap(tester, find.text('Save'));
    await _tap(tester, find.text('Add to plan'));

    final added = (await rig.product('Oat cream'))!;
    expect(added.planned, isTrue);
    expect(added.need.count, 2);
    expect(find.text('Choose name'), findsNothing);
    rig.container.read(homeNoticeProvider.notifier).hide();
  });

  testWidgets('several: swipes move rows, Undo takes the added ones back', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(capture([line('Quinoa'), line('Tofu'), line('Leek')])),
    );
    await rig.open(tester);
    await rig.say(tester);
    expect(find.text('Found 3'), findsOneWidget);
    expect(find.text('Selected · 3'), findsOneWidget);
    expect(find.text('Swipe left to skip'), findsOneWidget);

    await tester.drag(find.textContaining('Tofu'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('skippedCard')),
        matching: find.textContaining('Tofu'),
      ),
      findsOneWidget,
    );
    expect(find.text('Add 2 to plan'), findsOneWidget);

    await _tap(tester, find.text('Add 2 to plan'));
    expect((await rig.product('Quinoa'))!.planned, isTrue);
    expect(await rig.product('Tofu'), isNull);

    final notice = rig.container.read(homeNoticeProvider)!;
    expect(notice.text, contains('2'));
    rig.container.read(homeNoticeProvider.notifier).act();
    await tester.pumpAndSettle();
    expect(await rig.product('Quinoa'), isNull);
    expect(await rig.product('Leek'), isNull);
  });

  testWidgets(
    'a receipt takes what it is sure of and asks about the doubtful',
    (tester) async {
      final rig = CaptureRig();
      rig.reading.answers.add(
        CaptureRead(
          capture(kind: CaptureKind.receipt, [
            line('Milk', match: 'Milk', trust: CaptureTrust.known),
            line(
              'Loaf',
              match: 'Bread',
              trust: CaptureTrust.question,
              printed: 'BREAD 500',
            ),
            line('Komin'),
          ]),
        ),
      );
      await rig.open(tester);
      await rig.say(tester);
      expect(find.text('Selected · 1'), findsOneWidget);
      expect(find.text('Is this your Bread?'), findsOneWidget);

      // "Select all" leaves the open question where it is.
      await _tap(tester, find.text('Select all'));
      expect(find.text('Selected · 2'), findsOneWidget);
      expect(find.text('Is this your Bread?'), findsOneWidget);

      await _tap(tester, find.text('Yes'));
      expect(find.text('Selected · 3'), findsOneWidget);
      await _tap(tester, find.text('Mark 3 as bought'));
      expect((await rig.product('Bread'))!.planned, isTrue);
      expect(await rig.product('Loaf'), isNull);
      // The confirmed pair is remembered for the group.
      final aliases = await rig.container
          .read(receiptAliasRepositoryProvider)
          .load(rig.container.read(activeGroupIdProvider)!);
      expect(aliases, {
        printedKey('BREAD 500'): (await rig.product('Bread'))!.id,
      });
      rig.container.read(homeNoticeProvider.notifier).hide();
    },
  );

  testWidgets('what the partner marked is a locked row', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(capture([line('Milk'), line('Quinoa')])),
    );
    await rig.open(tester);
    final repo = rig.container.read(listRepositoryProvider);
    await repo.toggleMark((await rig.product('Milk'))!.id, 'partner');
    await tester.pumpAndSettle();
    await rig.say(tester);

    expect(find.textContaining('Bought by'), findsOneWidget);
    expect(find.text('Add 1 to plan'), findsOneWidget);
    await tester.drag(find.textContaining('Milk'), const Offset(200, 0));
    await tester.pumpAndSettle();
    await _tap(tester, find.textContaining('Milk'));
    expect(find.text('Choose name'), findsNothing);
    expect(find.text('Add 1 to plan'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Close'));
    expect(await rig.product('Quinoa'), isNull);
  });

  testWidgets('silence and a short tap are "Nothing heard" without a request', (
    tester,
  ) async {
    final rig = CaptureRig();
    await rig.open(tester);
    await rig.say(tester, level: 0.05);
    expect(find.text('Nothing heard'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Cancel recording'));
    await rig.say(tester, time: const Duration(milliseconds: 200));
    expect(find.text('Nothing heard'), findsOneWidget);
    expect(rig.reading.voices, 0);
  });

  testWidgets('offline keeps the recording and sends it again', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.addAll([
      const CaptureOffline(transcript: 'milk and tofu'),
      CaptureRead(capture([line('Tofu')])),
    ]);
    await rig.open(tester);
    await rig.say(tester);
    expect(find.text('No connection'), findsOneWidget);
    await _tap(tester, find.text('Try again'));
    expect(rig.recorder.started, 1);
    expect(rig.reading.sentTranscripts, [null, 'milk and tofu']);
    expect(rig.reading.sentAudio.last, rig.reading.sentAudio.first);
    expect(find.text('Choose name'), findsOneWidget);
  });

  testWidgets('a limit says how long to wait', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      const CaptureLimited(
        AiProvider.groq,
        LimitScope.minute,
        Duration(seconds: 30),
      ),
    );
    await rig.open(tester);
    await rig.say(tester);
    expect(find.textContaining('30'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(find.text('Couldn’t recognize the recording'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('no key asks for one', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.add(const CaptureNoKey(AiProvider.groq));
    await rig.open(tester);
    await rig.say(tester);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a refused microphone says so and records nothing', (
    tester,
  ) async {
    final rig = CaptureRig(
      microphonePermission: MicrophonePermission.permanentlyDenied,
    );
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureMic')));
    await _tap(tester, find.text('Allow access'));
    expect(rig.microphone.settingsOpened, 1);
    expect(rig.recorder.started, 0);
  });

  testWidgets('the app going away ends the recording and reads it', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(CaptureRead(capture([line('Tofu')])));
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureMic')));
    rig.recorder.hear(0.8);
    await tester.pump(const Duration(seconds: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(rig.reading.voices, 1);
    expect(find.text('Choose name'), findsOneWidget);
  });

  testWidgets('a recording stops by itself after a minute', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.add(CaptureRead(capture([line('Tofu')])));
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureMic')));
    rig.recorder.hear(0.8);
    await tester.pump(VoiceViewModel.maxLength + VoiceViewModel.tick);
    await tester.pumpAndSettle();
    expect(rig.recorder.stopped, 1);
    expect(find.text('Choose name'), findsOneWidget);
  });

  testWidgets('a group switch drops the recording and the result', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(CaptureRead(capture([line('Tofu')])));
    await rig.open(tester);
    await rig.say(tester);
    expect(find.text('Choose name'), findsOneWidget);
    rig.container.read(selectedGroupIdProvider.notifier).select('mom');
    await tester.pumpAndSettle();
    expect(find.text('Choose name'), findsNothing);
    expect(await rig.product('Tofu'), isNull);

    await _tap(tester, find.byKey(const Key('captureMic')));
    rig.container.read(selectedGroupIdProvider.notifier).select('work');
    await tester.pumpAndSettle();
    expect(rig.recorder.discarded, 1);
    expect(find.bySemanticsLabel('Cancel recording'), findsNothing);
  });

  testWidgets('New product: what is found goes to the catalog only', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(capture([line('Quinoa'), line('Milk'), line('Tofu')])),
    );
    await rig.open(tester);
    showNewProductCard(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Add'));
    expect(find.text('Enter a name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Kimchi');
    await _tap(tester, find.bySemanticsLabel('Microphone').last);
    rig.recorder.hear(0.8);
    await tester.pump(const Duration(seconds: 1));

    // Giving up leads back to the card with the typed name.
    await _tap(tester, find.bySemanticsLabel('Cancel recording'));
    expect(find.text('Kimchi'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Microphone').last);
    rig.recorder.hear(0.8);
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.byKey(const Key('captureMic')));

    expect(find.text('In the list'), findsOneWidget);
    expect(find.text('Add to plan'), findsNothing);
    await _tap(tester, find.text('Add 2'));
    expect((await rig.product('Quinoa'))!.planned, isFalse);
    expect((await rig.product('Tofu'))!.planned, isFalse);
    expect(rig.container.read(homeNoticeProvider)!.text, contains('2'));
    rig.container.read(homeNoticeProvider.notifier).hide();
  });

  testWidgets('camera: one photo, retake, offline keeps the photo', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.addAll([
      const CaptureOffline(),
      CaptureRead(capture(kind: CaptureKind.items, [line('Tofu')])),
    ]);
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureCamera')));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await _tap(tester, find.text('Retake'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await _tap(tester, find.text('Recognize'));
    expect(find.text('No connection'), findsOneWidget);
    await _tap(tester, find.text('Try again'));
    expect(rig.reading.photos, 2);
    expect(rig.camera.taken, 2);
    expect(find.text('Choose name'), findsOneWidget);
  });

  testWidgets('a receipt with no lines is the photo error', (tester) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(capture(kind: CaptureKind.receipt, const [])),
    );
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureCamera')));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await _tap(tester, find.text('Recognize'));
    expect(find.textContaining('recognize the photo'), findsOneWidget);
  });

  testWidgets('a refused camera offers access', (tester) async {
    final rig = CaptureRig(cameraError: CameraError.denied);
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureCamera')));
    expect(find.text('Allow access'), findsWidgets);
  });

  testWidgets('refused for good: the settings open, the camera on return', (
    tester,
  ) async {
    final rig = CaptureRig(
      cameraError: CameraError.denied,
      cameraPermission: ScriptedCameraPermission([
        CameraPermission.permanentlyDenied,
      ]),
    );
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureCamera')));
    await _tap(tester, find.text('Allow access').last);
    expect(rig.cameraPermission.settingsOpened, 1);
    expect(rig.camera.opened, 0);

    // The user allows it there and comes back.
    rig.camera.error = null;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(rig.camera.opened, 1);
  });

  testWidgets('a system question neither reopens nor closes the camera', (
    tester,
  ) async {
    final rig = CaptureRig();
    await rig.open(tester);
    await _tap(tester, find.byKey(const Key('captureCamera')));
    // Such a question only makes the app inactive and active again.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(rig.camera.opened, 1);
    expect(rig.camera.closed, isFalse);
  });

  test(
    'a reading is told what is wanted first, then what is bought most',
    () async {
      final container = ProviderContainer(
        overrides: [listViewModelProvider.overrideWith(_Products.new)],
      );
      addTearDown(container.dispose);
      await container.read(listViewModelProvider.future);
      expect(container.read(Provider(captureCatalog)), [
        'Wanted',
        'Often',
        'Sometimes',
        'Rare',
      ]);
    },
  );

  testWidgets('a row opens its card: amount, then back to it, then Skip', (
    tester,
  ) async {
    final rig = CaptureRig();
    rig.reading.answers.add(
      CaptureRead(capture([line('Quinoa'), line('Tofu')])),
    );
    await rig.open(tester);
    await rig.say(tester);
    await _tap(tester, find.textContaining('Tofu'));
    await _tap(tester, find.text('Amount'));
    await _tap(tester, find.byKey(const Key('countMore')));
    await _tap(tester, find.byKey(const Key('sizeValue')));
    await tester.enterText(find.byKey(const Key('sizeField')), '1500');
    await _tap(tester, find.text('Done'));
    expect(find.text('2 × 1.5 kg'), findsWidgets);
    await _tap(tester, find.text('Skip'));
    expect(find.text('Add 1 to plan'), findsOneWidget);

    await _tap(tester, find.textContaining('Tofu'));
    await _tap(tester, find.text('Select'));
    await _tap(tester, find.text('Add 2 to plan'));
    final tofu = (await rig.product('Tofu'))!;
    expect(tofu.need, const Amount(count: 2, grams: 1500));
    rig.container.read(homeNoticeProvider.notifier).hide();
  });
}
