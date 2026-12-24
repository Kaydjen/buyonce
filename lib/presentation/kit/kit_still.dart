import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/theme/kit_tokens.dart';

/// Draws [child] as one picture while a dialog or a sheet lies over its page: tilted
/// cards and wide shadows are too much for a phone to draw again in every frame of an
/// animation above them. The picture is taken anew when the child is rebuilt.
class KitStillUnderDialog extends StatefulWidget {
  const KitStillUnderDialog({super.key, required this.child});

  final Widget child;

  @override
  State<KitStillUnderDialog> createState() => _KitStillUnderDialogState();
}

class _KitStillUnderDialogState extends State<KitStillUnderDialog> {
  /// What moved on the page when it was covered comes to rest first.
  static const _settle = Duration(milliseconds: 400);

  final _picture = SnapshotController();
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The colours may have changed.
    context.kit;
    _picture.clear();
    if (ModalRoute.isCurrentOf(context) ?? true) {
      _timer?.cancel();
      _timer = null;
      _picture.allowSnapshotting = false;
    } else {
      _timer ??= Timer(_settle, () => _picture.allowSnapshotting = true);
    }
  }

  @override
  void didUpdateWidget(KitStillUnderDialog old) {
    super.didUpdateWidget(old);
    _picture.clear();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SnapshotWidget(controller: _picture, child: widget.child);
}

/// A rounded plate with a wide shadow, drawn once and then kept as a picture.
class KitStillPlate extends StatefulWidget {
  const KitStillPlate({
    super.key,
    required this.color,
    required this.radius,
    required this.shadow,
    required this.child,
  });

  final Color color;
  final double radius;
  final List<BoxShadow> shadow;
  final Widget child;

  @override
  State<KitStillPlate> createState() => _KitStillPlateState();
}

class _KitStillPlateState extends State<KitStillPlate> {
  final _picture = SnapshotController(allowSnapshotting: true);

  @override
  void didUpdateWidget(KitStillPlate old) {
    super.didUpdateWidget(old);
    if (old.color != widget.color || old.radius != widget.radius) {
      _picture.clear();
    }
  }

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The picture must hold the whole shadow.
    var rim = 0.0;
    for (final s in widget.shadow) {
      final reach = s.blurRadius * 1.5 + s.spreadRadius + s.offset.distance;
      if (reach > rim) rim = reach;
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -rim,
          top: -rim,
          right: -rim,
          bottom: -rim,
          child: IgnorePointer(
            child: SnapshotWidget(
              controller: _picture,
              child: Padding(
                padding: EdgeInsets.all(rim),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(widget.radius),
                    boxShadow: widget.shadow,
                  ),
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}
