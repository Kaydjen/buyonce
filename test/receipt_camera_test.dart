import 'dart:async';
import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/services/camera_permission.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/receipt_camera.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/presentation/screens/models_screen.dart';
import 'package:buyonce/presentation/screens/receipt_camera_screen.dart';
import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/style_variant_view_model.dart';
import 'package:buyonce/presentation/widgets/accent_dot.dart';
import 'package:buyonce/presentation/widgets/card_dialog.dart';
import 'package:buyonce/presentation/widgets/problem_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'receipt_fixtures.dart';
import 'receipt_scan_rig.dart';

Uint8List photo(int n) => Uint8List.fromList([n]);

/// Opens the receipt camera at [size] (logical pixels) on a scripted phone.
Future<Rig> openCamera(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  List<Uint8List>? shots,
  List<List<Uint8List>> pickable = const [],
  CameraError? cameraError,
  bool galleryError = false,
  Result<GeminiReply> Function(GeminiCall call)? script,
  ScriptedCameraPermission? permission,
  Duration? slowAfter,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final rig = await openShop(
    tester,
    shots: shots ?? [photo(1), photo(2), photo(3), photo(4)],
    pickable: pickable,
    cameraError: cameraError,
    galleryError: galleryError,
    script: script,
    permission: permission,
    slowAfter: slowAfter,
  );
  if (dark) {
    await rig.container
        .read(settingsProvider.notifier)
        .setTheme(ThemeChoice.dark);
    await tester.pumpAndSettle();
  }
  await tapScan(tester);
  return rig;
}

ReceiptScanViewModel scanOf(Rig rig) =>
    rig.container.read(receiptScanProvider.notifier);

List<int> bytesOf(Rig rig) => [for (final p in scanOf(rig).photos) p.single];

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> tapSlot(WidgetTester tester, int i) async {
  await tester.tap(find.byKey(ValueKey('slot-$i')));
  await tester.pumpAndSettle();
}

/// Read is a round plate whose accent dot shows only while it can be used.
bool enabled(WidgetTester tester, String key) => key == 'cameraRead'
    ? find.byKey(const Key('cameraReadDot')).evaluate().isNotEmpty
    : tester.widget<FilledButton>(find.byKey(Key(key))).onPressed != null;

Future<void> pause(WidgetTester tester) async {
  final b = tester.binding;
  b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await tester.pumpAndSettle();
}

Future<void> resume(WidgetTester tester) async {
  final b = tester.binding;
  b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

Color slotRim(WidgetTester tester, int i) {
  final box = tester.widget<DecoratedBox>(find.byKey(ValueKey('slotFrame-$i')));
  return ((box.decoration as BoxDecoration).border! as Border).top.color;
}

String dialogTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('problemTitle'))).data!;

/// The reader gives nothing the first time and the receipt after that.
Result<GeminiReply> Function(GeminiCall) failOnce(Result<GeminiReply> first) {
  var n = 0;
  return (c) {
    if (isMatcherCall(c)) return receiptReply(c, defaultAnswer);
    return ++n == 1 ? first : receiptReply(c, defaultAnswer);
  };
}

