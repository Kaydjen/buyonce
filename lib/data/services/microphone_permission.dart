import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// What the phone answered to a request for the microphone.
enum MicrophonePermission { granted, denied, permanentlyDenied }

/// The microphone permission, behind a port so that voice input and its tests do not
/// touch the plugin.
abstract interface class MicrophonePermissionService {
  Future<MicrophonePermission> request();

  /// Opens the settings page of this app; false when it could not be opened.
  Future<bool> openSettings();
}

class DeviceMicrophonePermission implements MicrophonePermissionService {
  const DeviceMicrophonePermission();

  @override
  Future<MicrophonePermission> request() async {
    final status = await Permission.microphone.request();
    if (status.isGranted || status.isLimited) {
      return MicrophonePermission.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicrophonePermission.permanentlyDenied;
    }
    return MicrophonePermission.denied;
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

/// For tests: always the same answer.
class ScriptedMicrophonePermission implements MicrophonePermissionService {
  ScriptedMicrophonePermission([this.answer = MicrophonePermission.granted]);

  MicrophonePermission answer;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<MicrophonePermission> request() async {
    requests++;
    return answer;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

final microphonePermissionProvider = Provider<MicrophonePermissionService>(
  (ref) => const DeviceMicrophonePermission(),
);
