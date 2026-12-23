import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Two boxes, one above the other, that share a limited height: each takes what its
/// content needs; when both do not fit, the shorter one keeps its own and the other
/// takes the rest, or they halve it.
class SplitHeight extends MultiChildRenderObjectWidget {
  SplitHeight({
    super.key,
    required Widget first,
    required Widget second,
    this.gap = 10,
  }) : super(children: [first, second]);

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSplit(gap);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSplit).gap = gap;
}

class _Slot extends ContainerBoxParentData<RenderBox> {}

class _RenderSplit extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Slot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Slot> {
  _RenderSplit(this._gap);

  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Slot) child.parentData = _Slot();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final first = firstChild!;
    final second = childAfter(first)!;
    final room = max(0.0, constraints.maxHeight - _gap);
    var one = first.getMaxIntrinsicHeight(width);
    var two = second.getMaxIntrinsicHeight(width);
    if (one + two > room) {
      if (one <= room / 2) {
        two = room - one;
      } else if (two <= room / 2) {
        one = room - two;
      } else {
        one = two = room / 2;
      }
    }
    first.layout(
      BoxConstraints.tightFor(width: width, height: one),
      parentUsesSize: true,
    );
    second.layout(
      BoxConstraints.tightFor(width: width, height: two),
      parentUsesSize: true,
    );
    (first.parentData! as _Slot).offset = Offset.zero;
    (second.parentData! as _Slot).offset = Offset(0, one + _gap);
    size = constraints.constrain(Size(width, one + _gap + two));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
