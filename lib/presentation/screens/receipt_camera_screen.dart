import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/utils/result.dart';
import '../../data/repositories/receipt_parsing_repository.dart';
import '../../data/services/camera_permission.dart';
import '../../data/services/receipt_camera.dart';
import '../../domain/models/gemini_outcome.dart';
import '../../l10n/l10n.dart';
import '../view_models/receipt/receipt_scan_view_model.dart';
import '../widgets/accent_dot.dart';
import '../widgets/inset.dart';
import '../widgets/panel.dart';
import '../widgets/plain_button.dart';
import '../widgets/problem_dialog.dart';
import '../widgets/raised_icon.dart';
import 'receipt_problem_dialogs.dart';
import 'receipt_scan_format.dart';

/// What the viewfinder shows.
enum _Cam { opening, live, denied, unavailable }

/// The camera for a receipt, on the page colour: the viewfinder is a raised card with
/// the picture cropped to fill it, three fixed places for the photos under it (a long
/// receipt is shot in parts), and the gallery, the shutter and "Read" in a row at the
/// bottom. Nothing appears, disappears or moves: what cannot be used is dimmed. Reading
/// dims only the viewfinder. Problems are centre dialogs. Photos live in the scan view
/// model, so they outlast a trip to another screen; they are in memory only.
class ReceiptCameraScreen extends ConsumerStatefulWidget {
  const ReceiptCameraScreen({super.key});

  @override
  ConsumerState<ReceiptCameraScreen> createState() =>
      _ReceiptCameraScreenState();
}

