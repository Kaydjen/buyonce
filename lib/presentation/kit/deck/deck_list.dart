import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/kit_tokens.dart';
import '../kit_scroll_edges.dart';
import 'deck_models.dart';
import 'deck_row.dart';

/// How a row is shown while it moves; [height] is a share of its own.
@immutable
class _Look {
  const _Look({this.height = 1, this.opacity = 1, this.dx = 0, this.dy = 0});

  static const rest = _Look();

  final double height;
  final double opacity;
  final double dx;
  final double dy;
}

class _Item {
  _Item(this.entry);

  DeckEntry entry;
  final look = ValueNotifier<_Look>(_Look.rest);
  AnimationController? motion;
  bool leaving = false;

  /// The slot in the list while it is built.
  BuildContext? box;
  double height = KitSize.row;
}

class _Lift {
  _Lift(this.item, this.startTop, this.startY, this.order)
    : top = ValueNotifier(startTop),
      y = startY;

  final _Item item;
  final double startTop;
  final double startY;

  /// Row ids before the drag.
  final List<String> order;
  final ValueNotifier<double> top;
  double y;
  bool dropping = false;
}

/// The list of one card: keeps the rows that are leaving, moving or lifted.
/// The deck drives it through [DeckListState].
class DeckList extends StatefulWidget {
  const DeckList({
    super.key,
    required this.side,
    required this.data,
    required this.labels,
    required this.onRowDown,
    required this.onSemanticTap,
    required this.onSemanticSwipe,
    required this.onSemanticMenu,
    required this.onReorder,
  });

  final DeckSide side;
  final DeckCardData data;
  final DeckActionLabels labels;
  final void Function(String id) onRowDown;
  final void Function(String id) onSemanticTap;
  final void Function(String id) onSemanticSwipe;
  final void Function(String id) onSemanticMenu;
  final void Function(String id, List<String> rowIds) onReorder;

  @override
  State<DeckList> createState() => DeckListState();
}

class DeckListState extends State<DeckList> with TickerProviderStateMixin {
  static const _ease = Cubic(0.22, 1, 0.36, 1);
  static const _edgeZone = 36.0;
  static const _edgeStep = 5.0;

  /// The row under a resting finger.
  final pressed = ValueNotifier<String?>(null);

  final _area = GlobalKey();
  final _scroll = ScrollController();
  var _items = <_Item>[];

  /// Swiped out here but still in the caller's data.
  final _suppressed = <String>{};

  /// Rows on their way from the other card, and where they come from.
  final _arrivals = <String, double>{};
  final _timers = <Timer>[];

  _Lift? _lift;
  Ticker? _edgeTicker;
  var _edgeDirection = 0;
  var _swapping = false;

  /// A new order not yet seen in the data: the data order it replaces, and it.
  List<String>? _staleOrder;
  List<String>? _ownOrder;

  double get _dir => widget.side == DeckSide.left ? 1 : -1;

  @override
  void initState() {
    super.initState();
    _items = [for (final entry in widget.data.entries) _Item(entry)];
  }

  @override
  void didUpdateWidget(DeckList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _apply();
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    for (final item in _items) {
      item.motion?.dispose();
    }
    _edgeTicker?.dispose();
    _scroll.dispose();
    pressed.dispose();
    super.dispose();
  }

  _Item? _find(String id) {
    for (final item in _items) {
      if (item.entry.id == id && !item.leaving) return item;
    }
    return null;
  }

  DeckRow? rowById(String id) => switch (_find(id)?.entry) {
    final DeckRow row => row,
    _ => null,
  };

  // Changes from outside.

  List<DeckEntry> _wanted() {
    var entries = widget.data.entries;
    final ids = [for (final e in entries) e.id];
    _suppressed.removeWhere((id) => !ids.contains(id));
    final own = _ownOrder;
    if (own != null) {
      if (listEquals(ids, _staleOrder)) {
        final byId = {for (final e in entries) e.id: e};
        entries = [for (final id in own) ?byId[id]];
      } else {
        _ownOrder = null;
        _staleOrder = null;
      }
    }
    return [
      for (final e in entries)
        if (!_suppressed.contains(e.id)) e,
    ];
  }

  void _measure() {
    for (final item in _items) {
      final box = item.box;
      if (box != null && box.mounted && item.look.value.height == 1) {
        final render = box.findRenderObject();
        if (render is RenderBox && render.hasSize) {
          item.height = render.size.height;
        }
      }
    }
  }

