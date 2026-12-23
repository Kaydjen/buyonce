import 'package:buyonce/core/theme/app_theme.dart';
import 'package:buyonce/presentation/kit/deck/card_deck.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

const _labels = DeckActionLabels(
  moveToRight: 'To plan',
  moveToLeft: 'Back to all',
  moveUp: 'Up',
  moveDown: 'Down',
  menu: 'Menu',
  showLeft: 'Show all',
  showRight: 'Show plan',
);

/// Holds two lists the way a screen would and notes what the deck reports.
class _Host extends StatefulWidget {
  const _Host({required this.controller, this.left = const [], this.log});

  final DeckController controller;
  final List<String> left;
  final List<String>? log;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final lists = {
    DeckSide.left: [...widget.left],
    DeckSide.right: ['Pear', 'Plum'],
  };

  DeckCardData _data(DeckSide side, String title) => DeckCardData(
    title: title,
    entries: [
      for (final name in lists[side]!)
        DeckRow(
          id: name,
          canSwipe: name != 'Locked',
          canTap: name != 'Locked',
          canLift: name != 'Locked',
          builder: (_) => KitDeckRow(title: name, locked: name == 'Locked'),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => CardDeck(
    controller: widget.controller,
    labels: _labels,
    left: _data(DeckSide.left, 'All products'),
    right: _data(DeckSide.right, 'Plan'),
    onRowTap: (side, id) => widget.log?.add('tap ${side.name} $id'),
    onRowSwiped: (side, id) {
      widget.log?.add('swipe ${side.name} $id');
      setState(() {
        lists[side]!.remove(id);
        lists[side.other]!.insert(0, id);
      });
    },
    onRowReordered: (side, id, ids) {
      widget.log?.add('order ${ids.join(',')}');
      setState(() => lists[side] = ids);
    },
    onRowMenu: (side, id, anchor) async => widget.log?.add('menu $id'),
  );
}

void main() {
  late DeckController controller;
  late List<String> log;

  Future<void> pump(
    WidgetTester tester, {
    List<String> left = const ['Apple', 'Bread', 'Cheese', 'Locked'],
  }) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = DeckController();
    addTearDown(controller.dispose);
    log = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: _Host(controller: controller, left: left, log: log),
        ),
      ),
    );
  }

  double top(WidgetTester tester, String name) =>
      tester.getTopLeft(find.text(name)).dy;

  testWidgets('a drag right on a row of the left card moves the row', (
    tester,
  ) async {
    await pump(tester);
    await tester.drag(find.text('Bread'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(log, ['swipe left Bread']);
    expect(controller.side, DeckSide.left);
    expect(controller.progress.value, 0);
    // It left the left list and arrived at the top of the right one.
    expect(find.text('Bread'), findsOneWidget);
    expect(top(tester, 'Cheese') - top(tester, 'Apple'), lessThan(70));
  });

  testWidgets('a drag left on a row of the right card moves the row', (
    tester,
  ) async {
    await pump(tester);
    controller.animateTo(DeckSide.right);
    await tester.pumpAndSettle();
    await tester.drag(find.text('Pear'), const Offset(-130, 0));
    await tester.pumpAndSettle();
    expect(log, ['swipe right Pear']);
    expect(controller.side, DeckSide.right);
  });

  testWidgets('a short slow drag lets the row go back', (tester) async {
    await pump(tester);
    await tester.timedDrag(
      find.text('Bread'),
      const Offset(50, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(find.text('Bread'), findsOneWidget);
  });

  testWidgets('a drag towards the other card turns the deck', (tester) async {
    await pump(tester);
    await tester.drag(find.text('Bread'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(controller.side, DeckSide.right);
    expect(controller.progress.value, 1);
    await tester.drag(find.text('Pear'), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(controller.side, DeckSide.left);
    expect(log, isEmpty);
  });

  testWidgets('a drag into the dead zone on empty space does nothing', (
    tester,
  ) async {
    await pump(tester);
    await tester.dragFrom(const Offset(120, 550), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(controller.progress.value, 0);
    expect(controller.side, DeckSide.left);
  });

  testWidgets('a tap on the back card brings it forward', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(390, 350));
    await tester.pumpAndSettle();
    expect(controller.side, DeckSide.right);
    expect(controller.progress.value, 1);
    expect(log, isEmpty);
  });

  testWidgets('a tap on a row reports it, a locked row stays silent', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Locked'));
    await tester.pumpAndSettle();
    expect(log, ['tap left Apple']);
  });

  testWidgets('a vertical drag scrolls the list and keeps the card', (
    tester,
  ) async {
    await pump(tester, left: [for (var i = 0; i < 30; i++) 'Item $i']);
    final before = top(tester, 'Item 5');
    await tester.drag(find.text('Item 5'), const Offset(30, -200));
    await tester.pumpAndSettle();
    expect(top(tester, 'Item 5'), lessThan(before - 100));
    expect(controller.progress.value, 0);
    expect(log, isEmpty);
  });

  testWidgets('hold and move reorders', (tester) async {
    await pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Apple')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(controller.isTouched(DeckSide.left), isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.isTouched(DeckSide.left), isFalse);
    expect(log, ['order Bread,Apple,Cheese,Locked']);
    expect(top(tester, 'Bread'), lessThan(top(tester, 'Apple')));
  });

  testWidgets('hold and release asks for the menu', (tester) async {
    await pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Bread')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log, ['menu Bread']);
  });

  testWidgets('a locked row is not lifted and not swiped', (tester) async {
    await pump(tester);
    final before = top(tester, 'Locked');
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Locked')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.drag(find.text('Locked'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(top(tester, 'Locked'), before);
    expect(controller.progress.value, 0);
  });

  testWidgets('a change from outside keeps the scroll position', (
    tester,
  ) async {
    await pump(tester, left: [for (var i = 0; i < 30; i++) 'Item $i']);
    await tester.drag(find.text('Item 5'), const Offset(0, -150));
    await tester.pumpAndSettle();
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final offset = scroll.pixels;
    final host = tester.state<_HostState>(find.byType(_Host));
    // ignore: invalid_use_of_protected_member
    host.setState(() => host.lists[DeckSide.left]!.remove('Item 8'));
    await tester.pumpAndSettle();
    expect(scroll.pixels, offset);
    expect(find.text('Item 8'), findsNothing);
  });

  testWidgets('screen readers can move a row without a gesture', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.text('Bread')),
      matchesSemantics(
        label: 'Bread',
        hasTapAction: true,
        customActions: const [
          CustomSemanticsAction(label: 'To plan'),
          CustomSemanticsAction(label: 'Up'),
          CustomSemanticsAction(label: 'Down'),
          CustomSemanticsAction(label: 'Menu'),
        ],
      ),
    );
    semantics.dispose();
  });
}