class _ReceiptCameraScreenState extends ConsumerState<ReceiptCameraScreen>
    with WidgetsBindingObserver {
  static const _fade = Duration(milliseconds: 300);

  CameraSession? _session;
  _Cam _cam = _Cam.opening;
  bool _opening = false;
  bool _torch = false;
  bool _shooting = false;

  /// The app is in the background (the camera is released); set on `paused` only, so
  /// the permission question and other short interruptions (`inactive`) leave the
  /// camera alone and cannot start an open/close loop.
  bool _away = false;
  int? _viewer;
  bool _dialogOpen = false;
  VoidCallback? _lastPick;

  ReceiptScanViewModel get _scan => ref.read(receiptScanProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scan.warmUp();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(announce: true));
  }

  Future<void> _open({required bool announce}) async {
    if (_opening) return;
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
        final denied = error == CameraError.denied;
        setState(() => _cam = denied ? _Cam.denied : _Cam.unavailable);
        if (announce) await _announceCamera();
    }
  }

  /// The dialog of a camera that cannot be used; Cancel leaves the viewfinder showing
  /// the same state with the same button.
  Future<void> _announceCamera() async {
    final l10n = context.l10n;
    final denied = _cam == _Cam.denied;
    final pressed = await _dialog(
      () => showProblemDialog(
        context,
        icon: Icons.no_photography_outlined,
        title: denied ? l10n.cameraDenied : l10n.cameraUnavailable,
        action: denied ? l10n.allowAccess : l10n.openGallery,
      ),
    );
    if (pressed && mounted) await _cameraAction();
  }

  /// The button of the viewfinder and of its dialog.
  Future<void> _cameraAction() async {
    if (_cam == _Cam.denied) return _allowAccess();
    if (_cam == _Cam.unavailable) return _gallery();
  }

  Future<void> _allowAccess() async {
    final permission = ref.read(cameraPermissionProvider);
    final answer = await permission.request();
    if (!mounted) return;
    switch (answer) {
      case CameraPermission.granted:
        await _open(announce: true);
      case CameraPermission.permanentlyDenied:
        // Only the settings can help; the camera is opened again when the app returns.
        await permission.openSettings();
      case CameraPermission.denied:
        break;
    }
  }

  /// Runs a dialog and keeps the controls under it quiet while it is open.
  Future<bool> _dialog(Future<bool> Function() show) async {
    if (mounted) setState(() => _dialogOpen = true);
    final pressed = await show();
    if (mounted) setState(() => _dialogOpen = false);
    return pressed;
  }

  /// The camera is released while the app is in the background and opened again on
  /// return (also after the settings page, where the permission may have been given).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _away = true;
      final old = _session;
      if (old != null) {
        setState(() {
          _session = null;
          _cam = _Cam.opening;
          _torch = false;
        });
        old.close();
      }
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      if (_session == null && _cam != _Cam.unavailable) {
        _open(announce: false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session?.close();
    super.dispose();
  }

  Future<void> _shoot() async {
    final session = _session;
    if (session == null ||
        _shooting ||
        !ref.read(receiptScanProvider).canAddPhoto) {
      return;
    }
    setState(() => _shooting = true);
    final shot = await session.capture();
    if (!mounted) return;
    setState(() => _shooting = false);
    if (shot case Ok(:final value)) _scan.addShot(value);
  }

  /// Several photos from the gallery, as many as there is room for.
  Future<void> _gallery() {
    _lastPick = _gallery;
    return _scan.addFromGallery();
  }

  /// An empty place: photos from the gallery, the first into that place.
  Future<void> _galleryInto(int slot) {
    _lastPick = () => _galleryInto(slot);
    return _scan.addFromGallery(into: slot);
  }

  Future<void> _read() => _scan.read(
    language: receiptLanguage(context),
    fallbackCurrency: receiptFallbackCurrency(context),
  );

  Future<void> _toggleTorch() async {
    final session = _session;
    if (session == null) return;
    final next = !_torch;
    await session.setTorch(next);
    if (mounted) setState(() => _torch = next);
  }

  /// Close and the system back: the viewer first, then a reading (stopped, photos
  /// kept), then the photos (asked about), then the screen.
  Future<void> _close() async {
    if (_viewer != null) {
      setState(() => _viewer = null);
      return;
    }
    final scan = ref.read(receiptScanProvider);
    if (scan.busy) {
      _scan.cancelRead();
      return;
    }
    if (scan.photos == 0) {
      Navigator.of(context).pop(false);
      return;
    }
    final l10n = context.l10n;
    final discard = await _dialog(
      () => showProblemDialog(
        context,
        icon: Icons.delete_outline,
        title: l10n.discardPhotos,
        action: l10n.discard,
      ),
    );
    if (discard && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _onProblem(GeminiOutcome problem) async {
    _scan.problemShown();
    await _dialog(() async {
      await showReceiptProblem(context, ref, problem);
      return true;
    });
  }

  Future<void> _onPickFailed() async {
    _scan.problemShown();
    final l10n = context.l10n;
    final again = await _dialog(
      () => showProblemDialog(
        context,
        icon: Icons.broken_image_outlined,
        title: l10n.couldntOpenPhoto,
        action: l10n.tryAgain,
      ),
    );
    if (again && mounted) _lastPick?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    final scan = ref.watch(receiptScanProvider);
    ref.listen(receiptScanProvider.select((s) => s.reviewReady), (_, ready) {
      if (ready) Navigator.of(context).pop(true);
    });
    ref.listen(receiptScanProvider.select((s) => s.problem), (_, problem) {
      if (problem != null) _onProblem(problem);
    });
    ref.listen(receiptScanProvider.select((s) => s.pickFailed), (_, failed) {
      if (failed) _onPickFailed();
    });
    final slots = _scan.slots;
    final canRead = scan.photos > 0 && !scan.busy && !_dialogOpen;
    // While reading, the viewfinder shows the first photo instead of the live picture.
    final reading = scan.busy ? _scan.photos.firstOrNull : null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: t.background,
        body: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        RaisedIcon(
                          key: const Key('cameraClose'),
                          label: l10n.closeCamera,
                          onPressed: _close,
                          child: const Icon(Icons.close),
                        ),
                        const Spacer(),
                        _Dim(
                          dim: _cam != _Cam.live || scan.busy,
                          child: RaisedIcon(
                            key: const Key('cameraTorch'),
                            label: l10n.cameraLamp,
                            onPressed: _cam == _Cam.live && !scan.busy
                                ? _toggleTorch
                                : null,
                            child: Icon(
                              _torch ? Icons.flash_on : Icons.flash_off,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: t.gutter,
                        vertical: 4,
                      ),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 3 / 4,
                          child: _Viewfinder(
                            key: const Key('cameraViewfinder'),
                            session: _session,
                            reading: reading,
                            cam: _cam,
                            fade: _fade,
                            status: scan.busy
                                ? (scan.slow
                                      ? l10n.stillReading
                                      : l10n.readingReceipt)
                                : null,
                            onAction: _cameraAction,
                            onFocus: (_) {},
                          ),
                        ),
                      ),
                    ),
                  ),
                  _Slots(
                    slots: slots,
                    retake: scan.retake,
                    busy: scan.busy,
                    onFilled: (i) {
                      if (scan.retake == i) {
                        _scan.cancelRetake();
                      } else {
                        setState(() => _viewer = i);
                      }
                    },
                    onEmpty: scan.canAddPhoto ? _galleryInto : null,
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(t.gutter, 4, t.gutter, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _Dim(
                              dim: !scan.canAddPhoto,
                              child: RaisedIcon(
                                key: const Key('cameraGallery'),
                                size: _ReadButton.size,
                                label: l10n.cameraGallery,
                                onPressed: scan.canAddPhoto ? _gallery : null,
                                child: const Icon(Icons.photo_library_outlined),
                              ),
                            ),
                          ),
                        ),
                        _Shutter(
                          key: const Key('cameraShutter'),
                          label: l10n.cameraShoot,
                          onPressed:
                              _session == null || !scan.canAddPhoto || _shooting
                              ? null
                              : _shoot,
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _Dim(
                              dim: !canRead,
                              child: _ReadButton(
                                key: const Key('cameraRead'),
                                label: l10n.readReceipt,
                                onPressed: canRead ? _read : null,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_viewer case final i? when slots[i] != null)
              Positioned.fill(
                child: _PhotoViewer(
                  key: const Key('photoViewer'),
                  photo: slots[i]!,
                  index: i,
                  onClose: _close,
                  onDelete: () {
                    final i = _viewer!;
                    setState(() => _viewer = null);
                    _scan.removePhoto(i);
                  },
                  onGallery: () {
                    final i = _viewer!;
                    setState(() => _viewer = null);
                    _lastPick = () => _scan.replaceFromGallery(i);
                    _scan.replaceFromGallery(i);
                  },
                  onRetake: () {
                    final i = _viewer!;
                    setState(() => _viewer = null);
                    _scan.startRetake(i);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A control that cannot be used right now looks dimmed and stays where it is.
class _Dim extends StatelessWidget {
  const _Dim({required this.dim, required this.child});

  final bool dim;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: dim ? 0.5 : 1, child: child);
}

/// The viewfinder card: a calm placeholder, the picture fading in over it, the state of a
/// camera that cannot be used (with its button), and the reading veil.
class _Viewfinder extends StatelessWidget {
  const _Viewfinder({
    super.key,
    required this.session,
    required this.reading,
    required this.cam,
    required this.fade,
    required this.status,
    required this.onAction,
    required this.onFocus,
  });

  final CameraSession? session;

  /// The photo being read: it takes the place of the live picture meanwhile.
  final Uint8List? reading;
  final _Cam cam;
  final Duration fade;

  /// The reading text, or null when nothing is being read.
  final String? status;
  final VoidCallback onAction;
  final void Function(Offset) onFocus;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final broken = cam == _Cam.denied || cam == _Cam.unavailable;
    return Panel(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: t.tint),
          Center(
            child: broken
                ? LayoutBuilder(
                    builder: (context, box) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: box.maxWidth - 32,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.no_photography_outlined,
                              size: 44,
                              color: t.muted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              cam == _Cam.denied
                                  ? l10n.cameraDenied
                                  : l10n.cameraUnavailable,
                              key: const Key('cameraState'),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium!.copyWith(
                                color: t.text,
                              ),
                            ),
                            const SizedBox(height: 16),
                            PlainButton(
                              key: const Key('cameraStateAction'),
                              raised: true,
                              label: cam == _Cam.denied
                                  ? l10n.allowAccess
                                  : l10n.openGallery,
                              onPressed: onAction,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Icon(Icons.photo_camera_outlined, size: 44, color: t.muted),
          ),
          // A new picture (also after the app was away) fades in over the placeholder.
          SizedBox.expand(
            key: const Key('cameraPreviewFade'),
            child: session == null
                ? null
                : TweenAnimationBuilder<double>(
                    key: ObjectKey(session),
                    tween: Tween(begin: 0, end: 1),
                    duration: fade,
                    builder: (_, value, child) =>
                        Opacity(opacity: value, child: child),
                    child: session!.preview(onFocus: onFocus),
                  ),
          ),
          if (reading case final photo?)
            Positioned.fill(
              child: Image.memory(
                photo,
                key: const Key('cameraReadingPhoto'),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(color: t.tint),
              ),
            ),
          if (status != null)
            Positioned.fill(
              child: AbsorbPointer(
                child: ColoredBox(
                  color: t.surface.withValues(alpha: 0.8),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            key: const Key('cameraBusy'),
                            color: t.text,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            status!,
                            key: const Key('cameraStatus'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium!.copyWith(
                              color: t.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Read": a raised round plate of the gallery's size with an arrow in it, and the
/// screen's accent dot in its corner while it can be used.
class _ReadButton extends StatelessWidget {
  const _ReadButton({super.key, required this.label, required this.onPressed});

  static const double size = 56;

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          RaisedIcon(
            label: label,
            size: size,
            onPressed: onPressed,
            child: const Icon(Icons.arrow_forward),
          ),
          if (onPressed != null)
            const Positioned(
              top: 8,
              right: 8,
              child: AccentDot(key: Key('cameraReadDot'), size: 9),
            ),
        ],
      ),
    );
  }
}

/// The shutter: a raised round plate with a ring in it.
class _Shutter extends StatelessWidget {
  const _Shutter({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Dim(
      dim: onPressed == null,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        child: Tooltip(
          message: label,
          child: GestureDetector(
            onTap: onPressed,
            child: Container(
              width: 76,
              height: 76,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.surface,
                shape: BoxShape.circle,
                boxShadow: t.raised(),
                border: t.depth > 0
                    ? null
                    : Border.all(color: t.line, width: t.lineWidth),
              ),
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.text, width: 3),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The three fixed places for the photos. A filled place opens its photo, an empty one
/// picks photos from the gallery (the first lands in it); the place being retaken is
/// outlined.
class _Slots extends StatelessWidget {
  const _Slots({
    required this.slots,
    required this.retake,
    required this.busy,
    required this.onFilled,
    required this.onEmpty,
  });

  /// The photos by place (null = empty).
  final List<Uint8List?> slots;
  final int? retake;
  final bool busy;
  final ValueChanged<int> onFilled;
  final ValueChanged<int>? onEmpty;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < slots.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _Dim(
                dim: busy,
                child: Semantics(
                  button: true,
                  label: l10n.receiptPhotoSlot(i + 1),
                  child: GestureDetector(
                    key: ValueKey('slot-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: busy
                        ? null
                        : slots[i] != null
                        ? () => onFilled(i)
                        : onEmpty == null
                        ? null
                        : () => onEmpty!(i),
                    child: DecoratedBox(
                      key: ValueKey('slotFrame-$i'),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(t.radiusRow + 4),
                        border: Border.all(
                          color: retake == i
                              ? t.text.withValues(alpha: 0.55)
                              : t.background,
                          width: 2.5,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: SizedBox(
                          width: 54,
                          height: 54,
                          child: slots[i] != null
                              ? _Thumb(bytes: slots[i]!)
                              : Inset(
                                  radius: t.radiusRow,
                                  child: Center(
                                    child: Text(
                                      '${i + 1}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium!
                                          .copyWith(color: t.muted),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.radiusRow),
        boxShadow: t.raised(0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radiusRow),
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => ColoredBox(color: t.tint),
        ),
      ),
    );
  }
}

/// One photo at full size, with what can be done to it.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({
    super.key,
    required this.photo,
    required this.index,
    required this.onClose,
    required this.onDelete,
    required this.onGallery,
    required this.onRetake,
  });

  final Uint8List photo;

  /// The place of the photo.
  final int index;
  final VoidCallback onClose;
  final VoidCallback onDelete;
  final VoidCallback onGallery;
  final VoidCallback onRetake;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    return ColoredBox(
      color: t.background,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  RaisedIcon(
                    key: const Key('viewerClose'),
                    label: l10n.closeCamera,
                    onPressed: onClose,
                    child: const Icon(Icons.close),
                  ),
                  Expanded(
                    child: Text(
                      '${index + 1} / ${ReceiptParsingRepository.maxPhotos}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium!
                          .copyWith(color: t.muted),
                    ),
                  ),
                  // Keeps the title in the middle.
                  const SizedBox(width: 52),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: t.gutter,
                  vertical: 4,
                ),
                child: Panel(
                  child: ColoredBox(
                    color: t.tint,
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 6,
                      child: SizedBox.expand(
                        child: Image.memory(
                          photo,
                          key: const Key('viewerPhoto'),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(t.gutter, 12, t.gutter, 16),
              child: Row(
                children: [
                  Expanded(
                    child: PlainButton(
                      key: const Key('viewerDelete'),
                      raised: true,
                      compact: true,
                      label: l10n.delete,
                      onPressed: onDelete,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PlainButton(
                      key: const Key('viewerGallery'),
                      raised: true,
                      compact: true,
                      label: l10n.cameraGallery,
                      onPressed: onGallery,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PlainButton(
                      key: const Key('viewerRetake'),
                      raised: true,
                      compact: true,
                      label: l10n.retakePhoto,
                      onPressed: onRetake,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
