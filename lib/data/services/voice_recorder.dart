import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/utils/result.dart';

/// A recording in progress.
abstract interface class VoiceRecording {
  /// How loud it is now, 0..1, several times a second.
  Stream<double> get levels;

  /// Something else took the microphone (a call): the recording has to end.
  Stream<void> get interrupted;

  /// Ends the recording and returns it (AAC in an m4a container); null when there
  /// is none. Nothing stays on the phone.
  Future<Uint8List?> stop();

  /// Ends the recording and throws it away.
  Future<void> discard();
}

abstract interface class VoiceRecorder {
  Future<Result<VoiceRecording>> start();
}

/// The phone's microphone through the `record` plugin: mono speech at a low bit
/// rate, so a minute is a quarter of a megabyte.
class DeviceVoiceRecorder implements VoiceRecorder {
  const DeviceVoiceRecorder();

  @override
  Future<Result<VoiceRecording>> start() async {
    final recorder = AudioRecorder();
    try {
      final folder = await getTemporaryDirectory();
      final path =
          '${folder.path}/voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      return Ok(_DeviceRecording(recorder, File(path)));
    } catch (e) {
      await recorder.dispose();
      return Failure(e);
    }
  }
}

class _DeviceRecording implements VoiceRecording {
  _DeviceRecording(this._recorder, this._file);
  final AudioRecorder _recorder;
  final File _file;

  /// The quietest level shown, in dBFS.
  static const _floor = -50.0;

  /// What the plugin reports when it has not measured anything.
  static const _unmeasured = -120.0;

  @override
  Stream<double> get levels => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 90))
      .where((a) => a.current > _unmeasured)
      .map((a) => ((a.current - _floor) / -_floor).clamp(0, 1).toDouble());

  @override
  Stream<void> get interrupted =>
      _recorder.onStateChanged().where((state) => state == RecordState.pause);

  @override
  Future<Uint8List?> stop() async {
    try {
      await _recorder.stop();
      return await _file.readAsBytes();
    } catch (_) {
      return null;
    } finally {
      await _clean();
    }
  }

  @override
  Future<void> discard() async {
    try {
      await _recorder.cancel();
    } catch (_) {
    } finally {
      await _clean();
    }
  }

  Future<void> _clean() async {
    try {
      if (await _file.exists()) await _file.delete();
      await _recorder.dispose();
    } catch (_) {}
  }
}

/// A recorder for tests: the test feeds the levels and decides what was recorded.
class ScriptedVoiceRecorder implements VoiceRecorder {
  ScriptedVoiceRecorder({this.audio, this.fails = false});

  /// What `stop` returns.
  Uint8List? audio;
  bool fails;
  int started = 0;
  int stopped = 0;
  int discarded = 0;

  StreamController<double> _levels = StreamController.broadcast(sync: true);
  StreamController<void> _interrupted = StreamController.broadcast(sync: true);

  /// One loudness reading of the running recording.
  void hear(double level) => _levels.add(level);

  void interrupt() => _interrupted.add(null);

  @override
  Future<Result<VoiceRecording>> start() async {
    if (fails) return const Failure('microphone');
    started++;
    _levels = StreamController.broadcast(sync: true);
    _interrupted = StreamController.broadcast(sync: true);
    return Ok(_ScriptedRecording(this));
  }
}

class _ScriptedRecording implements VoiceRecording {
  _ScriptedRecording(this._recorder);
  final ScriptedVoiceRecorder _recorder;

  @override
  Stream<double> get levels => _recorder._levels.stream;

  @override
  Stream<void> get interrupted => _recorder._interrupted.stream;

  @override
  Future<Uint8List?> stop() async {
    _recorder.stopped++;
    return _recorder.audio;
  }

  @override
  Future<void> discard() async => _recorder.discarded++;
}

final voiceRecorderProvider = Provider<VoiceRecorder>(
  (ref) => const DeviceVoiceRecorder(),
);
