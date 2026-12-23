import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';

/// The edges of a scrolling list: the title above casts a shadow that grows over
/// the first 28 px of scrolling, and the last visible row melts into the surface
/// while there is more below. Wrap the scroll view; both are painted over it and
/// repaint only while they change.
class KitScrollEdges extends StatefulWidget {
  const KitScrollEdges({super.key, required this.child, this.surface});

  final Widget child;

  /// The colour the last row melts into: the card's by default, the grey of the
  /// group bed for grouped lists.
  final Color? surface;

  @override
  State<KitScrollEdges> createState() => _KitScrollEdgesState();
}

class _KitScrollEdgesState extends State<KitScrollEdges> {
  static const _reach = 28.0;

  final _above = ValueNotifier<double>(0);
  final _below = ValueNotifier<double>(0);

  @override
  void dispose() {
    _above.dispose();
    _below.dispose();
    super.dispose();
  }

  bool _read(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      _above.value = (metrics.extentBefore / _reach).clamp(0, 1).toDouble();
      _below.value = (metrics.extentAfter / _reach).clamp(0, 1).toDouble();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _read(n.metrics, n.depth),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _read(n.metrics, n.depth),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _EdgePainter(
                      above: _above,
                      below: _below,
                      surface: widget.surface ?? kit.card,
                      shadow: kit.headerShadow,
                      shade: kit.shade,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.above,
    required this.below,
    required this.surface,
    required this.shadow,
    required this.shade,
  }) : super(repaint: Listenable.merge([above, below]));

  static const _melt = 64.0;

  final ValueNotifier<double> above;
  final ValueNotifier<double> below;
  final Color surface;
  final List<BoxShadow> Function(double above) shadow;
  final Color shade;

  // The gradient depends on the size alone; its strength is the paint's alpha.
  Shader? _shader;
  Size? _shaderSize;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    if (above.value > 0) {
      // A strip just above the list, so only its shadow falls into view.
      final header = Rect.fromLTRB(-24, -40, size.width + 24, 0);
      for (final s in shadow(above.value)) {
        canvas.drawRect(header.shift(s.offset), s.toPaint());
      }
    }
    if (below.value > 0) {
      final height = size.height < _melt ? size.height : _melt;
      final rect = Rect.fromLTWH(0, size.height - height, size.width, height);
      if (_shaderSize != size) {
        _shaderSize = size;
        _shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.22, 0.46, 0.70, 0.92, 1],
          colors: [
            for (final a in const [0.0, 0.16, 0.5, 0.84, 1.0, 1.0])
              surface.withValues(alpha: a),
          ],
        ).createShader(rect);
      }
      canvas.drawRect(
        rect,
        Paint()
          ..shader = _shader
          ..color = shade.withValues(alpha: below.value),
      );
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.surface != surface || old.shade != shade;
}
