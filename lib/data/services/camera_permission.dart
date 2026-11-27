import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// What the phone answered to a request for the camera.
enum CameraPermission {
  granted,

  /// Refused this time; asking again may show the system question again.
  denied,

  /// Refused for good: only the app settings can change it.
  permanentlyDenied,
}

/// The camera permission and the app settings page, behind a port so the camera screen
/// and its tests do not touch the plugin.
abstract interface class CameraPermissionService {
  Future<CameraPermission> request();

  /// Opens the settings page of this app; false when it could not be opened.
  Future<bool> openSettings();
}

class DeviceCameraPermission implements CameraPermissionService {
  const DeviceCameraPermission();

  @override
  Future<CameraPermission> request() async {
    final status = await Permission.camera.request();
    if (status.isGranted || status.isLimited) return CameraPermission.granted;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return CameraPermission.permanentlyDenied;
    }
    return CameraPermission.denied;
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

/// For tests: answers from a list, one per request (the last one repeats), and counts.
class ScriptedCameraPermission implements CameraPermissionService {
  ScriptedCameraPermission([
    this.answers = const [CameraPermission.granted],
    this.onRequest,
  ]);

  final List<CameraPermission> answers;

  /// Runs on every request before it answers (a test grants the camera here).
  final void Function()? onRequest;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<CameraPermission> request() async {
    final i = requests < answers.length ? requests : answers.length - 1;
    requests++;
    onRequest?.call();
    return answers[i];
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

final cameraPermissionProvider = Provider<CameraPermissionService>(
  (ref) => const DeviceCameraPermission(),
);