  Map<String, double> _tops(Iterable<_Item> items, Set<String> only) {
    final tops = <String, double>{};
    var top = 0.0;
    for (final item in items) {
      if (!only.contains(item.entry.id)) continue;
      tops[item.entry.id] = top;
      top += item.height;
    }
    return tops;
  }

  void _apply() {
    // A lifted row holds the list still; the change is taken at the drop.
    if (_lift != null) return;
    final wanted = _wanted();
    final old = {for (final item in _items) item.entry.id: item};
    final ids = {for (final e in wanted) e.id};
    final kept = {
      for (final item in _items)
        if (!item.leaving && ids.contains(item.entry.id)) item.entry.id,
    };
    final entered = ids.length - kept.length;
    final left = _items.where((i) => !i.leaving).length - kept.length;
    // A wholesale change (first load, another group) is not acted out.
    final animate =
        _items.isNotEmpty &&
        (entered + left <= 8 || wanted.any((e) => _arrivals.containsKey(e.id)));

    _measure();
    final before = _tops(_items, kept);

    final next = <_Item>[];
    for (final entry in wanted) {
      var item = old[entry.id];
      if (item == null) {
        item = _Item(entry);
        final from = _arrivals.remove(entry.id);
        if (animate) _enter(item, from ?? 0);
      } else {
        item.entry = entry;
        if (item.leaving) {
          item.leaving = false;
          _enter(item, 0);
        }
      }
      next.add(item);
    }

    // Rows on their way out keep their place behind their old neighbour.
    _Item? previous;
    for (final item in _items) {
      if (!ids.contains(item.entry.id)) {
        if (animate) {
          if (!item.leaving) _leave(item, item.look.value.dx, 0);
          final at = previous == null ? 0 : next.indexOf(previous) + 1;
          next.insert(at, item);
          previous = item;
        } else {
          item.motion?.dispose();
          item.motion = null;
        }
      } else {
        previous = item;
      }
    }

    final after = _tops(next, kept);
    _items = next;
    if (!animate) return;
    for (final item in next) {
      final from = before[item.entry.id];
      final to = after[item.entry.id];
      if (from != null && to != null && (from - to).abs() > 0.5) {
        _slide(item, from - to);
      }
    }
  }

  // Motions. A row has one at a time.

