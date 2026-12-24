import 'package:buyonce/core/theme/app_theme.dart';
import 'package:buyonce/presentation/kit/deck/card_deck.dart';
import 'package:buyonce/presentation/kit/kit_buttons.dart';
import 'package:buyonce/presentation/kit/kit_dialog.dart';
import 'package:buyonce/presentation/kit/kit_icons.dart';
import 'package:buyonce/presentation/kit/kit_notice.dart';
import 'package:buyonce/presentation/kit/kit_page_header.dart';
import 'package:buyonce/presentation/kit/kit_panel.dart';
import 'package:buyonce/presentation/kit/kit_row_menu.dart';
import 'package:buyonce/presentation/kit/kit_rows.dart';
import 'package:buyonce/presentation/kit/kit_switches.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _long = 'A rather long product name that has to wrap somewhere';

Future<BuildContext> _pump(
  WidgetTester tester, {
  Widget body = const SizedBox.expand(),
  Size size = const Size(400, 700),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.light
          ? AppTheme.light()
          : AppTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: body),
    ),
  );
  return tester.element(find.byType(Scaffold));
}

void main() {
  testWidgets('a panel closes by the scrim and by system back', (tester) async {
    final context = await _pump(tester);
    for (final close in [
      () => tester.tapAt(const Offset(390, 20)),
      () => tester.binding.handlePopRoute(),
    ]) {
      showKitPanel<void>(
        context,
        builder: (_) =>
            const KitPanelHeader(title: 'Groups', buttonLabel: 'Back to menu'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Groups'), findsOneWidget);
      await close();
      await tester.pumpAndSettle();
      expect(find.text('Groups'), findsNothing);
    }
  });

  testWidgets('a text dialog shows the error and stays', (tester) async {
    final context = await _pump(tester);
    String? result;
    showKitTextDialog(
      context,
      title: 'New group',
      confirmLabel: 'Create',
      cancelLabel: 'Cancel',
      check: (value) async => value.isEmpty ? 'A name is needed' : null,
    ).then((value) => result = value);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('A name is needed'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  Home ');
    await tester.pump();
    expect(find.text('A name is needed'), findsNothing);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(result, 'Home');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the plate slides even with the system animations off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    var selected = 0;
    await _pump(
      tester,
      body: StatefulBuilder(
        builder: (context, setState) => KitTrackSwitch(
          axis: Axis.vertical,
          segments: [
            for (var i = 0; i < 5; i++) KitSegment(value: i, label: 'Line $i'),
          ],
          selected: selected,
          onChanged: (value) => setState(() => selected = value),
        ),
      ),
    );
    final box = find.descendant(
      of: find.descendant(
        of: find.byType(KitTrackSwitch<int>),
        matching: find.byType(SlideTransition),
      ),
      matching: find.byType(DecoratedBox),
    );
    double plate() => tester.getCenter(box).dy;
    double line(int i) => tester.getCenter(find.text('Line $i')).dy;

    await tester.tap(find.text('Line 4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final midway = plate();
    expect(midway, inExclusiveRange(line(0) + 1, line(4) - 1));
    // Another choice in the middle of the move goes on from the same place.
    await tester.tap(find.text('Line 1'));
    await tester.pump();
    expect(plate(), moreOrLessEquals(midway, epsilon: 0.5));
    await tester.pumpAndSettle();
    expect(plate(), moreOrLessEquals(line(1), epsilon: 0.5));
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing overflows on a narrow phone with large text, '
        '${brightness.name}', (tester) async {
      final context = await _pump(
        tester,
        size: const Size(320, 640),
        textScale: 1.5,
        brightness: brightness,
        body: ListView(
          children: [
            const KitPageHeader(title: _long, backLabel: 'Back'),
            const KitValueRow(title: _long, value: _long, onTap: _nothing),
            const KitValueRow(
              title: 'API key',
              value: _long,
              onTap: _nothing,
              stacked: true,
            ),
            KitTrackSwitch(
              segments: const [
                KitSegment(value: 1, label: 'Weight'),
                KitSegment(value: 2, label: 'Volume'),
              ],
              selected: 1,
              onChanged: (_) {},
            ),
            KitTrackSwitch(
              axis: Axis.vertical,
              segments: const [
                KitSegment(value: 1, label: _long, note: 'New'),
                KitSegment(value: 2, label: 'Milk'),
              ],
              selected: 2,
              onChanged: (_) {},
              quietLabel: 'Type another name',
              onQuiet: _nothing,
            ),
            const KitToggle(value: true, onChanged: null, label: 'Sound'),
            const Wrap(
              children: [
                KitButton(
                  label: 'Templates',
                  icon: KitIcons.bookmark,
                  style: KitButtonStyle.large,
                  onTap: _nothing,
                ),
              ],
            ),
            const KitNotice(text: _long, actionLabel: 'Undo'),
            const KitNotice(text: _long, subtitle: _long, onTap: _nothing),
            SizedBox(
              height: 480,
              child: CardDeck(
                labels: const DeckActionLabels(
                  moveToRight: 'a',
                  moveToLeft: 'b',
                  moveUp: 'c',
                  moveDown: 'd',
                  menu: 'e',
                  showLeft: 'f',
                  showRight: 'g',
                ),
                left: DeckCardData(
                  title: _long,
                  signs: const KitCardSigns(offline: true),
                  action: const KitCardAction(label: 'Add', onTap: _nothing),
                  entries: [
                    DeckRow(
                      id: 'a',
                      builder: (_) => const KitDeckRow(
                        title: _long,
                        amount: '500 g',
                        hasPhoto: true,
                        checked: true,
                      ),
                    ),
                  ],
                ),
                right: DeckCardData(
                  title: 'Plan',
                  grouped: true,
                  entries: [
                    DeckHeading(
                      id: 'h',
                      builder: (_) => const KitGroupHeading(
                        body: _long,
                        actionLabel: 'Hide',
                      ),
                    ),
                    DeckRow(
                      id: 'b',
                      builder: (_) => const KitDeckRow(title: _long),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      showKitPanel<void>(
        context,
        builder: (_) => const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KitPanelHeader(title: _long, buttonLabel: 'Back'),
            KitButton(
              label: _long,
              style: KitButtonStyle.card,
              dot: true,
              onTap: _nothing,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      showKitDialog<void>(
        context,
        builder: (_) => const KitDialog(
          title: _long,
          content: Text(_long),
          sideAction: KitButton(
            label: 'Delete group',
            style: KitButtonStyle.quiet,
            onTap: _nothing,
          ),
          actions: [
            KitButton(label: 'Cancel', onTap: _nothing),
            KitButton(
              label: 'Save changes',
              style: KitButtonStyle.raised,
              onTap: _nothing,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      showKitRowMenu<int>(
        context,
        anchor: const RowMenuAnchor(x: 300, rowTop: 400),
        items: const [
          KitMenuItem(value: 1, icon: KitIcons.pencil, label: 'Rename'),
          KitMenuItem(value: 2, icon: KitIcons.weight, label: 'Amount'),
          KitMenuItem(value: 3, icon: KitIcons.camera, label: 'Photo'),
          KitMenuItem(value: 4, icon: KitIcons.trash, label: 'Delete'),
        ],
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

void _nothing() {}
