import 'dart:ui' as ui show Image;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../core/theme/kit_tokens.dart';

/// Stands the two cards in depth. A change of [progress] only repaints: nothing is
/// rebuilt or laid out, and while the cards turn each is drawn as one picture of
/// itself. What changes on a card during a turn shows when it is over.
class DeckStage extends MultiChildRenderObjectWidget {
  DeckStage({
    super.key,
    required this.progress,
    required this.tokens,
    required this.pixelRatio,
    required Widget left,
    required Widget right,
  }) : super(
         children: [
           DeckFace(child: left),
           DeckFace(child: right),
         ],
       );

  final Animation<double> progress;
  final KitTokens tokens;

  /// Physical pixels per logical one, for the pictures of the cards.
  final double pixelRatio;

  /// How much narrower and lower a card is than the stage.
  static const inset = Size(56, 36);

  @override
  RenderDeckStage createRenderObject(BuildContext context) =>
      RenderDeckStage(progress, tokens, pixelRatio);

  @override
  void updateRenderObject(BuildContext context, RenderDeckStage renderObject) {
    renderObject
      ..progress = progress
      ..tokens = tokens
      ..pixelRatio = pixelRatio;
  }
}

/// One card, in a layer of its own that can be taken as a picture.
class DeckFace extends SingleChildRenderObjectWidget {
  const DeckFace({super.key, super.child});

  @override
  RenderDeckFace createRenderObject(BuildContext context) => RenderDeckFace();
}

class RenderDeckFace extends RenderRepaintBoundary {
  /// An empty rim around the picture keeps the edges of a tilted card smooth.
  static const rim = 2.0;

  var _painted = false;

  @override
  void markNeedsPaint() {
    _painted = false;
    super.markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _painted = true;
  }

  /// Null when the layer does not hold what the card shows now.
  ui.Image? picture(double pixelRatio) {
    final own = layer;
    if (!_painted || own is! OffsetLayer) return null;
    return own.toImageSync(
      (Offset.zero & size).inflate(rim),
      pixelRatio: pixelRatio,
    );
  }
}

class _CardData extends ContainerBoxParentData<RenderBox> {}

class RenderDeckStage extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _CardData> {
  RenderDeckStage(this._progress, this._tokens, this._pixelRatio);

  static const _perspective = 950.0;
  static const _radius = Radius.circular(KitRadius.card);

  final _layers = [
    LayerHandle<TransformLayer>(),
    LayerHandle<TransformLayer>(),
  ];

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (value == _progress) return;
    if (attached) _progress.removeListener(_moved);
    _progress = value;
    if (attached) _progress.addListener(_moved);
    _moved();
  }

  KitTokens _tokens;
  set tokens(KitTokens value) {
    if (value == _tokens) return;
    _tokens = value;
    _dropPictures();
    markNeedsPaint();
  }

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    _dropPictures();
    markNeedsPaint();
  }

  /// The cards as they were when the turn began; only during a turn.
  final _pictures = <ui.Image?>[null, null];

  void _dropPictures() {
    for (var i = 0; i < _pictures.length; i++) {
      _pictures[i]?.dispose();
      _pictures[i] = null;
    }
  }

  void _moved() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CardData) child.parentData = _CardData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_moved);
  }

  @override
  void detach() {
    _progress.removeListener(_moved);
    super.detach();
  }

  @override
  void dispose() {
    _dropPictures();
    for (final layer in _layers) {
      layer.layer = null;
    }
    super.dispose();
  }

  Size get _card => Size(
    (size.width - DeckStage.inset.width).clamp(0, double.infinity).toDouble(),
    (size.height - DeckStage.inset.height).clamp(0, double.infinity).toDouble(),
  );

  @override
  void performLayout() {
    size = constraints.biggest;
    _dropPictures();
    final card = BoxConstraints.tight(_card);
    var child = firstChild;
    while (child != null) {
      child.layout(card);
      child = childAfter(child);
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// Maps card coordinates of card [index] to the stage.
  Matrix4 _transform(int index) {
    final p = _progress.value;
    final card = _card;
    final reach = card.width - 6;
    final double x, z, turn;
    if (index == 0) {
      x = lerpDouble(-16, -reach, p)!;
      z = lerpDouble(-40, -85, p)!;
      turn = lerpDouble(13, 18, p)!;
    } else {
      x = lerpDouble(reach, 16, p)!;
      z = lerpDouble(-85, -40, p)!;
      turn = lerpDouble(-18, -13, p)!;
    }
    return Matrix4.translationValues(size.width / 2, size.height / 2, 0)
      ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / _perspective))
      ..multiply(Matrix4.translationValues(x, 0, z))
      ..multiply(Matrix4.rotationY(turn * 3.141592653589793 / 180))
      ..multiply(
        Matrix4.translationValues(-card.width / 2, -card.height / 2, 0),
      );
  }

  /// Back card first.
  List<int> get _order => _progress.value < 0.5 ? const [1, 0] : const [0, 1];

  RenderBox _child(int index) => index == 0 ? firstChild! : lastChild!;

  @override
  void paint(PaintingContext context, Offset offset) {
    final p = _progress.value.clamp(0.0, 1.0);
    final turning = p != 0 && p != 1;
    if (!turning) _dropPictures();
    for (final index in _order) {
      final front = index == 0 ? 1 - p : p;
      final opacity = 0.7 + 0.3 * front;
      final card = _child(index);
      _layers[index].layer = context.pushTransform(
        needsCompositing,
        offset,
        _transform(index),
        (context, offset) {
          final shape = RRect.fromRectAndRadius(offset & card.size, _radius);
          _paintShadow(context.canvas, shape, front, opacity);
          final picture = turning ? _pictureOf(index) : null;
          if (picture == null) {
            context.paintChild(card, offset);
          } else {
            context.canvas.drawImageRect(
              picture,
              Offset.zero &
                  Size(picture.width.toDouble(), picture.height.toDouble()),
              (offset & card.size).inflate(RenderDeckFace.rim),
              Paint()..filterQuality = FilterQuality.low,
            );
          }
          // A veil of the page colour looks like a faded card and needs no
          // offscreen buffer for the whole list.
          if (opacity < 1) {
            context.canvas.drawRRect(
              shape,
              Paint()..color = _tokens.ground.withValues(alpha: 1 - opacity),
            );
          }
        },
        oldLayer: _layers[index].layer,
      );
    }
  }

  ui.Image? _pictureOf(int index) => _pictures[index] ??=
      (_child(index) as RenderDeckFace).picture(_pixelRatio);

  void _paintShadow(Canvas canvas, RRect shape, double front, double opacity) {
    final far = _tokens.cardShadow;
    final near = _tokens.cardFocusedShadow;
    for (final shadow in BoxShadow.lerpList(far, near, front)!) {
      canvas.drawRRect(
        shape.shift(shadow.offset),
        shadow.toPaint()
          ..color = shadow.color.withValues(alpha: shadow.color.a * opacity),
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final index in _order.reversed) {
      final card = _child(index);
      final hit = result.addWithPaintTransform(
        transform: _transform(index),
        position: position,
        hitTest: (result, position) => card.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }

  /// The space beside the cards takes fingers too.
  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform(child == firstChild ? 0 : 1));
  }
}
