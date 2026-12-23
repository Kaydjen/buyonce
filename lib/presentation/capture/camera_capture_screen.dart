import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../core/utils/result.dart';
import '../../data/services/camera_permission.dart';
import '../../data/services/photo_service.dart';
import '../../data/services/receipt_camera.dart';
import '../../domain/models/capture.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../screens/receipt_scan_format.dart';
import '../view_models/capture/photo_view_model.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/session/session.dart';
import 'capture_dialogs.dart';
import 'capture_parts.dart';

enum _Cam { opening, live, denied, unavailable }

/// Long side of a gallery photo: the small print of a receipt needs more than an item
/// photo.
const _photoSide = 2048.0;
const _photoQuality = 85;

/// The camera for one photo of a receipt or of products: gallery, shutter and lamp,
/// after the shot "Retake" and "Recognize" in their place. Pops with what was found;
/// the photo is in memory only.
class CameraCaptureScreen extends ConsumerStatefulWidget {
  const CameraCaptureScreen({super.key});

  @override
  ConsumerState<CameraCaptureScreen> createState() => _CameraCaptureState();
}

class _CameraCaptureState extends ConsumerState<CameraCaptureScreen>
    with WidgetsBindingObserver {
  CameraSession? _session;
  _Cam _cam = _Cam.opening;
  bool _opening = false;
  bool _shooting = false;
  bool _torch = false;

  /// Released in the background; set on `paused` only, so that the permission
  /// question cannot start an open and close loop.
  bool _away = false;

  PhotoViewModel get _photo => ref.read(photoViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _photo.warmUp();
      _open(announce: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_session?.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _away = true;
      final old = _session;
      if (old == null) return;
      setState(() {
        _session = null;
        _cam = _Cam.opening;
        _torch = false;
      });
      unawaited(old.close());
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      if (_session == null && _cam != _Cam.unavailable) _open(announce: false);
    }
  }

  Future<void> _open({required bool announce}) async {
    if (_opening || !mounted) return;
    _opening = true;
    final result = await ref.read(receiptCameraProvider).open();
    _opening = false;
    if (!mounted || _away) {
      if (result case Ok(:final value)) await value.close();
      return;
    }
    switch (result) {
      case Ok(:final value):
        setState(() {
          _session = value;
          _cam = _Cam.live;
        });
      case Failure(:final error):
        setState(
          () => _cam = error == CameraError.denied
              ? _Cam.denied
              : _Cam.unavailable,
        );
        if (announce) await _announce();
    }
  }

  String _cameraTitle(AppLocalizations l10n) =>
      _cam == _Cam.denied ? l10n.cameraDenied : l10n.cameraUnavailable;

  String _cameraAction(AppLocalizations l10n) =>
      _cam == _Cam.denied ? l10n.allowAccess : l10n.openGallery;

  Future<void> _announce() async {
    final l10n = context.l10n;
    final taken = await showCaptureDialog(
      context,
      title: _cameraTitle(l10n),
      action: _cameraAction(l10n),
    );
    if (taken && mounted) await _fixCamera();
  }

  Future<void> _fixCamera() async {
    if (_cam == _Cam.unavailable) return _gallery();
    final permission = ref.read(cameraPermissionProvider);
    final answer = await permission.request();
    if (!mounted) return;
    switch (answer) {
      case CameraPermission.granted:
        await _open(announce: true);
      case CameraPermission.permanentlyDenied:
        await permission.openSettings();
      case CameraPermission.denied:
        break;
    }
  }

  Future<void> _shoot() async {
    final session = _session;
    if (session == null || _shooting) return;
    setState(() => _shooting = true);
    final shot = await session.capture();
    if (!mounted) return;
    setState(() => _shooting = false);
    if (shot case Ok(:final value)) _photo.take(value);
  }

  Future<void> _gallery() async {
    final picked = await ref
        .read(photoServiceProvider)
        .pickFromGallery(maxSide: _photoSide, quality: _photoQuality, limit: 1);
    if (!mounted) return;
    switch (picked) {
      case Ok(:final value):
        if (value.isNotEmpty) _photo.take(value.first);
      case Failure():
        final l10n = context.l10n;
        final again = await showCaptureDialog(
          context,
          title: l10n.couldntOpenPhoto,
          action: l10n.tryAgain,
        );
        if (again && mounted) await _gallery();
    }
  }

  Future<void> _recognize() => _photo.recognize(
    language: receiptLanguage(context),
    fallbackCurrency: receiptFallbackCurrency(context),
  );

  Future<void> _toggleLamp() async {
    final session = _session;
    if (session == null) return;
    final on = !_torch;
    await session.setTorch(on);
    if (mounted) setState(() => _torch = on);
  }

  Future<void> _problem(CaptureProblem problem) async {
    _photo.problemShown();
    final again = await showCaptureProblem(context, ref, problem, voice: false);
    if (again && mounted) await _recognize();
  }

  /// The photo belongs to the group it was started in.
  void _leave() {
    final route = ModalRoute.of(context);
    if (route != null) Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    ref.listen(photoViewModelProvider, (before, state) {
      if (state.read case final read? when before?.read != read) {
        Navigator.of(context).pop(read);
      } else if (state.problem case final problem?
          when before?.problem != problem) {
        _problem(problem);
      }
    });
    ref.listen(activeGroupIdProvider, (before, group) {
      if (before != null && before != group) _leave();
    });
    ref.listen(currentUserIdProvider, (_, _) => _leave());
    final state = ref.watch(photoViewModelProvider);
    return PopScope<Capture>(
      canPop: !state.reading,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _photo.cancelReading();
      },
      child: Scaffold(
        backgroundColor: kit.ground,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: KitTile(
                    label: context.l10n.closeCamera,
                    raised: true,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const KitIcon(KitIcons.close, size: 20),
                  ),
                ),
              ),
              Expanded(child: _finder(context, state)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: state.photo == null
                    ? _aimingRow(context)
                    : _takenRow(context, state),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _finder(BuildContext context, PhotoState state) {
    final kit = context.kit;
    final l10n = context.l10n;
    final Widget picture;
    if (state.photo case final photo?) {
      picture = _Shot(photo);
    } else if (_session case final session?) {
      picture = session.preview(onFocus: (_) {});
    } else {
      picture = ColoredBox(
        color: kit.track,
        child: _cam == _Cam.opening
            ? Center(child: BusyDots(color: kit.inkSoft))
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _cameraTitle(l10n),
                        textAlign: TextAlign.center,
                        style: kit.body,
                      ),
                      const SizedBox(height: 14),
                      KitButton(
                        label: _cameraAction(l10n),
                        style: KitButtonStyle.card,
                        onTap: _fixCamera,
                      ),
                    ],
                  ),
                ),
              ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: kit.card,
          borderRadius: BorderRadius.circular(KitRadius.card),
          border: Border.all(color: kit.cardBorder),
          boxShadow: kit.cardShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KitRadius.rows),
          child: Stack(
            fit: StackFit.expand,
            children: [picture, if (state.reading) _reading(context)],
          ),
        ),
      ),
    );
  }

  Widget _reading(BuildContext context) {
    final kit = context.kit;
    return ColoredBox(
      color: kit.scrim,
      child: Center(
        child: Semantics(
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: floatingPanel(context),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                BusyDots(color: kit.inkSoft),
                Text(context.l10n.recognizing, style: kit.body),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _aimingRow(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        KitTile.fab(
          label: l10n.cameraGallery,
          onTap: _gallery,
          child: const KitIcon(KitIcons.gallery),
        ),
        KitPressable(
          label: l10n.cameraShoot,
          onTap: _session == null ? null : _shoot,
          builder: (context, pressed) => Opacity(
            opacity: _session == null ? 0.35 : 1,
            child: Container(
              width: 72,
              height: 72,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: pressed ? kit.pressedRaised : kit.raised,
                shape: BoxShape.circle,
                border: Border.all(color: kit.cardBorder),
                boxShadow: kit.fabShadow,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: kit.ink, width: 3),
                ),
              ),
            ),
          ),
        ),
        KitTile.fab(
          label: l10n.cameraLamp,
          dimmed: _session == null,
          onTap: _session == null ? null : _toggleLamp,
          dot: _torch,
          child: const KitIcon(KitIcons.lamp),
        ),
      ],
    );
  }

  Widget _takenRow(BuildContext context, PhotoState state) {
    final l10n = context.l10n;
    final busy = state.reading;
    final retake = Center(
      child: KitButton(
        label: l10n.retakePhoto,
        style: KitButtonStyle.quiet,
        onTap: busy ? null : _photo.retake,
      ),
    );
    final recognize = Opacity(
      opacity: busy ? 0.4 : 1,
      child: KitButton(
        label: l10n.recognize,
        style: KitButtonStyle.large,
        onTap: busy ? null : _recognize,
      ),
    );
    // Side by side only where neither word would be broken apart.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [recognize, const SizedBox(height: 4), retake],
            )
          : Row(
              children: [
                Expanded(child: retake),
                const SizedBox(width: 12),
                Expanded(child: recognize),
              ],
            ),
    );
  }
}

/// The taken photo; bytes that are no picture leave the frame empty.
class _Shot extends StatelessWidget {
  const _Shot(this.bytes);

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.kit.track,
    child: Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.expand(),
    ),
  );
}