void main() {
  // The shipped look (the accent is a dot there); the other tests are pinned to design 1.
  setUp(() {
    defaultStyleVariant = StyleVariant.d7;
    addTearDown(() => defaultStyleVariant = StyleVariant.d1);
  });

  group('camera screen', () {
    testWidgets('three fixed places, Read off with no photo, no dot then', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      expect(rig.camera.opened, 1);
      expect(rig.api.warmUps, 1);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('slot-$i')), findsOneWidget);
      }
      expect(find.byKey(const Key('fakePreview')), findsOneWidget);
      expect(enabled(tester, 'cameraRead'), isFalse);
      expect(find.byType(AccentDot), findsNothing);
      // The viewfinder is 3:4 and the controls sit where they stay.
      final card = tester.getSize(find.byKey(const Key('cameraViewfinder')));
      expect(card.width / card.height, closeTo(0.75, 0.01));
      final shutter = tester.getCenter(find.byKey(const Key('cameraShutter')));
      expect(shutter.dx, closeTo(206, 2));
      expect(
        tester.getCenter(find.byKey(const Key('cameraGallery'))).dx,
        lessThan(shutter.dx),
      );
      expect(
        tester.getCenter(find.byKey(const Key('cameraRead'))).dx,
        greaterThan(shutter.dx),
      );
      // The lamp works while the camera is live.
      await tapKey(tester, 'cameraTorch');
      expect(rig.camera.torch, isTrue);
    });

    testWidgets('the third photo does not start the reading', (tester) async {
      final rig = await openCamera(tester);
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'cameraShutter');
      }
      expect(rig.api.calls, isEmpty);
      expect(bytesOf(rig), [1, 2, 3]);
      // Full: the shutter and the gallery are off, Read is on with the one dot.
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraGallery');
      expect(rig.camera.taken, 3);
      expect(rig.gallery.galleryOpened, 0);
      expect(enabled(tester, 'cameraRead'), isTrue);
      expect(find.byType(AccentDot), findsOneWidget);
      await tapKey(tester, 'cameraRead');
      expect(rig.api.calls, isNotEmpty);
    });

    testWidgets('any empty place picks photos; the first lands in it', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(7), photo(8)],
          [photo(9)],
        ],
      );
      await tapSlot(tester, 2);
      expect(rig.gallery.galleryOpened, 1);
      // 7 in place 3, 8 in the next empty one (place 1); place 2 stays empty.
      expect(scanOf(rig).slots.map((p) => p?.single), [8, null, 7]);
      await tapKey(tester, 'cameraGallery'); // fills the empty place
      expect(scanOf(rig).slots.map((p) => p?.single), [8, 9, 7]);
      expect(bytesOf(rig), [8, 9, 7]); // read in the order of the places
    });

    testWidgets('the gallery button takes as many as fit', (tester) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(7), photo(8), photo(9), photo(6)],
        ],
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraGallery');
      expect(bytesOf(rig), [1, 7, 8]);
    });

    testWidgets('a filled place opens its photo; Delete leaves it empty', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'cameraShutter');
      }
      await tapSlot(tester, 0);
      expect(find.byKey(const Key('photoViewer')), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Gallery'), findsWidgets);
      expect(find.text('Retake'), findsOneWidget);
      await tapKey(tester, 'viewerDelete');
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(scanOf(rig).slots.map((p) => p?.single), [null, 2, 3]);
      // The shutter is on again and fills the free place.
      await tapKey(tester, 'cameraShutter');
      expect(bytesOf(rig), [4, 2, 3]);
    });

    testWidgets('the viewer: Gallery replaces with one photo', (tester) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(9), photo(8)],
        ],
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraShutter');
      await tapSlot(tester, 1);
      await tapKey(tester, 'viewerGallery');
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(bytesOf(rig), [1, 9]);
    });

    testWidgets('Retake: the place is outlined, the next shot replaces it', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'cameraShutter');
      }
      final plain = slotRim(tester, 0);
      await tapSlot(tester, 1);
      await tapKey(tester, 'viewerRetake');
      expect(slotRim(tester, 1), isNot(plain));
      expect(slotRim(tester, 0), plain);
      // Full, yet the shutter works for the retake.
      await tapKey(tester, 'cameraShutter');
      expect(bytesOf(rig), [1, 4, 3]);
      expect(slotRim(tester, 1), plain);
      expect(rig.camera.taken, 4);
    });

    testWidgets('Retake by the gallery button replaces one photo', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(9), photo(8)],
        ],
      );
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'cameraShutter');
      }
      await tapSlot(tester, 2);
      await tapKey(tester, 'viewerRetake');
      await tapKey(tester, 'cameraGallery');
      expect(bytesOf(rig), [1, 2, 9]);
    });

    testWidgets('tapping the retake place again cancels the retake', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'cameraShutter');
      }
      final plain = slotRim(tester, 0);
      await tapSlot(tester, 0);
      await tapKey(tester, 'viewerRetake');
      await tapSlot(tester, 0); // not the viewer: the retake ends
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(slotRim(tester, 0), plain);
      await tapKey(tester, 'cameraShutter'); // full again: nothing taken
      expect(rig.camera.taken, 3);
      expect(bytesOf(rig), [1, 2, 3]);
    });

    testWidgets('Read cancels a retake and reads the photos as they are', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      await tapKey(tester, 'cameraShutter');
      await tapSlot(tester, 0);
      await tapKey(tester, 'viewerRetake');
      await tapKey(tester, 'cameraRead');
      expect(rig.api.calls, isNotEmpty);
      expect(bytesOf(rig), [1]);
      expect(rig.container.read(receiptScanProvider).retake, isNull);
    });

    testWidgets('reading dims the viewfinder, and says it is still going', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(tester);
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Reading the receipt…'), findsOneWidget);
      // Everything but Close is off.
      await tester.tap(find.byKey(const Key('cameraShutter')));
      await tester.tap(find.byKey(const Key('cameraGallery')));
      await tester.tap(find.byKey(const Key('cameraTorch')));
      await tester.tap(find.byKey(const ValueKey('slot-0')));
      await tester.pump();
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(rig.camera.taken, 1);
      expect(rig.camera.torch, isFalse);
      expect(rig.gallery.galleryOpened, 0);
      expect(find.byType(AccentDot), findsNothing); // Read is off: no dot
      // 20 s after the start the text changes, not before.
      await tester.pump(const Duration(seconds: 18));
      expect(find.text('Reading the receipt…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Still reading, please wait'), findsOneWidget);
      expect(find.text('Reading the receipt…'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
    });

    testWidgets('the wait before the second text can be shortened', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(
        tester,
        slowAfter: const Duration(seconds: 3),
      );
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Still reading, please wait'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('Close during reading stops it and keeps the photos', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(tester);
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('cameraClose')));
      await tester.pump();
      expect(find.byKey(const Key('cameraStatus')), findsNothing);
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
      expect(bytesOf(rig), [1, 2]);
      expect(enabled(tester, 'cameraRead'), isTrue);
      gate.complete(); // the late answer is ignored
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsNothing);
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
    });

    testWidgets('system back during reading does the same', (tester) async {
      final gate = Completer<void>();
      final rig = await openCamera(tester);
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('cameraStatus')), findsNothing);
      expect(bytesOf(rig), [1]);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
    });

    testWidgets('back: the viewer first, then the photos question, then out', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      await tapKey(tester, 'cameraShutter');
      await tapSlot(tester, 0);
      expect(find.byKey(const Key('photoViewer')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(find.byType(ProblemDialog), findsNothing);
      // Photos: asked, with two buttons and no text under the title.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialogTitle(tester), 'Discard the photos?');
      expect(
        find.descendant(
          of: find.byType(ProblemDialog),
          matching: find.byType(Text),
        ),
        findsNWidgets(3), // title, Cancel, Discard
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
      expect(bytesOf(rig), [1]);
      // The close button asks the same; Discard leaves and drops the photos.
      await tapKey(tester, 'cameraClose');
      expect(dialogTitle(tester), 'Discard the photos?');
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsNothing);
      expect(bytesOf(rig), isEmpty);
    });

    testWidgets('back with no photo leaves at once', (tester) async {
      await openCamera(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsNothing);
      expect(find.byType(ProblemDialog), findsNothing);
    });

    testWidgets('the picture fades in, also after the app was away', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      // 1 when the picture is shown, null when there is none.
      double? fade() {
        final found = find.descendant(
          of: find.byKey(const Key('cameraPreviewFade')),
          matching: find.byType(Opacity),
        );
        return found.evaluate().isEmpty
            ? null
            : tester.widget<Opacity>(found).opacity;
      }

      expect(fade(), 1);
      await tapKey(tester, 'cameraShutter');
      await tapSlot(tester, 0);
      await tapKey(tester, 'viewerRetake');
      await pause(tester);
      expect(rig.camera.closed, isTrue);
      rig.camera.closed = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(fade(), allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expect(fade(), 1);
      expect(rig.camera.opened, 2);
      // The photos and the retake target came through.
      expect(bytesOf(rig), [1]);
      expect(rig.container.read(receiptScanProvider).retake, 0);
    });

    testWidgets('a reading that ends while the app is away shows its result', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(tester);
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 1));
      await pause(tester);
      gate.complete();
      await tester.pumpAndSettle();
      await resume(tester);
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
    });

    testWidgets('a problem that comes while away is waiting on return', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.offline,
      );
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump(const Duration(seconds: 1));
      await pause(tester);
      gate.complete();
      await tester.pumpAndSettle();
      await resume(tester);
      expect(dialogTitle(tester), 'No connection');
      expect(bytesOf(rig), [1]);
    });

    testWidgets('the photos survive the trip to Add models', (tester) async {
      final rig = await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.error(
          429,
          'quota',
          quotaId: 'GenerateRequestsPerDayPerProjectPerModel-FreeTier',
        ),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'Reading limit reached');
      await tester.tap(find.text('Add models'));
      await tester.pumpAndSettle();
      expect(find.byType(ModelsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ModelsScreen), findsNothing);
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
      expect(bytesOf(rig), [1, 2]);
      expect(enabled(tester, 'cameraRead'), isTrue);
    });

    testWidgets('the photos survive the key dialog', (tester) async {
      final rig = await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.error(400, 'API key not valid.'),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'Google did not accept the API key');
      await tester.tap(find.text('Change key'));
      await tester.pumpAndSettle();
      expect(find.byType(CardDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
      expect(bytesOf(rig), [1]);
    });
  });

  group('problem dialogs', () {
    testWidgets('no access: Allow access asks, then the camera opens', (
      tester,
    ) async {
      final rig = await openCamera(tester, cameraError: CameraError.denied);
      expect(dialogTitle(tester), 'No access to the camera');
      expect(find.text('Allow access'), findsWidgets);
      expect(rig.permission.requests, 0);
      // Cancel: the viewfinder keeps the state with the same button.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(ProblemDialog), findsNothing);
      expect(find.byKey(const Key('cameraState')), findsOneWidget);
      expect(find.text('No access to the camera'), findsOneWidget);
      expect(find.byKey(const Key('fakePreview')), findsNothing);
      expect(enabled(tester, 'cameraRead'), isFalse);
      rig.camera.error = null; // the user allows it
      await tapKey(tester, 'cameraStateAction');
      expect(rig.permission.requests, 1);
      expect(rig.permission.settingsOpened, 0);
      expect(find.byKey(const Key('fakePreview')), findsOneWidget);
      expect(rig.camera.opened, 1);
    });

    testWidgets('no access: the dialog button asks too', (tester) async {
      final rig = await openCamera(tester, cameraError: CameraError.denied);
      rig.camera.error = null;
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(rig.permission.requests, 1);
      expect(find.byKey(const Key('fakePreview')), findsOneWidget);
    });

    testWidgets('refused for good: the settings open, the camera on return', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        cameraError: CameraError.denied,
        permission: ScriptedCameraPermission([
          CameraPermission.permanentlyDenied,
        ]),
      );
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(rig.permission.requests, 1);
      expect(rig.permission.settingsOpened, 1);
      expect(rig.camera.opened, 0);
      // The user allows it there and comes back.
      rig.camera.error = null;
      await pause(tester);
      await resume(tester);
      expect(rig.camera.opened, 1);
      expect(find.byKey(const Key('fakePreview')), findsOneWidget);
      expect(find.byType(ProblemDialog), findsNothing);
    });

    testWidgets('the permission question does not open and close the camera', (
      tester,
    ) async {
      final rig = await openCamera(tester, cameraError: CameraError.denied);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // The system question only makes the app inactive and active again.
      for (var i = 0; i < 3; i++) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      }
      expect(rig.camera.opened, 0);
      expect(find.byType(ProblemDialog), findsNothing);
    });

    testWidgets('a live camera is left alone when the app is only inactive', (
      tester,
    ) async {
      final live = await openCamera(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(live.camera.closed, isFalse);
      expect(live.camera.opened, 1);
    });

    testWidgets('no camera: Open gallery; Cancel keeps the same state', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        cameraError: CameraError.unavailable,
        pickable: [
          [photo(5)],
        ],
      );
      expect(dialogTitle(tester), 'The camera is not available');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('The camera is not available'), findsOneWidget);
      expect(find.byKey(const Key('cameraStateAction')), findsOneWidget);
      expect(rig.gallery.galleryOpened, 0);
      await tapKey(tester, 'cameraStateAction');
      expect(find.text('Open gallery'), findsOneWidget);
      expect(rig.gallery.galleryOpened, 1);
      expect(bytesOf(rig), [5]);
    });

    testWidgets('no camera: the dialog button opens the gallery', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        cameraError: CameraError.unavailable,
        pickable: [
          [photo(5)],
        ],
      );
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(rig.gallery.galleryOpened, 1);
      expect(bytesOf(rig), [5]);
    });

    testWidgets('could not read: Try again reads the same photos again', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        script: failOnce(ScriptedGeminiApi.text('not json')),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), "Couldn't read this receipt");
      expect(find.text('Try again'), findsOneWidget);
      expect(
        find.byType(AccentDot),
        findsOneWidget,
      ); // the dialog's, Read's is off
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(rig.camera.taken, 1);
      expect(rig.api.calls.length, greaterThanOrEqualTo(2));
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
    });

    testWidgets('a reading with no items is the same dialog', (tester) async {
      final rig = await openCamera(
        tester,
        script: (c) =>
            receiptReply(c, '{"store":"Auchan","currency":"PLN","lines":[]}'),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), "Couldn't read this receipt");
      expect(find.text('Try again'), findsOneWidget);
      expect(rig.container.read(receiptScanProvider).photos, 1);
    });

    testWidgets('Cancel on a reading problem keeps the photos and Read', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.text('not json'),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(ProblemDialog), findsNothing);
      expect(bytesOf(rig), [1]);
      expect(enabled(tester, 'cameraRead'), isTrue);
    });

    testWidgets('offline: Try again reads again', (tester) async {
      var offline = true;
      final rig = await openCamera(
        tester,
        script: (c) => offline && !isMatcherCall(c)
            ? ScriptedGeminiApi.offline
            : receiptReply(c, defaultAnswer),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'No connection');
      expect(find.text('Try again'), findsOneWidget);
      offline = false;
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('summaryPage')), findsOneWidget);
      expect(rig.camera.taken, 1);
    });

    testWidgets('limit: Add models opens the models, no model id shown', (
      tester,
    ) async {
      await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.error(
          429,
          'quota',
          quotaId: 'GenerateRequestsPerDayPerProjectPerModel-FreeTier',
        ),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'Reading limit reached');
      expect(find.textContaining('gemini'), findsNothing);
      expect(find.text('Add models'), findsOneWidget);
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(find.byType(ModelsScreen), findsOneWidget);
    });

    testWidgets('key rejected: Change key opens the key dialog', (
      tester,
    ) async {
      await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.error(403, 'denied'),
      );
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'Google did not accept the API key');
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(find.byType(CardDialog), findsOneWidget);
      expect(find.byType(ProblemDialog), findsNothing);
    });

    testWidgets('a failed gallery pick: its own dialog, Try again picks', (
      tester,
    ) async {
      final rig = await openCamera(tester, galleryError: true);
      await tapKey(tester, 'cameraGallery');
      expect(dialogTitle(tester), "Couldn't open the photo");
      expect(rig.gallery.galleryOpened, 1);
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(rig.gallery.galleryOpened, 2);
      expect(dialogTitle(tester), "Couldn't open the photo");
    });

    testWidgets('retrying with no photo keeps a single camera route', (
      tester,
    ) async {
      await openCamera(tester, galleryError: true);
      await tapKey(tester, 'cameraGallery');
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(
        find.byType(ReceiptCameraScreen, skipOffstage: false),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cameraShutter')), findsOneWidget);
    });
  });

  group('layout', () {
    for (final size in const [Size(360, 640), Size(412, 915)]) {
      for (final dark in [false, true]) {
        final name =
            '${size.width.toInt()}x${size.height.toInt()} '
            '${dark ? 'dark' : 'light'}';

        void expectInside(WidgetTester tester, String key) {
          final rect = tester.getRect(find.byKey(Key(key)));
          expect(rect.left, greaterThanOrEqualTo(0), reason: key);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: key);
          expect(rect.bottom, lessThanOrEqualTo(size.height), reason: key);
        }

        testWidgets('the camera holds at $name', (tester) async {
          final gate = Completer<void>();
          final rig = await openCamera(
            tester,
            size: size,
            dark: dark,
            pickable: [
              [photo(9)],
            ],
          );
          expect(tester.takeException(), isNull);
          for (final key in [
            'cameraClose',
            'cameraTorch',
            'cameraGallery',
            'cameraShutter',
            'cameraRead',
          ]) {
            expectInside(tester, key);
          }
          expect(find.byType(AccentDot), findsNothing);
          // Three photos and a retake outline.
          for (var i = 0; i < 3; i++) {
            await tapKey(tester, 'cameraShutter');
          }
          await tapSlot(tester, 1);
          expect(tester.takeException(), isNull);
          await tapKey(tester, 'viewerRetake');
          expect(tester.takeException(), isNull);
          expect(find.byType(AccentDot), findsOneWidget);
          // A dialog over it.
          await tapKey(tester, 'cameraClose');
          expect(tester.takeException(), isNull);
          expect(find.byType(AccentDot), findsOneWidget); // the dialog's
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          // The viewer.
          await tapSlot(tester, 0);
          expect(tester.takeException(), isNull);
          expectInside(tester, 'viewerDelete');
          expectInside(tester, 'viewerRetake');
          await tapKey(tester, 'viewerClose');
          // Reading.
          rig.api.gate = gate.future;
          await tester.tap(find.byKey(const Key('cameraRead')));
          await tester.pump(const Duration(seconds: 21));
          expect(find.text('Still reading, please wait'), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(find.byType(AccentDot), findsNothing);
          gate.complete();
          await tester.pumpAndSettle();
        });

        testWidgets('the camera states hold at $name', (tester) async {
          await openCamera(
            tester,
            size: size,
            dark: dark,
            cameraError: CameraError.denied,
          );
          expect(tester.takeException(), isNull);
          expect(find.byType(AccentDot), findsOneWidget); // the dialog's
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(AccentDot), findsNothing);
          final card = tester.getRect(
            find.byKey(const Key('cameraViewfinder')),
          );
          final action = tester.getRect(
            find.byKey(const Key('cameraStateAction')),
          );
          expect(card.contains(action.topLeft), isTrue);
          expect(card.contains(action.bottomRight), isTrue);
        });
      }
    }
  });
}
