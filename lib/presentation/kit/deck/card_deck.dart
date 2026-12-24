import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/kit_tokens.dart';
import '../../widgets/haptics.dart';
import '../kit_buttons.dart';
import '../kit_icons.dart';
import 'deck_list.dart';
import 'deck_models.dart';
import 'deck_stage.dart';

export 'deck_models.dart';
export 'deck_row.dart';

/// Two lists on two cards standing in depth, one in front.
///
/// A sideways drag turns to the other card. Dragging where there is no card to
/// turn to (right on the left one, left on the right one) moves the row under
/// the finger to the other list. Holding a row lifts it: moving reorders, letting
/// go asks for its menu. The deck changes no data: it reports, and shows what the
/// caller passes back. Row builders may be called twice at once (a lifted row is
/// drawn as a copy), so they must not hold global keys.
class CardDeck extends StatefulWidget {
  const CardDeck({
    super.key,
    required this.left,
    required this.right,
    required this.labels,
    this.controller,
    this.initialSide = DeckSide.left,
    this.onSideChanged,
    this.onRowTap,
    this.onRowSwiped,
    this.onRowReordered,
    this.onRowMenu,
  });

  final DeckCardData left;
  final DeckCardData right;
  final DeckActionLabels labels;
  final DeckController? controller;

  /// Used without a [controller].
  final DeckSide initialSide;

  final ValueChanged<DeckSide>? onSideChanged;
  final void Function(DeckSide side, String id)? onRowTap;

  /// The row left [side] for the other card. The caller moves it in its data.
  final void Function(DeckSide side, String id)? onRowSwiped;

  /// [rowIds] are all rows of the card in their new order.
  final void Function(DeckSide side, String id, List<String> rowIds)?
  onRowReordered;

  /// The row stays lifted until the returned future completes.
  final Future<void> Function(DeckSide side, String id, RowMenuAnchor anchor)?
  onRowMenu;

  @override
  State<CardDeck> createState() => _CardDeckState();
}

enum _Phase {
  idle,

  /// Down, direction not decided.
  pending,
  page,
  row,
  lifted,

  /// Left to the scroll view.
  ignored,
}

