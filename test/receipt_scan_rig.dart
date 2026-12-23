import 'dart:convert';
import 'dart:typed_data';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/services/camera_permission.dart';
import 'package:buyonce/data/services/gemini_api.dart';
import 'package:buyonce/data/services/gemini_key_service.dart';
import 'package:buyonce/data/services/photo_service.dart';
import 'package:buyonce/data/services/receipt_camera.dart';
import 'package:buyonce/data/services/scripted_gemini_api.dart';
import 'package:buyonce/domain/models/ai_provider.dart';
import 'package:buyonce/main.dart';

import 'receipt_fixtures.dart';

import 'package:buyonce/presentation/view_models/receipt/receipt_scan_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

final jpeg = Uint8List.fromList([9, 8, 7]);

final defaultAnswer = jsonEncode({
  'store': 'Auchan',
  'currency': 'PLN',
  'total': '35,00',
  'lines': [
    {
      'raw': 'MLEKO',
      'kind': 'item',
      'evidence': 'MLEKO',
      'meaning': 'mleko = milk',
      'match': 'Milk',
      'confidence': 'high',
      'price': '10,00',
    },
    {'raw': 'KOMIN', 'kind': 'item', 'name': 'Komin', 'price': '25,00'},
  ],
});

/// What a test of the receipt flow holds on to.
class Rig {
  Rig(this.container, this.camera, this.gallery, this.api, this.permission);
  final ProviderContainer container;
  final ScriptedReceiptCamera camera;
  final ScriptedPhotoService gallery;
  final ScriptedGeminiApi api;
  final ScriptedCameraPermission permission;
}

/// Opens the app on Shop (its start screen) with a scripted camera, gallery and Gemini.
Future<Rig> openShop(
  WidgetTester tester, {
  Result<GeminiReply> Function(GeminiCall call)? script,
  List<Uint8List>? shots,
  List<List<Uint8List>> pickable = const [],
  CameraError? cameraError,
  bool galleryError = false,
  bool withKey = true,
  ScriptedCameraPermission? permission,
  Duration? slowAfter,
  List<Override> overrides = const [],
}) async {
  if (withKey) await GeminiKeyService().write('key-1');
  final camera = ScriptedReceiptCamera(
    shots ?? [jpeg, jpeg, jpeg, jpeg],
    error: cameraError,
  );
  final gallery = ScriptedPhotoService(
    const [],
    gallery: pickable,
    error: galleryError,
  );
  final perm = permission ?? ScriptedCameraPermission();
  final api = ScriptedGeminiApi(
    script ?? (c) => receiptReply(c, defaultAnswer),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        receiptCameraProvider.overrideWithValue(camera),
        photoServiceProvider.overrideWithValue(gallery),
        geminiApiProvider.overrideWithValue(api),
        cameraPermissionProvider.overrideWithValue(perm),
        if (slowAfter != null)
          readingSlowAfterProvider.overrideWithValue(slowAfter),
        ...overrides,
      ],
      child: const BuyOnceApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  // This flow is scripted in Google's shapes, which Settings does not offer now.
  await container
      .read(settingsProvider.notifier)
      .setAiProvider(AiProvider.google);
  await tester.pumpAndSettle();
  return Rig(container, camera, gallery, api, perm);
}

Future<void> tapScan(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('scanReceipt')));
  await tester.pumpAndSettle();
}

Future<void> shoot(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('cameraShutter')));
  await tester.pumpAndSettle();
}

Future<void> readNow(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('cameraRead')));
  await tester.pumpAndSettle();
}
