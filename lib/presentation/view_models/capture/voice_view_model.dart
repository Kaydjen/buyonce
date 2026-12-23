import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/result.dart';
import '../../../data/repositories/capture_repository.dart';
import '../../../data/services/microphone_permission.dart';
import '../../../data/services/voice_recorder.dart';
import '../../../domain/models/capture.dart';
import '../groups/groups_view_model.dart';
import '../session/session.dart';
import 'capture_context.dart';

enum VoicePhase { idle, recording, recognizing, problem }

/// What the card above the buttons says when a recording gave nothing.
enum VoiceTrouble {
  /// Too quiet, too short, or no products in it.
  nothing,

  /// No connection; the recording is kept.
  offline,

  /// Anything else; the dialog has the reason, the recording is kept.
  failed,
}

/// Something the screen has to show once.
sealed class VoiceAlert {
  const VoiceAlert();
}

final class MicrophoneDenied extends VoiceAlert {
  const MicrophoneDenied({required this.permanently});
  final bool permanently;
}

/// A problem that needs a dialog: no key, a refused key, a limit, a failure.
final class VoiceProblem extends VoiceAlert {
  const VoiceProblem(this.problem);
  final CaptureProblem problem;
}

class VoiceState {
  const VoiceState({
    this.phase = VoicePhase.idle,
    this.elapsed = Duration.zero,
    this.levels = const [],
    this.trouble,
    this.draft,
    this.read,
    this.alert,
  });

  final VoicePhase phase;
  final Duration elapsed;

  /// The last loudness readings, the newest last.
  final List<double> levels;

  /// Set in [VoicePhase.problem].
  final VoiceTrouble? trouble;

  /// The "New product" card it was started from, if any.
  final NewProductDraft? draft;

  /// Recognized products waiting for the screen to open the result sheet.
  final Capture? read;

  final VoiceAlert? alert;

  VoiceState copyWith({
    Duration? elapsed,
    List<double>? levels,
    bool clearAlert = false,
  }) => VoiceState(
    phase: phase,
    elapsed: elapsed ?? this.elapsed,
    levels: levels ?? this.levels,
    trouble: trouble,
    draft: draft,
    read: read,
    alert: clearAlert ? null : alert,
  );
}

/// Records what the user says and turns it into products. One recording at a time, for
/// the group it was started in: a group switch or sign-out drops it.
class VoiceViewModel extends Notifier<VoiceState> {
  static const maxLength = Duration(seconds: 60);
  static const minLength = Duration(milliseconds: 500);

  /// A recording that never gets this loud is silence.
  static const minPeak = 0.2;

  static const levelCount = 40;
  static const tick = Duration(milliseconds: 100);

  int _token = 0;
  bool _starting = false;
  VoiceRecording? _recording;
  StreamSubscription<double>? _levels;
  StreamSubscription<void>? _interrupted;
  Timer? _timer;

  /// The loudest reading; null when the phone gave none, which says nothing about
  /// the recording.
  double? _peak;
  Uint8List? _audio;
  String? _transcript;

  @override
  VoiceState build() {
    ref.watch(activeGroupIdProvider);
    ref.watch(currentUserIdProvider);
    ref.onDispose(_drop);
    return const VoiceState();
  }

  /// Starts recording; also the "Try again" of a recording that held nothing.
  Future<void> start({NewProductDraft? draft}) async {
    if (_starting ||
        state.phase == VoicePhase.recording ||
        state.phase == VoicePhase.recognizing ||
        ref.read(activeGroupIdProvider) == null) {
      return;
    }
    _drop();
    state = const VoiceState();
    _starting = true;
    final token = _token;
    try {
      final permission = await ref.read(microphonePermissionProvider).request();
      if (token != _token) return;
      if (permission != MicrophonePermission.granted) {
        state = VoiceState(
          draft: draft,
          alert: MicrophoneDenied(
            permanently: permission == MicrophonePermission.permanentlyDenied,
          ),
        );
        return;
      }
      unawaited(ref.read(captureRepositoryProvider).warmUp());
      final started = await ref.read(voiceRecorderProvider).start();
      if (token != _token) {
        if (started case Ok(:final value)) unawaited(value.discard());
        return;
      }
      switch (started) {
        case Ok(:final value):
          _listen(value, draft);
        case Failure():
          state = VoiceState(
            draft: draft,
            alert: const VoiceProblem(CaptureFailed()),
          );
      }
    } finally {
      _starting = false;
    }
  }