class _CardDeckState extends State<CardDeck>
    with SingleTickerProviderStateMixin {
  static const _holdDelay = Duration(milliseconds: 350);
  static const _holdSlop = 10.0;
  static const _reorderSlop = 8.0;
  static const _horizontalLock = 6.0;
  static const _verticalLock = 10.0;
  static const _pageVelocity = 0.28;
  static const _pageThreshold = 0.3;
  static const _rowThreshold = 68.0;

  final _lists = {
    DeckSide.left: GlobalKey<DeckListState>(),
    DeckSide.right: GlobalKey<DeckListState>(),
  };
  late final _recognizer = _DeckRecognizer(this);
  DeckController? _ownController;
  late final AnimationController _progress;
  late final ValueNotifier<DeckSide> _front;

  var _phase = _Phase.idle;

  /// What the finger landed on, noted by the listeners below the recognizer.
  DeckSide? _landedCard;
  String? _landedRow;

  DeckSide? _side;
  String? _row;
  var _start = Offset.zero;
  var _finger = Offset.zero;
  var _startProgress = 0.0;
  var _origin = 0.0;
  var _offset = 0.0;
  var _moved = false;
  var _won = false;
  var _tapWaiting = false;
  Timer? _hold;
  final _samples = <(Duration, double)>[];

  DeckController get _controller =>
      widget.controller ??
      (_ownController ??= DeckController(initialSide: widget.initialSide));

  DeckListState? _list(DeckSide? side) => _lists[side]?.currentState;

  @override
  void initState() {
    super.initState();
    final value = _controller.side == DeckSide.left ? 0.0 : 1.0;
    _progress = AnimationController(
      vsync: this,
      value: value,
      animationBehavior: AnimationBehavior.preserve,
    )..addListener(_turned);
    _front = ValueNotifier(_controller.side);
    _controller.attach(_turnTo);
    _controller.moved(value);
  }

  @override
  void didUpdateWidget(CardDeck old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _ownController)?.attach(null);
      _controller.attach(_turnTo);
      _turnTo(_controller.side);
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _recognizer.dispose();
    _controller.attach(null);
    _ownController?.dispose();
    _progress.dispose();
    _front.dispose();
    super.dispose();
  }

  void _turned() {
    _controller.moved(_progress.value);
    _front.value = _progress.value < 0.5 ? DeckSide.left : DeckSide.right;
  }

  void _turnTo(DeckSide side) {
    if (_controller.sideChosen(side)) widget.onSideChanged?.call(side);
    _progress.animateTo(
      side == DeckSide.left ? 0 : 1,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// A finger can stop a turn half way and then do nothing with it.
  void _settle() {
    final p = _progress.value;
    if (!_progress.isAnimating && p != 0 && p != 1) _turnTo(_controller.side);
  }

  // The gesture.

  void _down(PointerDownEvent event) {
    _progress.stop();
    _phase = _Phase.pending;
    _start = _finger = event.position;
    _startProgress = _progress.value;
    _side = _landedCard;
    _row = _landedRow;
    _landedCard = null;
    _landedRow = null;
    _moved = false;
    _won = false;
    _tapWaiting = false;
    _samples
      ..clear()
      ..add((event.timeStamp, event.position.dx));
    final side = _side;
    final id = _row;
    final settled = _startProgress == 0 || _startProgress == 1;
    if (id == null || side != _front.value || !settled) return;
    final list = _list(side);
    final row = list?.rowById(id);
    if (row == null) return;
    list!.pressed.value = id;
    if (row.canLift) _hold = Timer(_holdDelay, _lift);
  }

  void _unpress() => _list(_side)?.pressed.value = null;

  void _lift() {
    final id = _row;
    if (_phase != _Phase.pending || _moved || id == null) return;
    if (!(_list(_side)?.lift(id, _finger) ?? false)) return;
    _phase = _Phase.lifted;
    _recognizer.claim();
    Haptics.tick(context);
  }

  void _move(PointerMoveEvent event) {
    _finger = event.position;
    _samples.add((event.timeStamp, _finger.dx));
    _samples.removeWhere(
      (s) => event.timeStamp - s.$1 > const Duration(milliseconds: 100),
    );
    switch (_phase) {
      case _Phase.pending:
        _decide();
      case _Phase.page:
        final width = context.size!.width - DeckStage.inset.width;
        final distance = width * 0.9 < 240 ? 240.0 : width * 0.9;
        _progress.value = (_startProgress - (_finger.dx - _origin) / distance)
            .clamp(0, 1)
            .toDouble();
      case _Phase.row:
        _dragRow();
      case _Phase.lifted:
        if ((_finger - _start).distance > _reorderSlop) _moved = true;
        if (_moved) _list(_side)?.liftMove(_finger);
      case _Phase.idle || _Phase.ignored:
        break;
    }
  }

  void _decide() {
    final delta = _finger - _start;
    final dx = delta.dx.abs();
    final dy = delta.dy.abs();
    if (delta.distance > _holdSlop) {
      _hold?.cancel();
      _moved = true;
      _unpress();
    }
    if (dx >= _horizontalLock && dx >= dy * 0.75) {
      _hold?.cancel();
      _moved = true;
      _unpress();
      final nowhere =
          (_startProgress == 0 && delta.dx > 0) ||
          (_startProgress == 1 && delta.dx < 0);
      _origin = _start.dx + delta.dx.sign * _horizontalLock;
      if (!nowhere) {
        _phase = _Phase.page;
        _recognizer.claim();
        return;
      }
      final id = _row;
      final row = id == null ? null : _list(_side)?.rowById(id);
      // Nothing to move: stay undecided, the finger may still turn back.
      if (row == null || !row.canSwipe || _side != _front.value) return;
      _phase = _Phase.row;
      _recognizer.claim();
      _dragRow();
    } else if (dy >= _verticalLock && dy > dx * 1.25) {
      _hold?.cancel();
      _unpress();
      _phase = _Phase.ignored;
      _recognizer.release();
    }
  }

  double get _rowDirection => _side == DeckSide.left ? 1 : -1;

  void _dragRow() {
    final raw = (_finger.dx - _origin) * _rowDirection;
    _offset = raw < 0 ? raw * 0.12 : raw;
    _list(_side)?.drag(_row!, _offset * _rowDirection);
  }

  /// Logical pixels per millisecond; a finger that rested has none.
  double _velocity(Duration now) {
    if (_samples.isEmpty) return 0;
    final (lastTime, lastX) = _samples.last;
    final (firstTime, firstX) = _samples.first;
    final span = (lastTime - firstTime).inMicroseconds / 1000;
    if ((now - lastTime).inMilliseconds > 80 || span < 8) return 0;
    return (lastX - firstX) / span;
  }

  void _up(PointerUpEvent event) {
    _hold?.cancel();
    _unpress();
    final phase = _phase;
    _phase = _Phase.idle;
    switch (phase) {
      case _Phase.pending:
        if (_moved) {
          _settle();
        } else if (_won) {
          _tap();
        } else {
          // Something inside the row (an amount, a button) may still take it.
          _tapWaiting = true;
        }
      case _Phase.page:
        final v = _velocity(event.timeStamp);
        final p = _progress.value;
        final bool right;
        if (v < -_pageVelocity) {
          right = true;
        } else if (v > _pageVelocity) {
          right = false;
        } else if (_startProgress < 0.5) {
          right = p > _pageThreshold;
        } else {
          right = p >= 1 - _pageThreshold;
        }
        _turnTo(right ? DeckSide.right : DeckSide.left);
      case _Phase.row:
        final v = _velocity(event.timeStamp) * _rowDirection;
        if (_offset > _rowThreshold || (v > _pageVelocity && _offset > 24)) {
          _swipe(_side!, _row!);
          Haptics.tick(context);
        } else {
          _list(_side)?.snapBack(_row!);
        }
      case _Phase.lifted:
        if (_moved) {
          _list(_side)?.drop();
        } else {
          _menu(_side!, _row!, _finger.dx, _list(_side)?.drop);
        }
      case _Phase.ignored:
        _settle();
      case _Phase.idle:
        break;
    }
  }

  void _wonArena() {
    _won = true;
    if (_tapWaiting) {
      _tapWaiting = false;
      _tap();
    }
  }

  /// Cancelled, or another recognizer took the finger.
  void _abort() {
    _hold?.cancel();
    _unpress();
    _tapWaiting = false;
    final phase = _phase;
    _phase = _Phase.idle;
    switch (phase) {
      case _Phase.row:
        _list(_side)?.snapBack(_row!);
      case _Phase.lifted:
        _list(_side)?.drop();
      case _Phase.page:
        _turnTo(_progress.value < 0.5 ? DeckSide.left : DeckSide.right);
      case _Phase.pending || _Phase.ignored || _Phase.idle:
        _settle();
    }
  }

  // What gestures and screen reader actions lead to.

  void _tap() {
    final side = _side;
    final id = _row;
    if (side != null && side != _front.value) {
      _turnTo(side);
      return;
    }
    _settle();
    if (side != null &&
        id != null &&
        (_list(side)?.rowById(id)?.canTap ?? false)) {
      widget.onRowTap?.call(side, id);
    }
  }

  void _swipe(DeckSide side, String id) {
    final direction = side == DeckSide.left ? 1.0 : -1.0;
    _list(side.other)?.expect(id, -direction * 20);
    _list(side)?.swipeAway(id);
    widget.onRowSwiped?.call(side, id);
  }

  Future<void> _menu(
    DeckSide side,
    String id,
    double? x,
    VoidCallback? closed,
  ) async {
    final box = context.findRenderObject()! as RenderBox;
    final centre = box.localToGlobal(box.size.center(Offset.zero)).dx;
    final anchor = _list(side)?.anchor(id, x ?? centre);
    final ask = widget.onRowMenu;
    try {
      if (anchor != null && ask != null) await ask(side, id, anchor);
    } finally {
      if (mounted) closed?.call();
    }
  }

  // Building.

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _recognizer.addPointer,
    child: DeckStage(
      progress: _progress,
      tokens: context.kit,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
      left: _card(DeckSide.left, widget.left),
      right: _card(DeckSide.right, widget.right),
    ),
  );

  Widget _card(DeckSide side, DeckCardData data) {
    final kit = context.kit;
    final list = Listener(
      onPointerDown: (_) => _controller.touch(side, true),
      onPointerUp: (_) => _controller.touch(side, false),
      onPointerCancel: (_) => _controller.touch(side, false),
      child: DeckList(
        key: _lists[side],
        side: side,
        data: data,
        labels: widget.labels,
        onRowDown: (id) => _landedRow = id,
        onSemanticTap: (id) => widget.onRowTap?.call(side, id),
        onSemanticSwipe: (id) => _swipe(side, id),
        onSemanticMenu: (id) => _menu(side, id, null, null),
        onReorder: (id, ids) => widget.onRowReordered?.call(side, id, ids),
      ),
    );

    return Listener(
      key: ValueKey(side),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _landedCard = side,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: kit.card,
          borderRadius: BorderRadius.circular(KitRadius.card),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(KitRadius.card),
          border: Border.all(color: kit.cardBorder),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(side, data),
              Expanded(
                child: ValueListenableBuilder<DeckSide>(
                  valueListenable: _front,
                  child: list,
                  builder: (context, front, child) => Semantics(
                    container: true,
                    button: front != side,
                    label: front == side
                        ? null
                        : side == DeckSide.left
                        ? widget.labels.showLeft
                        : widget.labels.showRight,
                    onTap: front == side ? null : () => _turnTo(side),
                    child: ExcludeSemantics(
                      excluding: front != side,
                      child: IgnorePointer(
                        ignoring: front != side,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _signsWidth = 120.0;

  Widget _header(DeckSide side, DeckCardData data) {
    final kit = context.kit;
    final far = side == DeckSide.right;
    final title = far ? kit.cardTitleFar : kit.cardTitle;
    return Container(
      constraints: const BoxConstraints(minHeight: KitSize.header),
      padding: const EdgeInsets.fromLTRB(22, 12, 12, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: kit.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: title,
              ),
            ),
          ),
          if (data.signs case final signs?)
            Padding(
              padding: EdgeInsets.only(
                left: 8,
                right: data.action == null ? 10 : 6,
              ),
              // With large text the signs shrink before the title disappears.
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _signsWidth),
                child: FittedBox(fit: BoxFit.scaleDown, child: signs),
              ),
            ),
          if (data.action case final action?)
            ValueListenableBuilder<DeckSide>(
              valueListenable: _front,
              child: action,
              // Always drawn, so a turn changes nothing on the card; on the back
              // card a tap on it turns to the card, as anywhere else there.
              builder: (context, front, child) => ExcludeSemantics(
                excluding: front != side,
                child: IgnorePointer(ignoring: front != side, child: child),
              ),
            ),
        ],
      ),
    );
  }
}

/// The button of a card header (the plus of a list); a [selected] one keeps a plate.
class KitCardAction extends StatelessWidget {
  const KitCardAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = KitIcons.plus,
    this.selected,
  });

  final String label;
  final VoidCallback? onTap;
  final KitIcons icon;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      label: label,
      scale: 0.92,
      selected: selected,
      onTap: onTap,
      builder: (context, pressed) => Container(
        width: KitSize.target,
        height: KitSize.target,
        decoration: BoxDecoration(
          color: pressed
              ? kit.pressed
              : (selected ?? false)
              ? kit.track
              : null,
          borderRadius: BorderRadius.circular(KitRadius.row),
        ),
        alignment: Alignment.center,
        child: KitIcon(icon, size: 21, color: kit.ink),
      ),
    );
  }
}

/// Watches one finger on the deck and competes for it with the scroll view and
/// the taps inside rows.
class _DeckRecognizer extends OneSequenceGestureRecognizer {
  _DeckRecognizer(this.deck);

  final _CardDeckState deck;
  int? _pointer;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      _pointer == null && super.isPointerAllowed(event);

  /// A second finger is not part of the gesture and must not end it.
  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    deck._down(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      deck._move(event);
    } else if (event is PointerUpEvent) {
      deck._up(event);
    } else if (event is PointerCancelEvent) {
      deck._abort();
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  void claim() => resolve(GestureDisposition.accepted);

  void release() => resolve(GestureDisposition.rejected);

  @override
  void acceptGesture(int pointer) => deck._wonArena();

  @override
  void rejectGesture(int pointer) {
    if (deck._phase != _Phase.ignored) deck._abort();
    deck._tapWaiting = false;
    if (pointer == _pointer) {
      stopTrackingPointer(pointer);
      _pointer = null;
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) => _pointer = null;

  @override
  String get debugDescription => 'card deck';
}
