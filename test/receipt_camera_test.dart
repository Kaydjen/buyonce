import 'dart:async';
import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/services/camera_permission.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/receipt_camera.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/core/theme/style_variant.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/presentation/screens/receipt_camera_screen.dart';
import 'package:buyonce/presentation/screens/settings_screen.dart';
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
    shots: shots ?? [for (var i = 1; i <= 7; i++) photo(i)],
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

Future<void> shootN(WidgetTester tester, int n) async {
  for (var i = 0; i < n; i++) {
    await tapKey(tester, 'cameraShutter');
  }
}

/// How visible the thumbnail [i] is (it fades in when its photo arrives).
double thumbOpacity(WidgetTester tester, int i) => tester
    .widgetList<Opacity>(
      find.ancestor(
        of: find.byKey(ValueKey('slot-$i')),
        matching: find.byType(Opacity),
      ),
    )
    .map((o) => o.opacity)
    .reduce((a, b) => a * b);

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
    testWidgets(
      'no photo: no plate, Read off, no dot; the card fills the rest',
      (tester) async {
        final rig = await openCamera(tester);
        expect(rig.camera.opened, 1);
        expect(rig.api.warmUps, 1);
        expect(find.byKey(const ValueKey('slot-0')), findsNothing);
        expect(tester.getSize(find.byKey(const Key('cameraPlate'))), Size.zero);
        expect(find.byKey(const Key('fakePreview')), findsOneWidget);
        expect(enabled(tester, 'cameraRead'), isFalse);
        expect(find.byType(AccentDot), findsNothing);
        // The viewfinder runs from under the bar to above the buttons, full width.
        final card = tester.getRect(find.byKey(const Key('cameraViewfinder')));
        expect(card.left, greaterThan(0));
        expect(412 - card.right, card.left); // full width, the screen's gutters
        expect(
          card.top,
          greaterThan(
            tester.getRect(find.byKey(const Key('cameraClose'))).bottom,
          ),
        );
        expect(
          card.bottom,
          lessThan(tester.getRect(find.byKey(const Key('cameraGallery'))).top),
        );
        expect(card.height / card.width, greaterThan(1.4)); // not a fixed 3:4
        final shutter = tester.getCenter(
          find.byKey(const Key('cameraShutter')),
        );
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
      },
    );

    testWidgets('photos appear in a column in the top-left corner, in order', (
      tester,
    ) async {
      await openCamera(tester);
      await shootN(tester, 3);
      final card = tester.getRect(find.byKey(const Key('cameraViewfinder')));
      final plate = tester.getRect(find.byKey(const Key('cameraPlate')));
      expect(plate.topLeft, card.topLeft);
      expect(plate.height, greaterThan(3 * 58));
      Rect thumb(int i) => tester.getRect(find.byKey(ValueKey('slot-$i')));
      for (var i = 0; i < 3; i++) {
        expect(thumb(i).left, card.left + 8);
        expect(thumb(i).size, const Size(44, 58));
        expect(plate.contains(thumb(i).topLeft), isTrue);
        expect(plate.contains(thumb(i).bottomRight), isTrue);
        if (i > 0) expect(thumb(i).top - thumb(i - 1).bottom, 8);
      }
      expect(find.byKey(const ValueKey('slot-3')), findsNothing);
    });

    testWidgets('the fifth photo does not start the reading', (tester) async {
      final rig = await openCamera(tester);
      await shootN(tester, 5);
      expect(rig.api.calls, isEmpty);
      expect(bytesOf(rig), [1, 2, 3, 4, 5]);
      // Full: the shutter and the gallery are off, Read is on with the one dot.
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraGallery');
      expect(rig.camera.taken, 5);
      expect(rig.gallery.galleryOpened, 0);
      expect(enabled(tester, 'cameraRead'), isTrue);
      expect(find.byType(AccentDot), findsOneWidget);
      await tapKey(tester, 'cameraRead');
      expect(rig.api.calls, isNotEmpty);
    });

    testWidgets('the gallery button appends as many as fit, in order', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(7), photo(8), photo(9), photo(6)],
          [photo(5)],
        ],
      );
      await shootN(tester, 2);
      await tapKey(tester, 'cameraGallery');
      expect(bytesOf(rig), [1, 2, 7, 8, 9]);
      expect(rig.gallery.galleryOpened, 1);
      expect(find.byKey(const ValueKey('slot-4')), findsOneWidget);
    });

    testWidgets('a new photo grows into its place; nothing flies over the '
        'picture', (tester) async {
      await openCamera(tester);
      await tester.tap(find.byKey(const Key('cameraShutter')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final early = thumbOpacity(tester, 0);
      expect(early, greaterThan(0));
      expect(early, lessThan(1));
      final card = tester.getRect(find.byKey(const Key('cameraViewfinder')));
      expect(
        tester.getRect(find.byKey(const ValueKey('slot-0'))).width,
        lessThan(card.width / 4),
      );
      await tester.pumpAndSettle();
      expect(thumbOpacity(tester, 0), 1);
    });

    testWidgets('gallery picks grow into their places; the others stay', (
      tester,
    ) async {
      await openCamera(
        tester,
        pickable: [
          [photo(7), photo(8)],
        ],
      );
      await shootN(tester, 1);
      await tester.tap(find.byKey(const Key('cameraGallery')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(thumbOpacity(tester, 0), 1);
      expect(thumbOpacity(tester, 1), lessThan(1));
      expect(thumbOpacity(tester, 2), lessThan(1));
      await tester.pumpAndSettle();
      expect(thumbOpacity(tester, 1), 1);
      expect(thumbOpacity(tester, 2), 1);
    });

    testWidgets('a thumbnail opens its photo; Delete moves the rest up', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      await shootN(tester, 3);
      await tapSlot(tester, 0);
      expect(find.byKey(const Key('photoViewer')), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Gallery'), findsWidgets);
      expect(find.text('Retake'), findsOneWidget);
      await tapKey(tester, 'viewerDelete');
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(bytesOf(rig), [2, 3]);
      expect(find.byKey(const ValueKey('slot-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('slot-2')), findsNothing);
      // The shutter appends after the last.
      await tapKey(tester, 'cameraShutter');
      expect(bytesOf(rig), [2, 3, 4]);
      // Deleting from the middle of five.
      await shootN(tester, 2);
      await tapSlot(tester, 2);
      expect(find.text('3 / 5'), findsOneWidget);
      await tapKey(tester, 'viewerDelete');
      expect(bytesOf(rig), [2, 3, 5, 6]);
    });

    testWidgets('deleting the last photo takes the plate away', (tester) async {
      final rig = await openCamera(tester);
      await tapKey(tester, 'cameraShutter');
      expect(
        tester.getSize(find.byKey(const Key('cameraPlate'))).height,
        greaterThan(0),
      );
      await tapSlot(tester, 0);
      await tapKey(tester, 'viewerDelete');
      expect(bytesOf(rig), isEmpty);
      expect(tester.getSize(find.byKey(const Key('cameraPlate'))), Size.zero);
      expect(enabled(tester, 'cameraRead'), isFalse);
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

    testWidgets(
      'Retake: the thumbnail is outlined, the next shot replaces it',
      (tester) async {
        final rig = await openCamera(tester);
        await shootN(tester, 5);
        final plain = slotRim(tester, 0);
        await tapSlot(tester, 1);
        await tapKey(tester, 'viewerRetake');
        expect(slotRim(tester, 1), isNot(plain));
        expect(slotRim(tester, 0), plain);
        // Full, yet the shutter works for the retake.
        await tapKey(tester, 'cameraShutter');
        expect(bytesOf(rig), [1, 6, 3, 4, 5]);
        expect(slotRim(tester, 1), plain);
        expect(rig.camera.taken, 6);
        // The replacement flew to the same thumbnail.
        expect(thumbOpacity(tester, 1), 1);
      },
    );

    testWidgets('Retake by the gallery button replaces one photo', (
      tester,
    ) async {
      final rig = await openCamera(
        tester,
        pickable: [
          [photo(9), photo(8)],
        ],
      );
      await shootN(tester, 3);
      await tapSlot(tester, 2);
      await tapKey(tester, 'viewerRetake');
      await tapKey(tester, 'cameraGallery');
      expect(bytesOf(rig), [1, 2, 9]);
    });

    testWidgets('tapping the retake thumbnail again cancels the retake', (
      tester,
    ) async {
      final rig = await openCamera(tester);
      await shootN(tester, 5);
      final plain = slotRim(tester, 0);
      await tapSlot(tester, 0);
      await tapKey(tester, 'viewerRetake');
      await tapSlot(tester, 0); // not the viewer: the retake ends
      expect(find.byKey(const Key('photoViewer')), findsNothing);
      expect(slotRim(tester, 0), plain);
      await tapKey(tester, 'cameraShutter'); // full again: nothing taken
      expect(rig.camera.taken, 5);
      expect(bytesOf(rig), [1, 2, 3, 4, 5]);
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

    testWidgets('reading: no veil, a flat pill that slides up and away', (
      tester,
    ) async {
      final gate = Completer<void>();
      final rig = await openCamera(tester);
      rig.api.gate = gate.future;
      await tapKey(tester, 'cameraShutter');
      expect(find.byKey(const Key('cameraPill')), findsNothing);
      expect(find.byKey(const Key('cameraVeil')), findsNothing);
      await tester.tap(find.byKey(const Key('cameraRead')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 60));
      // On its way up: below its place, not fully there.
      final card = tester.getRect(find.byKey(const Key('cameraViewfinder')));
      final rising = tester.getRect(find.byKey(const Key('cameraPill')));
      await tester.pump(const Duration(milliseconds: 300));
      final pill = tester.getRect(find.byKey(const Key('cameraPill')));
      expect(rising.top, greaterThan(pill.top));
      expect(pill.bottom, closeTo(card.bottom - 12, 1));
      expect(card.contains(pill.topLeft), isTrue);
      expect(find.byKey(const Key('cameraBusy')), findsOneWidget);
      expect(find.byKey(const Key('cameraReadingPhoto')), findsOneWidget);
      expect(find.byKey(const Key('cameraVeil')), findsNothing);
      final plate = tester.widget<DecoratedBox>(
        find.byKey(const Key('cameraPill')),
      );
      expect((plate.decoration as BoxDecoration).boxShadow, isNull);
      // It goes away when the reading is stopped.
      await tester.tap(find.byKey(const Key('cameraClose')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('cameraPill')), findsOneWidget); // sliding
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('cameraPill')), findsNothing);
      expect(find.byKey(const Key('cameraVeil')), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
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
      await tester.pump(const Duration(milliseconds: 300));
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
      await tester.pump(const Duration(milliseconds: 300));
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

    testWidgets('the photos survive the trip to Settings', (tester) async {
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
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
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

    testWidgets('limit: Settings opens Settings, no model id shown', (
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
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.byKey(const Key('problemAction')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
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

    testWidgets('key rejected names the active provider', (tester) async {
      await GeminiKeyService().write('groq-key', provider: AiProvider.groq);
      final rig = await openCamera(
        tester,
        script: (_) => ScriptedGeminiApi.raw(401, {
          'error': {'message': 'Invalid API Key'},
        }),
      );
      await rig.container
          .read(settingsProvider.notifier)
          .setAiProvider(AiProvider.groq);
      await tester.pumpAndSettle();
      await tapKey(tester, 'cameraShutter');
      await tapKey(tester, 'cameraRead');
      expect(dialogTitle(tester), 'Groq did not accept the API key');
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
          // 0, 1 and 5 photos: the thumbnails stay inside the card and take at most
          // 70% of its height.
          final card = tester.getRect(
            find.byKey(const Key('cameraViewfinder')),
          );
          for (final n in [1, 4]) {
            await shootN(tester, n);
            expect(tester.takeException(), isNull);
            final last = tester.getRect(
              find.byKey(ValueKey('slot-${n == 1 ? 0 : 4}')),
            );
            expect(card.contains(last.bottomRight), isTrue);
            final plate = tester.getRect(find.byKey(const Key('cameraPlate')));
            expect(plate.height, lessThanOrEqualTo(card.height * 0.7 + 1));
            expect(plate.bottom, lessThan(card.bottom));
          }
          // A retake outline.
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
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(seconds: 21));
          expect(find.text('Still reading, please wait'), findsOneWidget);
          expect(tester.takeException(), isNull);
          expectInside(tester, 'cameraPill');
          final pill = tester.getRect(find.byKey(const Key('cameraPill')));
          expect(
            card.contains(pill.topLeft) && card.contains(pill.bottomRight),
            isTrue,
          );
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