  void _run(
    _Item item,
    int milliseconds,
    _Look Function(double elapsed) at, [
    VoidCallback? done,
  ]) {
    item.motion?.dispose();
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: milliseconds),
      animationBehavior: AnimationBehavior.preserve,
    );
    item.motion = controller;
    controller.addListener(
      () => item.look.value = at(controller.value * milliseconds),
    );
    item.look.value = at(0);
    controller.forward().then((_) {
      item.motion = null;
      controller.dispose();
      done?.call();
    });
  }

  static double _share(double elapsed, int of, Curve curve) =>
      curve.transform((elapsed / of).clamp(0, 1).toDouble());

  void _enter(_Item item, double fromDx) => _run(
    item,
    260,
    (t) => _Look(
      height: _share(t, 260, _ease),
      opacity: _share(t, 200, Curves.ease),
      dx: fromDx * (1 - _share(t, 240, _ease)),
    ),
  );

  void _leave(_Item item, double fromDx, double direction) {
    item.leaving = true;
    final opacity = item.look.value.opacity;
    final target = direction * math.max(fromDx.abs() + 48, 120);
    _run(
      item,
      260,
      (t) => _Look(
        height: 1 - _share(t, 260, _ease),
        opacity: opacity * (1 - _share(t, 200, Curves.ease)),
        dx: fromDx + (target - fromDx) * _share(t, 240, _ease),
      ),
      () {
        if (mounted) setState(() => _items.remove(item));
      },
    );
  }

  void _slide(_Item item, double from) =>
      _run(item, 220, (t) => _Look(dy: from * (1 - _share(t, 220, _ease))));

  _Look _dragged(double dx) => _Look(
    dx: dx,
    opacity: 1 - math.min(0.45, math.max(0, dx * _dir) / 140 * 0.45),
  );

  // Row swipe.

  void drag(String id, double dx) {
    final item = _find(id);
    if (item == null) return;
    item.motion?.dispose();
    item.motion = null;
    item.look.value = _dragged(dx);
  }

  void snapBack(String id) {
    final item = _find(id);
    if (item == null) return;
    final from = item.look.value.dx;
    _run(item, 240, (t) => _dragged(from * (1 - _share(t, 240, _ease))));
  }

  /// Sends the row out towards the other card. If the data keeps it, it returns.
  void swipeAway(String id) {
    final item = _find(id);
    if (item == null) return;
    _suppressed.add(id);
    setState(() => _leave(item, item.look.value.dx, _dir));
    _timers.add(
      Timer(const Duration(seconds: 1), () {
        if (mounted && _suppressed.remove(id)) setState(_apply);
      }),
    );
  }

  /// The row of [id] will appear here, coming from [dx].
  void expect(String id, double dx) {
    _arrivals[id] = dx;
    _timers.add(Timer(const Duration(seconds: 1), () => _arrivals.remove(id)));
  }

  // Lift and reorder.

  RenderBox? get _areaBox =>
      _area.currentContext?.findRenderObject() as RenderBox?;

  Rect? _slot(_Item item) {
    final box = item.box;
    final area = _areaBox;
    if (box == null || !box.mounted || area == null) return null;
    final render = box.findRenderObject();
    if (render is! RenderBox || !render.attached) return null;
    return render.localToGlobal(Offset.zero, ancestor: area) & render.size;
  }

  List<String> _rowIds() => [
    for (final item in _items)
      if (!item.leaving && item.entry is DeckRow) item.entry.id,
  ];

  /// First and last index of the rows [index] may be moved among.
  (int, int) _group(int index) {
    final group = (_items[index].entry as DeckRow).group;
    bool same(int i) => switch (_items[i].entry) {
      final DeckRow row => !_items[i].leaving && row.group == group,
      _ => false,
    };
    var first = index;
    var last = index;
    while (first > 0 && same(first - 1)) {
      first--;
    }
    while (last < _items.length - 1 && same(last + 1)) {
      last++;
    }
    return (first, last);
  }

  bool lift(String id, Offset finger) {
    final item = _find(id);
    final area = _areaBox;
    if (item == null || area == null || _lift != null) return false;
    final slot = _slot(item);
    if (slot == null) return false;
    item.motion?.dispose();
    item.motion = null;
    item.height = slot.height;
    pressed.value = null;
    setState(() {
      _lift = _Lift(item, slot.top, area.globalToLocal(finger).dy, _rowIds());
      item.look.value = const _Look(opacity: 0);
    });
    return true;
  }

  void liftMove(Offset finger) {
    final lift = _lift;
    final area = _areaBox;
    if (lift == null || area == null || lift.dropping) return;
    lift.y = area.globalToLocal(finger).dy;
    _place();
    _edge(lift.y, area.size.height);
  }

  void _place() {
    final lift = _lift;
    final area = _areaBox;
    if (lift == null || area == null) return;
    final index = _items.indexOf(lift.item);
    if (index < 0) return;
    final (first, last) = _group(index);
    final height = lift.item.height;
    final low = math.max(0.0, _slot(_items[first])?.top ?? 0);
    final high = math.max(
      low,
      math.min(
            area.size.height,
            _slot(_items[last])?.bottom ?? area.size.height,
          ) -
          height,
    );
    lift.top.value = (lift.startTop + lift.y - lift.startY)
        .clamp(low, high)
        .toDouble();
    if (_swapping) return;
    final center = lift.top.value + height / 2;
    if (index < last) {
      final below = _slot(_items[index + 1]);
      if (below != null && center > below.center.dy) {
        _swap(index, index + 1, height);
        return;
      }
    }
    if (index > first) {
      final above = _slot(_items[index - 1]);
      if (above != null && center < above.center.dy) {
        _swap(index, index - 1, -height);
      }
    }
  }

  void _swap(int from, int to, double shift) {
    // Slots are only true again after the next layout.
    _swapping = true;
    setState(() {
      final other = _items[to];
      _items[to] = _items[from];
      _items[from] = other;
      _slide(other, shift);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _swapping = false;
      if (mounted) _place();
    });
  }

  /// Scrolls while the lifted row is held at an end of the list.
  void _edge(double y, double height) {
    _edgeDirection = y < _edgeZone
        ? -1
        : y > height - _edgeZone
        ? 1
        : 0;
    final ticker = _edgeTicker ??= createTicker((_) {
      if (_lift == null || !_scroll.hasClients) return;
      final position = _scroll.position;
      final to = (position.pixels + _edgeDirection * _edgeStep)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (to != position.pixels) {
        position.jumpTo(to);
        _place();
      }
    });
    if (_edgeDirection == 0) {
      ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  /// Puts the lifted row into its slot and reports a new order.
  void drop() {
    final lift = _lift;
    if (lift == null || lift.dropping) return;
    lift.dropping = true;
    _edgeTicker?.stop();
    final from = lift.top.value;
    final to = _slot(lift.item)?.top ?? from;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
      animationBehavior: AnimationBehavior.preserve,
    );
    controller.addListener(
      () => lift.top.value =
          from + (to - from) * Curves.easeOut.transform(controller.value),
    );
    controller.forward().then((_) {
      controller.dispose();
      if (!mounted) return;
      final id = lift.item.entry.id;
      final order = _rowIds();
      final changed = !listEquals(order, lift.order);
      setState(() {
        lift.item.look.value = _Look.rest;
        _lift = null;
        if (changed) _keepOrder();
        _apply();
      });
      if (changed) widget.onReorder(id, order);
    });
  }

  /// Holds the new order until the data shows one of its own.
  void _keepOrder() {
    _staleOrder = [for (final e in widget.data.entries) e.id];
    _ownOrder = [
      for (final item in _items)
        if (!item.leaving) item.entry.id,
    ];
  }

  /// One step up or down within the group (for screen readers).
  void _step(String id, int by) {
    final item = _find(id);
    if (item == null) return;
    final index = _items.indexOf(item);
    final (first, last) = _group(index);
    final to = index + by;
    if (to < first || to > last) return;
    _measure();
    setState(() {
      final other = _items[to];
      _items[to] = item;
      _items[index] = other;
      _slide(other, by * item.height);
      _slide(item, -by * other.height);
      _keepOrder();
    });
    widget.onReorder(id, _rowIds());
  }

  /// Where the menu of the row belongs.
  RowMenuAnchor? anchor(String id, double fingerX) {
    final box = _find(id)?.box;
    if (box == null || !box.mounted) return null;
    final render = box.findRenderObject();
    if (render is! RenderBox) return null;
    // The row is turned in depth, so its top edge is not level: take the highest
    // point the menu would stand over.
    double? near;
    var anywhere = double.infinity;
    for (var i = 0; i <= 12; i++) {
      final point = render.localToGlobal(Offset(render.size.width * i / 12, 0));
      anywhere = math.min(anywhere, point.dy);
      if ((point.dx - fingerX).abs() <= 150) {
        near = near == null ? point.dy : math.min(near, point.dy);
      }
    }
    return RowMenuAnchor(x: fingerX, rowTop: near ?? anywhere);
  }

  // Building.

  bool _isRow(int index) =>
      index >= 0 && index < _items.length && _items[index].entry is DeckRow;

  Widget _buildItem(BuildContext context, int index) {
    final item = _items[index];
    final entry = item.entry;
    final grouped = widget.data.grouped;
    final kit = context.kit;
    Widget child = DeckRowScope(
      grouped: grouped,
      farSide: widget.side == DeckSide.right,
      child: Builder(builder: entry.builder),
    );
    if (entry is DeckRow) {
      final first = !_isRow(index - 1);
      final last = !_isRow(index + 1);
      if (!last) {
        final inset = grouped ? 14.0 : 22.0;
        child = Stack(
          children: [
            child,
            Positioned(
              left: inset,
              right: inset,
              bottom: 0,
              height: 1,
              child: ColoredBox(color: kit.divider),
            ),
          ],
        );
      }
      child = ValueListenableBuilder<String?>(
        valueListenable: pressed,
        builder: (context, down, row) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: down == entry.id ? kit.pressed : null,
          ),
          child: row,
        ),
        child: child,
      );
      if (grouped) {
        const corner = Radius.circular(KitRadius.block);
        final Widget block = ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: first ? corner : Radius.zero,
            bottom: last ? corner : Radius.zero,
          ),
          clipBehavior: first || last ? Clip.antiAlias : Clip.none,
          child: ColoredBox(color: kit.card, child: child),
        );
        child = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: CustomPaint(
            painter: last ? null : _SeamPainter(kit.card),
            child: block,
          ),
        );
      }
      child = _semantics(entry, item, child);
    }

    return _Slot(
      key: ValueKey(entry.id),
      item: item,
      onDown: entry is DeckRow ? () => widget.onRowDown(entry.id) : null,
      child: ValueListenableBuilder<_Look>(
        valueListenable: item.look,
        child: SizedBox(width: double.infinity, child: child),
        builder: (context, look, child) => ClipRect(
          clipBehavior: look.height < 1 ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: look.height,
            child: Transform.translate(
              offset: Offset(look.dx, look.dy),
              // A veil of the card colour fades a row without the offscreen
              // buffer of an Opacity, which costs dropped frames on a tilted card.
              child: Stack(
                children: [
                  child!,
                  if (look.opacity < 1)
                    Positioned.fill(
                      left: grouped ? 10 : 0,
                      right: grouped ? 10 : 0,
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: kit.card.withValues(alpha: 1 - look.opacity),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _semantics(DeckRow row, _Item item, Widget child) {
    final labels = widget.labels;
    final index = _items.indexOf(item);
    final (first, last) = _group(index);
    final move = widget.side == DeckSide.left
        ? labels.moveToRight
        : labels.moveToLeft;
    return Semantics(
      container: true,
      onTap: row.canTap ? () => widget.onSemanticTap(row.id) : null,
      customSemanticsActions: {
        if (row.canSwipe)
          CustomSemanticsAction(label: move): () =>
              widget.onSemanticSwipe(row.id),
        if (row.canLift && index > first)
          CustomSemanticsAction(label: labels.moveUp): () => _step(row.id, -1),
        if (row.canLift && index < last)
          CustomSemanticsAction(label: labels.moveDown): () => _step(row.id, 1),
        if (row.canLift)
          CustomSemanticsAction(label: labels.menu): () =>
              widget.onSemanticMenu(row.id),
      },
      child: child,
    );
  }

  Widget _floating(_Lift lift) {
    final kit = context.kit;
    final grouped = widget.data.grouped;
    final entry = lift.item.entry;
    final inset = grouped ? 10.0 : 8.0;
    final row = DeckRowScope(
      grouped: grouped,
      farSide: widget.side == DeckSide.right,
      child: Builder(builder: entry.builder),
    );
    final copy = IgnorePointer(
      child: ExcludeSemantics(
        child: Transform.scale(
          scale: 1.02,
          child: Stack(
            children: [
              Positioned.fill(
                left: inset,
                right: inset,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kit.card,
                    borderRadius: BorderRadius.circular(KitRadius.lifted),
                    boxShadow: kit.liftedShadow,
                  ),
                ),
              ),
              ClipRRect(
                clipper: _InsetClipper(inset),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: grouped ? 10 : 0),
                  child: row,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder<double>(
      valueListenable: lift.top,
      child: copy,
      builder: (context, top, child) =>
          Positioned(top: top, left: 0, right: 0, child: child!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final data = widget.data;
    final indexes = <String, int>{
      for (final (i, item) in _items.indexed) item.entry.id: i,
    };
    return ColoredBox(
      color: data.grouped ? kit.groupBed : kit.card,
      child: Stack(
        key: _area,
        fit: StackFit.expand,
        children: [
          KitScrollEdges(
            surface: data.grouped ? kit.groupBed : kit.card,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(overscroll: false, scrollbars: false),
              child: CustomScrollView(
                controller: _scroll,
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 22),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        _buildItem,
                        childCount: _items.length,
                        findChildIndexCallback: (key) =>
                            indexes[(key as ValueKey<String>).value],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_items.isEmpty) ?data.empty,
          if (_lift case final lift?) _floating(lift),
        ],
      ),
    );
  }
}

/// Registers where a row stands and hears the finger land on it.
class _Slot extends StatefulWidget {
  const _Slot({
    super.key,
    required this.item,
    required this.onDown,
    required this.child,
  });

  final _Item item;
  final VoidCallback? onDown;
  final Widget child;

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> {
  @override
  void initState() {
    super.initState();
    widget.item.box = context;
  }

  @override
  void didUpdateWidget(_Slot old) {
    super.didUpdateWidget(old);
    widget.item.box = context;
  }

  @override
  void dispose() {
    if (identical(widget.item.box, context)) widget.item.box = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.onDown == null ? null : (_) => widget.onDown!(),
    child: widget.child,
  );
}

class _InsetClipper extends CustomClipper<RRect> {
  const _InsetClipper(this.inset);

  final double inset;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.fromLTRB(inset, 0, size.width - inset, size.height),
    const Radius.circular(KitRadius.lifted),
  );

  @override
  bool shouldReclip(_InsetClipper old) => old.inset != inset;
}

/// Runs a row's background a little under the next one: the card is turned in
/// depth, and two edges that only touch let the bed show through as a hairline.
class _SeamPainter extends CustomPainter {
  const _SeamPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTRB(0, size.height - 1, size.width, size.height + 0.75),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_SeamPainter old) => old.color != color;
}
