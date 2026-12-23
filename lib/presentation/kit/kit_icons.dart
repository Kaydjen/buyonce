import 'package:flutter/material.dart';

/// One stroke or fill of an icon, in a 24 unit box (16 for the small chevrons).
class _Shape {
  const _Shape(this.d, {this.fill = false, this.cut = false, this.width});

  /// SVG path data.
  final String d;

  /// Filled as well as stroked.
  final bool fill;

  /// Drawn in the colour behind the icon: a slot cut into a filled shape.
  final bool cut;

  final double? width;
}

/// The line icons of the kit; where Material's outlined one looks the same, use that.
enum KitIcons {
  menu(1.9, [_Shape('M5 9.25h14M5 14.75h9.5')]),
  camera(1.9, [
    _Shape(
      'M4 8.5A2.5 2.5 0 0 1 6.5 6h1.3a1.5 1.5 0 0 0 1.2-.6l.7-1A1.5 1.5 0 0 1 '
      '11 3.8h2a1.5 1.5 0 0 1 1.3.6l.7 1a1.5 1.5 0 0 0 1.2.6h1.3A2.5 2.5 0 0 1 '
      '20 8.5v8a2.5 2.5 0 0 1-2.5 2.5h-11A2.5 2.5 0 0 1 4 16.5v-8Z',
    ),
    _Shape('M8.75 12.5a3.25 3.25 0 1 0 6.5 0a3.25 3.25 0 1 0-6.5 0Z'),
  ]),
  microphone(1.9, [
    _Shape('M12 3a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3Z'),
    _Shape('M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21M9 21h6'),
  ]),
  check(2.2, [_Shape('M5 12.8 10 17.6 19.2 7')]),
  bell(1.9, [
    _Shape(
      'M6.2 16.5c1-1.2 1.3-2.6 1.3-5.6a4.5 4.5 0 0 1 9 0c0 3 .3 4.4 1.3 5.6Z',
      fill: true,
    ),
    _Shape('M10.3 20a2 2 0 0 0 3.4 0M12 4.2V6'),
  ]),
  send(1.5, [
    _Shape('M4.5 5.5 19.5 12 4.5 18.5 7.2 12 4.5 5.5Z', fill: true),
    _Shape('M7.2 12h6.3', cut: true, width: 1.9),
  ]),
  clock(1.8, [
    _Shape('M3.5 12a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0-17 0Z'),
    _Shape('M12 7.5V12l3 2'),
  ]),
  offline(1.8, [
    _Shape('M8.2 6.3A6.5 6.5 0 0 1 18 10.5h.5a4 4 0 0 1 2.4 7.2'),
    _Shape('M5.9 9.2A5 5 0 0 0 7 19h10M3.5 3.5l17 17'),
  ]),
  plus(2, [_Shape('M12 5v14M5 12h14')]),
  bookmark(1.85, [
    _Shape('M6 4h12a1 1 0 0 1 1 1v15l-7-4-7 4V5a1 1 0 0 1 1-1Z'),
  ]),
  users(1.9, [
    _Shape('M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2'),
    _Shape('M5.5 7a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0Z'),
    _Shape('M22 21v-2a4 4 0 0 0-3-3.87M16 3.5a3.5 3.5 0 0 1 0 7'),
  ]),
  sort(1.9, [
    _Shape('M7 5v14M3.5 15.5 7 19l3.5-3.5M17 19V5M13.5 8.5 17 5l3.5 3.5'),
  ]),
  settings(1.9, [
    _Shape('M9 12a3 3 0 1 0 6 0a3 3 0 1 0-6 0Z'),
    _Shape(
      'M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a'
      '1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a'
      '1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-'
      '2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 '
      '0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 '
      '1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.08a1.65 1.65 0 0 0 1-1.51V3a'
      '2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-'
      '.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.08a1.65 1.65 0 '
      '0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z',
    ),
  ]),
  history(1.9, [
    _Shape('M3.5 12a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0-17 0Z'),
    _Shape('M12 7.5V12l3 1.8'),
  ]),
  archive(1.9, [
    _Shape(
      'M4.5 4h15A1.5 1.5 0 0 1 21 5.5V7a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 '
      '3 7V5.5A1.5 1.5 0 0 1 4.5 4Z',
    ),
    _Shape('M5 8.5v9.5a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.5M10 13h4'),
  ]),
  pencil(1.9, [_Shape('M16.5 4.5a2.1 2.1 0 0 1 3 3L8.5 18.5 4 20l1.5-4.5Z')]),
  weight(1.9, [
    _Shape('M9.25 6a2.75 2.75 0 1 0 5.5 0a2.75 2.75 0 1 0-5.5 0Z'),
    _Shape(
      'M8.2 8.75h7.6a1.5 1.5 0 0 1 1.45 1.1l2.4 8.9A1.5 1.5 0 0 1 18.2 20.5H5.8'
      'a1.5 1.5 0 0 1-1.45-1.75l2.4-8.9a1.5 1.5 0 0 1 1.45-1.1Z',
    ),
  ]),
  trash(1.9, [
    _Shape('M4.5 7h15M9.5 7V5a1.5 1.5 0 0 1 1.5-1.5h2A1.5 1.5 0 0 1 14.5 5v2'),
    _Shape(
      'M6.5 7l.9 11.6a1.8 1.8 0 0 0 1.8 1.65h5.6a1.8 1.8 0 0 0 1.8-1.65L17.5 7',
    ),
  ]),
  close(2, [_Shape('M6 6l12 12M18 6 6 18')]),
  back(2, [_Shape('M15 6 9 12l6 6')]),
  chevron(2, [_Shape('M6 4l4 4-4 4')], box: 16),
  minus(2, [_Shape('M5 12h14')]),
  gallery(1.9, [
    _Shape(
      'M6.5 4.5h11a3 3 0 0 1 3 3v9a3 3 0 0 1-3 3h-11a3 3 0 0 1-3-3v-9a3 3 0 0 1 '
      '3-3Z',
    ),
    _Shape('M7.25 9.5a1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0-3 0Z'),
    _Shape('M5 18l5-5 3.5 3.5 2.5-2.5 4.5 4'),
  ]),
  lamp(1.9, [_Shape('M13 3 5 13.5h6L10 21l8-10.5h-6L13 3Z')]);

