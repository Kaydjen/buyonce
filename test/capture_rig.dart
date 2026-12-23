import 'dart:typed_data';

import 'package:buyonce/core/theme/app_theme.dart';
import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/capture_repository.dart';
import 'package:buyonce/data/services/camera_permission.dart';
import 'package:buyonce/data/services/microphone_permission.dart';
import 'package:buyonce/data/services/photo_service.dart';
import 'package:buyonce/data/services/receipt_camera.dart';
import 'package:buyonce/data/services/voice_recorder.dart';
import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/domain/models/capture.dart';
import 'package:buyonce/domain/models/money.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/l10n/app_localizations.dart';
import 'package:buyonce/presentation/capture/capture_buttons.dart';
import 'package:buyonce/presentation/capture/capture_layer.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// A reading service that answers with what the test queued; the last answer repeats.
class ScriptedCapture implements CaptureRepository {
  final answers = <CaptureResult>[];
  int voices = 0;
  int photos = 0;

  /// What every voice request came with.
  final sentAudio = <Uint8List?>[];
  final sentTranscripts = <String?>[];

  CaptureResult _next() =>
      answers.length > 1 ? answers.removeAt(0) : answers.first;

  @override
  Future<void> warmUp() async {}

  @override
  Future<CaptureResult> readVoice(
    Uint8List? audio, {
    required List<String> catalog,
    String fileName = '',
    String mimeType = '',
    String? transcript,
  }) async {
    voices++;
    sentAudio.add(audio);
    sentTranscripts.add(transcript);
    return _next();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #readPhoto) {
      return super.noSuchMethod(invocation);
    }
    photos++;
    return Future<CaptureResult>.value(_next());
  }
}

CaptureLine line(
  String name, {
  List<String>? names,
  String? match,
  CaptureTrust trust = CaptureTrust.unknown,
  Amount amount = Amount.none,
  String? printed,
  Money? price,
}) => CaptureLine(
  names: names ?? [name],
  match: match,
  trust: trust,
  amount: amount,
  printed: printed,
  price: price,
);

Capture capture(
  List<CaptureLine> lines, {
  CaptureKind kind = CaptureKind.voice,
}) => Capture(kind: kind, lines: lines);

final picture = Uint8List.fromList([9, 8, 7]);

/// The capture buttons and the voice card as the main screen places them.
class CaptureRig {
  CaptureRig({
    ScriptedVoiceRecorder? recorder,
    MicrophonePermission microphonePermission = MicrophonePermission.granted,
    this.cameraError,
    ScriptedCameraPermission? cameraPermission,
  }) : cameraPermission = cameraPermission ?? ScriptedCameraPermission(),
       recorder =
           recorder ?? ScriptedVoiceRecorder(audio: Uint8List.fromList([1, 2])),
       microphone = ScriptedMicrophonePermission(microphonePermission);

  final ScriptedVoiceRecorder recorder;
  final ScriptedMicrophonePermission microphone;
  final CameraError? cameraError;
  final ScriptedCameraPermission cameraPermission;
  final reading = ScriptedCapture();
  late final camera = ScriptedReceiptCamera([
    picture,
    picture,
    picture,
  ], error: cameraError);
  late ProviderContainer container;

  List<Override> get overrides => [
    captureRepositoryProvider.overrideWithValue(reading),
    voiceRecorderProvider.overrideWithValue(recorder),
    microphonePermissionProvider.overrideWithValue(microphone),
    receiptCameraProvider.overrideWithValue(camera),
    cameraPermissionProvider.overrideWithValue(cameraPermission),
    photoServiceProvider.overrideWithValue(ScriptedPhotoService(const [])),
  ];

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 800),
    double textScale = 1,
    ThemeData? theme,
    Locale locale = const Locale('en'),
    Widget Function(Widget app)? frame,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? AppTheme.light(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const _Screen(),
      ),
    );
    await tester.pumpWidget(frame?.call(app) ?? app);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
  }

  Future<List<Product>> products() async =>
      ((await container.read(listRepositoryProvider).getProducts())
              as Ok<List<Product>>)
          .value;

  Future<Product?> product(String name) async =>
      (await products()).where((p) => p.name == name).firstOrNull;

  /// Records [time] of speech at [level] and ends by the same button.
  Future<void> say(
    WidgetTester tester, {
    Duration time = const Duration(seconds: 2),
    double level = 0.8,
  }) async {
    await tester.tap(find.byKey(const Key('captureMic')));
    await tester.pump();
    recorder.hear(level);
    await tester.pump(time);
    await tester.tap(find.byKey(const Key('captureMic')));
    await tester.pumpAndSettle();
  }
}

class _Screen extends ConsumerWidget {
  const _Screen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(listViewModelProvider);
    return const Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned(left: 0, right: 0, bottom: 90, child: CaptureLayer()),
          Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: Center(child: CaptureButtons()),
          ),
        ],
      ),
    );
  }
}