  void _listen(VoiceRecording recording, NewProductDraft? draft) {
    _recording = recording;
    _peak = null;
    state = VoiceState(phase: VoicePhase.recording, draft: draft);
    _levels = recording.levels.listen((level) {
      _peak = max(_peak ?? 0, level);
      final levels = [...state.levels, level];
      state = state.copyWith(
        levels: levels.sublist(max(0, levels.length - levelCount)),
      );
    });
    _interrupted = recording.interrupted.listen((_) => finish());
    _timer = Timer.periodic(tick, (_) {
      state = state.copyWith(elapsed: state.elapsed + tick);
      if (state.elapsed >= maxLength) finish();
    });
  }

  /// Ends the recording and reads it.
  Future<void> finish() async {
    final recording = _recording;
    if (recording == null) return;
    final length = state.elapsed;
    final token = _token;
    _stopListening();
    _set(VoicePhase.recognizing);
    final audio = await recording.stop();
    if (token != _token) return;
    if (audio == null || length < minLength || (_peak ?? 1) < minPeak) {
      _set(VoicePhase.problem, trouble: VoiceTrouble.nothing);
      return;
    }
    _audio = audio;
    await _recognize();
  }

  /// The app left the foreground: the recording ends here and is kept.
  void appLeft() {
    if (state.phase == VoicePhase.recording) unawaited(finish());
  }

  /// "Try again": sends the kept recording again, or records anew when there is none.
  Future<void> retry() async {
    if (state.phase != VoicePhase.problem) return;
    if (_audio == null && _transcript == null) {
      return start(draft: state.draft);
    }
    await _recognize();
  }

  Future<void> _recognize() async {
    final token = _token;
    _set(VoicePhase.recognizing);
    final result = await ref
        .read(captureRepositoryProvider)
        .readVoice(
          _audio,
          catalog: captureCatalog(ref),
          transcript: _transcript,
        );
    if (token != _token) return;
    switch (result) {
      case CaptureRead(:final capture) when capture.lines.isNotEmpty:
        _forget();
        state = VoiceState(draft: state.draft, read: capture);
      case CaptureRead() || CaptureNothing():
        _forget();
        _set(VoicePhase.problem, trouble: VoiceTrouble.nothing);
      case CaptureOffline(:final transcript):
        _transcript = transcript ?? _transcript;
        _set(VoicePhase.problem, trouble: VoiceTrouble.offline);
      case CaptureProblem(:final transcript):
        _transcript = transcript ?? _transcript;
        _set(
          VoicePhase.problem,
          trouble: VoiceTrouble.failed,
          alert: VoiceProblem(result),
        );
    }
  }

  void _set(VoicePhase phase, {VoiceTrouble? trouble, VoiceAlert? alert}) {
    state = VoiceState(
      phase: phase,
      elapsed: state.elapsed,
      levels: state.levels,
      trouble: trouble,
      draft: state.draft,
      alert: alert,
    );
  }

  /// The X of the card: the recording and whatever was on its way are thrown away.
  void cancel() {
    _drop();
    state = const VoiceState();
  }

  void alertShown() => state = state.copyWith(clearAlert: true);

  /// The screen has taken [VoiceState.read].
  void readShown() => state = const VoiceState();

  void _stopListening() {
    _timer?.cancel();
    _timer = null;
    unawaited(_levels?.cancel());
    unawaited(_interrupted?.cancel());
    _levels = null;
    _interrupted = null;
    _recording = null;
  }

  void _forget() {
    _audio = null;
    _transcript = null;
  }

  void _drop() {
    _token++;
    final recording = _recording;
    _stopListening();
    if (recording != null) unawaited(recording.discard());
    _forget();
  }
}

final voiceViewModelProvider = NotifierProvider<VoiceViewModel, VoiceState>(
  VoiceViewModel.new,
);

/// Whether the card of a recording is on the screen.
final voiceOpenProvider = Provider(
  (ref) =>
      ref.watch(voiceViewModelProvider.select((s) => s.phase)) !=
      VoicePhase.idle,
);