  const KitIcons(this.stroke, this._shapes, {this.box = 24});

  /// Line width in units of the box.
  final double stroke;
  final List<_Shape> _shapes;
  final double box;
}

/// Draws one of [KitIcons] in the current icon colour.
class KitIcon extends StatelessWidget {
  const KitIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.color,
    this.stroke,
    this.behind,
    this.outline = false,
    this.semanticLabel,
  });

  final KitIcons icon;
  final double size;
  final Color? color;

  /// Overrides the icon's own line width, in units of its box.
  final double? stroke;

  /// Colour of the slot cut into a filled icon (the surface it lies on).
  final Color? behind;

  /// A filled icon drawn as a line one: the send arrow while there is nothing to
  /// send.
  final bool outline;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final color =
        this.color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    final paint = CustomPaint(
      size: Size.square(size),
      painter: _KitIconPainter(
        icon,
        color,
        behind ?? Theme.of(context).colorScheme.surface,
        stroke ?? (outline ? 2 : icon.stroke),
        outline,
      ),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: paint)
        : Semantics(label: semanticLabel, image: true, child: paint);
  }
}

class _KitIconPainter extends CustomPainter {
  const _KitIconPainter(
    this.icon,
    this.color,
    this.behind,
    this.stroke,
    this.outline,
  );

  static final _paths = <String, Path>{};

  final KitIcons icon;
  final Color color;
  final Color behind;
  final double stroke;
  final bool outline;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / icon.box);
    for (final shape in icon._shapes) {
      final path = _paths[shape.d] ??= parseSvgPath(shape.d);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = outline ? stroke : shape.width ?? stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = shape.cut && !outline ? behind : color;
      if (shape.fill && !outline) canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_KitIconPainter old) =>
      old.icon != icon ||
      old.color != color ||
      old.behind != behind ||
      old.stroke != stroke ||
      old.outline != outline;
}

/// Reads the subset of SVG path data the icons use: M L H V C A Z, both cases.
Path parseSvgPath(String d) {
  final tokens = RegExp(r'[a-zA-Z]|-?(?:\d*\.)?\d+')
      .allMatches(d)
      .map((m) => m[0]!)
      .toList();
  final path = Path();
  var i = 0;
  var command = '';
  var x = 0.0;
  var y = 0.0;
  var startX = 0.0;
  var startY = 0.0;
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (RegExp(r'[a-zA-Z]').hasMatch(tokens[i])) command = tokens[i++];
    final relative = command == command.toLowerCase();
    final dx = relative ? x : 0.0;
    final dy = relative ? y : 0.0;
    switch (command.toUpperCase()) {
      case 'M':
        x = next() + dx;
        y = next() + dy;
        path.moveTo(x, y);
        startX = x;
        startY = y;
        // Further pairs after a move are lines.
        command = relative ? 'l' : 'L';
      case 'L':
        x = next() + dx;
        y = next() + dy;
        path.lineTo(x, y);
      case 'H':
        x = next() + dx;
        path.lineTo(x, y);
      case 'V':
        y = next() + dy;
        path.lineTo(x, y);
      case 'C':
        final x1 = next() + dx;
        final y1 = next() + dy;
        final x2 = next() + dx;
        final y2 = next() + dy;
        x = next() + dx;
        y = next() + dy;
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'A':
        final rx = next();
        final ry = next();
        final rotation = next();
        final large = next() != 0;
        final sweep = next() != 0;
        x = next() + dx;
        y = next() + dy;
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
        x = startX;
        y = startY;
      default:
        throw FormatException('Unsupported path command', d);
    }
  }
  return path;
}
