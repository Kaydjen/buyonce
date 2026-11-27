import 'dart:math' as math;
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
import '../widgets/panel.dart';
import '../widgets/plain_button.dart';
import '../widgets/problem_dialog.dart';
import '../widgets/raised_icon.dart';
import 'receipt_problem_dialogs.dart';
import 'receipt_scan_format.dart';

/// What the viewfinder shows.
enum _Cam { opening, live, denied, unavailable }

/// The camera for a receipt, on the page colour: the viewfinder is a raised card that
/// fills the space between the bar and the buttons, with the picture cropped to fill it.
/// The photos (up to five; a long receipt is shot in parts) sit in a column on a plate in
/// the card's top-left corner, each one growing in its place as it is taken. The gallery, the shutter and "Read" are in a row at the bottom. What cannot
/// be used is dimmed. Reading shows the first photo as it is and a flat pill that
/// slides up from the bottom of the card. Problems are centre dialogs. Photos live in the
/// scan view model, so they outlast a trip to another screen; they are in memory only.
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

  /// How many times a photo arrived at each place: a new number plays the thumbnail's
  /// arrival again (a new shot, a gallery pick, a replacement).
  final Map<int, int> _arrivals = {};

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
    if (shot case Ok(:final value)) {
      final retake = ref.read(receiptScanProvider).retake;
      if (_scan.addShot(value)) {
        _arrive([retake ?? _scan.photos.length - 1]);
      }
    }
  }

  /// Several photos from the gallery, as many as there is room for.
  Future<void> _gallery() async {
    _lastPick = _gallery;
    final retake = ref.read(receiptScanProvider).retake;
    final added = await _scan.addFromGallery();
    if (!mounted || added == 0) return;
    final end = _scan.photos.length;
    _arrive(
      retake != null ? [retake] : [for (var i = end - added; i < end; i++) i],
    );
  }

  /// The viewer's Gallery: one photo replaces the photo at [index].
  Future<void> _replace(int index) async {
    _lastPick = () => _replace(index);
    if (await _scan.replaceFromGallery(index) && mounted) {
      _arrive([index]);
    }
  }

  /// The photos at [indices] (new, or replaced) arrive in their places.
  void _arrive(List<int> indices) => setState(() {
    for (final i in indices) {
      _arrivals[i] = (_arrivals[i] ?? 0) + 1;
    }
  });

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
    final photos = scan.photos == 0 ? const <Uint8List>[] : _scan.photos;
    final canRead = scan.photos > 0 && !scan.busy && !_dialogOpen;
    // While reading, the viewfinder shows the first photo instead of the live picture.
    final reading = scan.busy ? photos.firstOrNull : null;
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
                      padding: EdgeInsets.fromLTRB(t.gutter, 4, t.gutter, 8),
                      child: _Viewfinder(
                        key: const Key('cameraViewfinder'),
                        session: _session,
                        reading: reading,
                        cam: _cam,
                        fade: _fade,
                        status: scan.busy
                            ? (scan.slow
                                  ? l10n.stillReading
                                  : l10n.readingReceipt(photos.length))
                            : null,
                        photos: photos,
                        retake: scan.retake,
                        busy: scan.busy,
                        arrivals: _arrivals,
                        onThumb: (i) {
                          if (scan.retake == i) {
                            _scan.cancelRetake();
                          } else {
                            setState(() => _viewer = i);
                          }
                        },
                        onAction: _cameraAction,
                        onFocus: (_) {},
                      ),
                    ),
                  ),
                  Padding(
                    // Room for the shutter's light halo, which would otherwise
                    // lie over the bottom of the picture.
                    padding: EdgeInsets.fromLTRB(t.gutter, 8, t.gutter, 16),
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
            if (_viewer case final i? when i < photos.length)
              Positioned.fill(
                child: _PhotoViewer(
                  key: const Key('photoViewer'),
                  photo: photos[i],
                  index: i,
                  count: photos.length,
                  onClose: _close,
                  onDelete: () {
                    final i = _viewer!;
                    setState(() {
                      _viewer = null;
                      _arrivals.clear();
                    });
                    _scan.removePhoto(i);
                  },
                  onGallery: () {
                    final i = _viewer!;
                    setState(() => _viewer = null);
                    _replace(i);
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
/// camera that cannot be used (with its button), the photos' plate in the top-left
/// corner, and while reading the pill at the bottom (the photo stays as it is).
class _Viewfinder extends StatelessWidget {
  const _Viewfinder({
    super.key,
    required this.session,
    required this.reading,
    required this.cam,
    required this.fade,
    required this.status,
    required this.photos,
    required this.retake,
    required this.busy,
    required this.arrivals,
    required this.onThumb,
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
  final List<Uint8List> photos;
  final int? retake;
  final bool busy;
  final Map<int, int> arrivals;
  final ValueChanged<int> onThumb;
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
          // Nothing is tapped through to the camera while reading; no veil is drawn.
          if (status != null) const Positioned.fill(child: AbsorbPointer()),
          Positioned.fill(
            key: const ValueKey('photoPlate'),
            child: _Plate(
              photos: photos,
              retake: retake,
              busy: busy,
              arrivals: arrivals,
              onTap: onThumb,
            ),
          ),
          Positioned.fill(
            key: const ValueKey('readingPill'),
            child: _ReadingPill(status: status),
          ),
        ],
      ),
    );
  }
}

/// The reading message: a flat pill in the page colour (no shadow), like the toast, that
/// slides up from the bottom of the viewfinder and fades in when a reading starts, and
/// goes back down when it ends.
class _ReadingPill extends StatefulWidget {
  const _ReadingPill({required this.status});

  /// The text, or null when nothing is being read.
  final String? status;

  @override
  State<_ReadingPill> createState() => _ReadingPillState();
}

class _ReadingPillState extends State<_ReadingPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );

  /// The last text, kept while the pill slides away.
  String? _text;

  @override
  void initState() {
    super.initState();
    _text = widget.status;
    if (_text != null) _controller.forward();
  }

  @override
  void didUpdateWidget(_ReadingPill old) {
    super.didUpdateWidget(old);
    if (widget.status != null) {
      _text = widget.status;
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final text = _text;
          if (text == null ||
              (_controller.isDismissed && widget.status == null)) {
            return const SizedBox.shrink();
          }
          final v = Curves.easeOutCubic.transform(_controller.value);
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FractionalTranslation(
                translation: Offset(0, (1 - v) * 2),
                child: Opacity(
                  opacity: v,
                  child: DecoratedBox(
                    key: const Key('cameraPill'),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(t.radiusButton),
                      border: t.depth == 0
                          ? Border.all(color: t.line, width: t.lineWidth)
                          : null,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              key: const Key('cameraBusy'),
                              strokeWidth: 2,
                              color: t.text,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              text,
                              key: const Key('cameraStatus'),
                              style: theme.textTheme.bodyMedium!.copyWith(
                                color: t.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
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
                // As soft as the other plates: a full one spills onto the picture.
                boxShadow: t.raised(0.5),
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

/// The photos' plate in the top-left corner of the viewfinder: a surface that shares the
/// card's corner and flows into the page colour, with the thumbnails in a column on it,
/// top to bottom. It grows and shrinks with the number of photos; no photo, no plate.
/// The thumbnails are scaled down so that five of them never take more than 70% of the
/// card's height.
class _Plate extends StatelessWidget {
  const _Plate({
    required this.photos,
    required this.retake,
    required this.busy,
    required this.arrivals,
    required this.onTap,
  });

  static const double thumbWidth = 44;
  static const double thumbHeight = 58;
  static const double gap = 8;
  static const double padding = 8;

  /// The outline around a thumbnail (inside its box), clear except for a retake.
  static const double rim = 2.5;

  final List<Uint8List> photos;
  final int? retake;
  final bool busy;

  /// How many times a photo arrived at each place (see the screen's `_arrivals`).
  final Map<int, int> arrivals;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    const most = ReceiptParsingRepository.maxPhotos;
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxHeight * 0.7 - 2 * padding - (most - 1) * gap;
        final scale = (room / (most * thumbHeight)).clamp(0.4, 1.0);
        final w = thumbWidth * scale;
        final h = thumbHeight * scale;
        final n = photos.length;
        final target = n == 0
            ? Size.zero
            : Size(w + 2 * padding, n * h + (n - 1) * gap + 2 * padding);
        return Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: TweenAnimationBuilder<Size?>(
                tween: SizeTween(end: target),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                builder: (_, size, _) => CustomPaint(
                  key: const Key('cameraPlate'),
                  size: size ?? Size.zero,
                  painter: _PlatePainter(
                    color: t.surface,
                    radius: t.radiusCard,
                    fillet: t.radiusCard / 2,
                  ),
                ),
              ),
            ),
            for (var i = 0; i < n; i++)
              Positioned(
                left: padding,
                top: padding + i * (h + gap),
                width: w,
                height: h,
                child: _Arrival(
                  key: ValueKey('arrival-$i-${arrivals[i] ?? 0}'),
                  child: Opacity(
                    opacity: busy ? 0.5 : 1,
                    child: Semantics(
                      button: true,
                      label: l10n.receiptPhotoSlot(i + 1),
                      child: GestureDetector(
                        key: ValueKey('slot-$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: busy ? null : () => onTap(i),
                        child: DecoratedBox(
                          key: ValueKey('slotFrame-$i'),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              _Thumb.radius(t) + rim,
                            ),
                            border: Border.all(
                              color: retake == i
                                  ? t.text.withValues(alpha: 0.55)
                                  : t.surface.withValues(alpha: 0),
                              width: rim,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(rim),
                            child: _Thumb(bytes: photos[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The plate's outline: the card's corner, a rounded free corner at the bottom right,
/// and a concave fillet at each of the two junctions with the card's edges, so that the
/// plate reads as the page flowing into the viewfinder.
class _PlatePainter extends CustomPainter {
  const _PlatePainter({
    required this.color,
    required this.radius,
    required this.fillet,
  });

  final Color color;
  final double radius;
  final double fillet;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final r = math.min(radius, math.min(w, h) / 2);
    final f = math.min(fillet, math.min(w, h) - r);
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w + f, 0)
      ..arcToPoint(Offset(w, f), radius: Radius.circular(f), clockwise: false)
      ..lineTo(w, h - r)
      ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
      ..lineTo(f, h)
      ..arcToPoint(
        Offset(0, h + f),
        radius: Radius.circular(f),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlatePainter old) =>
      color != old.color || radius != old.radius || fillet != old.fillet;
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.bytes});

  final Uint8List bytes;

  /// The rounding of a thumbnail.
  static double radius(AppTokens t) => t.radiusCard / 2;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius(t)),
        boxShadow: t.raised(0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius(t)),
        child: SizedBox.expand(
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => ColoredBox(color: t.tint),
          ),
        ),
      ),
    );
  }
}

/// A thumbnail arriving in its place: it grows from a little smaller and fades in.
class _Arrival extends StatelessWidget {
  const _Arrival({super.key, required this.child});

  static const duration = Duration(milliseconds: 220);

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: duration,
    curve: Curves.easeOutCubic,
    builder: (_, v, child) => Opacity(
      opacity: v,
      child: Transform.scale(scale: 0.7 + 0.3 * v, child: child),
    ),
    child: child,
  );
}

/// One photo at full size, with what can be done to it.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({
    super.key,
    required this.photo,
    required this.index,
    required this.count,
    required this.onClose,
    required this.onDelete,
    required this.onGallery,
    required this.onRetake,
  });

  final Uint8List photo;

  /// The place of the photo in the list, and how many photos there are.
  final int index;
  final int count;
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
                      '${index + 1} / $count',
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
