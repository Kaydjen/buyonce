import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/product_names.dart';
import '../../domain/models/sheet.dart';
import '../../l10n/l10n.dart';
import '../home/home_notice.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../view_models/capture/result_sheet_view_model.dart';
import '../view_models/list/archive_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/users/user_names_view_model.dart';
import 'capture_dialogs.dart';
import 'capture_parts.dart';
import 'product_choice.dart';
import 'sheet_row.dart';
import 'split_height.dart';

/// Shows the sheet of the reading that [resultSheetProvider] holds. True when
/// something was written.
Future<bool> showResultSheet(BuildContext context) async {
  var written = false;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    enableDrag: false,
    barrierColor: context.kit.scrim,
    backgroundColor: const Color(0x00000000),
    elevation: 0,
    builder: (_) => _ResultSheet(onWritten: () => written = true),
  );
  return written;
}

/// Whether [name] is not a product of the list, nor one of the archive.
bool Function(String) _isNew(WidgetRef ref) {
  final products = ref.watch(listViewModelProvider).value?.products ?? const [];
  final archived = ref.watch(archivedProductsProvider).value ?? const [];
  return (name) =>
      !products.any((p) => ProductNames.same(p.name, name)) &&
      !archived.any((p) => ProductNames.same(p.name, name));
}

/// Removes this route, whatever lies above it: the sheet it shows is gone.
void _removeRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
}

class _ResultSheet extends ConsumerStatefulWidget {
  const _ResultSheet({required this.onWritten});

  final VoidCallback onWritten;

  @override
  ConsumerState<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends ConsumerState<_ResultSheet> {
  /// The last thing shown, kept while the sheet slides away.
  ResultSheetState? _shown;

  ResultSheetViewModel get _model => ref.read(resultSheetProvider.notifier);

  /// One name to choose and nothing to ask: the short form of the sheet.
  bool get _single {
    final lines = _shown!.lines;
    return lines.length == 1 && !lines.single.asking;
  }

  Future<void> _write(SheetTarget target) async {
    final l10n = context.l10n;
    final notices = ref.read(homeNoticeProvider.notifier);
    final model = _model;
    final catalog = _shown!.toCatalog;
    if (_single) model.select(0, true);
    final written = await model.apply(target);
    if (written == null) {
      // Still here with its lines: the write failed.
      if (mounted && ref.read(resultSheetProvider) != null) {
        final again = await showCaptureDialog(
          context,
          title: l10n.couldntSave,
          action: l10n.tryAgain,
        );
        if (again && mounted) await _write(target);
      }
      return;
    }
    widget.onWritten();
    final result = written.result;
    final text = switch (target) {
      SheetTarget.plan => l10n.addedCount(written.selected - result.skipped),
      SheetTarget.planAndMark => l10n.markedCount(result.marked),
      SheetTarget.catalog =>
        catalog && result.added == 0
            ? l10n.nameTaken
            : l10n.addedCount(result.added),
    };
    final undo = result.undo;
    notices.show(
      HomeNotice(
        text,
        actionLabel: undo.isEmpty ? null : l10n.undo,
        onAction: undo.isEmpty ? null : () => model.undo(undo),
        duration: undo.isEmpty
            ? const Duration(milliseconds: 2200)
            : HomeNotice.offerDuration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Written, or dropped by a group switch: the sheet goes.
    ref.listen(resultSheetProvider, (_, next) {
      if (next == null) _removeRoute(context);
    });
    _shown = ref.watch(resultSheetProvider) ?? _shown;
    final sheet = _shown;
    if (sheet == null) return const SizedBox.shrink();
    final live = ref.watch(resultSheetRowsProvider);
    final rows = [
      for (final row in live)
        if (row.index < sheet.lines.length) row,
    ];
    final media = MediaQuery.of(context);
    final single = _single;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + media.padding.bottom + media.viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: media.size.height * (single ? 0.82 : 0.92),
        ),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: floatingPanel(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, rows.length, single),
              const SizedBox(height: 10),
              Flexible(
                child: single ? _one(context, rows) : _many(context, rows),
              ),
              const SizedBox(height: 12),
              _buttons(context, rows, single),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, int count, bool single) {
    final kit = context.kit;
    final l10n = context.l10n;
    return Row(
      children: [
        KitTile(
          label: MaterialLocalizations.of(context).closeButtonLabel,
          onTap: () => _removeRoute(context),
          child: const KitIcon(KitIcons.close, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              single ? l10n.chooseName : l10n.foundCount(count),
              textAlign: single ? TextAlign.center : TextAlign.start,
              style: kit.panelTitle,
            ),
          ),
        ),
        // Balances the close button, so that the title is centred.
        if (single) const SizedBox(width: 56),
      ],
    );
  }

  Widget _one(BuildContext context, List<SheetRowView> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final kit = context.kit;
    final l10n = context.l10n;
    final view = rows.single;
    final note = view.lockedBy != null
        ? l10n.boughtBy(_partner(view) ?? '')
        : _shown!.toCatalog && view.inList
        ? l10n.inTheList
        : null;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProductChoice(view: view, isNew: _isNew(ref), model: _model),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(note, style: kit.note),
            ),
        ],
      ),
    );
  }

  String? _partner(SheetRowView view) {
    final id = view.lockedBy;
    return id == null
        ? null
        : context.l10n.userLabel(ref.watch(userNameProvider(id)));
  }

  Widget _many(BuildContext context, List<SheetRowView> rows) {
    final kit = context.kit;
    final l10n = context.l10n;
    final selected = [
      for (final r in rows)
        if (r.selected) r,
    ];
    final skipped = [
      for (final r in rows)
        if (!r.selected) r,
    ];
    return SplitHeight(
      first: _group(
        context,
        key: const Key('selectedCard'),
        title: l10n.selectedCount(selected.length),
        hint: l10n.swipeRightToSelect,
        rows: selected,
        decoration: BoxDecoration(
          color: kit.card,
          borderRadius: BorderRadius.circular(KitRadius.rows),
          border: Border.all(color: kit.cardBorder),
          boxShadow: kit.cardShadow,
        ),
      ),
      second: _group(
        context,
        key: const Key('skippedCard'),
        title: l10n.skippedCount(skipped.length),
        hint: l10n.swipeLeftToSkip,
        rows: skipped,
        faded: true,
        decoration: BoxDecoration(
          color: kit.track,
          borderRadius: BorderRadius.circular(KitRadius.rows),
          border: Border.all(color: kit.borderSoft),
        ),
        action: skipped.any((r) => r.lockedBy == null && !r.line.asking)
            ? KitButton(
                label: l10n.selectAll,
                style: KitButtonStyle.card,
                onTap: _model.selectAll,
              )
            : null,
      ),
    );
  }

  Widget _group(
    BuildContext context, {
    required Key key,
    required String title,
    required String hint,
    required List<SheetRowView> rows,
    required BoxDecoration decoration,
    Widget? action,
    bool faded = false,
  }) {
    final kit = context.kit;
    return Container(
      key: key,
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 28),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(title, style: kit.note),
                  ?action,
                ],
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                      child: Text(
                        hint,
                        textAlign: TextAlign.center,
                        style: kit.note,
                      ),
                    ),
                  for (final (i, row) in rows.indexed) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 14,
                        endIndent: 14,
                        color: kit.divider,
                      ),
                    _row(row, faded: faded),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(SheetRowView row, {required bool faded}) {
    final tile = SheetRowTile(
      key: ValueKey(row.index),
      view: row,
      partner: _partner(row),
      toCatalog: _shown!.toCatalog,
      onTap: () => _openRow(row.index),
      onSelect: (selected) => _model.select(row.index, selected),
      onAnswer: (yes) => _model.answer(row.index, yes),
    );
    // A question stays in full colour: it waits for an answer.
    return faded && !row.line.asking
        ? Opacity(opacity: 0.6, child: tile)
        : tile;
  }

  Future<void> _openRow(int index) =>
      showKitDialog<void>(context, builder: (_) => _RowCard(index));

  Widget _buttons(BuildContext context, List<SheetRowView> rows, bool single) {
    final l10n = context.l10n;
    final sheet = _shown!;
    final count = rows.where((r) => r.selected).length;
    final enabled =
        !sheet.writing &&
        (single ? rows.any((r) => r.lockedBy == null) : count > 0);

    Widget button(String label, KitIcons icon, SheetTarget target) => Opacity(
      opacity: enabled ? 1 : 0.4,
      child: KitButton(
        label: label,
        icon: icon,
        style: KitButtonStyle.card,
        onTap: enabled ? () => _write(target) : null,
      ),
    );

    if (sheet.toCatalog) {
      return button(
        single ? l10n.add : '${l10n.add} $count',
        KitIcons.plus,
        SheetTarget.catalog,
      );
    }
    final add = button(
      single || count == 0 ? l10n.addToPlan : l10n.addCountToPlan(count),
      KitIcons.plus,
      SheetTarget.plan,
    );
    final mark = button(
      single || count == 0 ? l10n.markBought : l10n.markCountBought(count),
      KitIcons.check,
      SheetTarget.planAndMark,
    );
    final media = MediaQuery.of(context);
    // Side by side only where both labels have room.
    if (media.size.width < 360 || media.textScaler.scale(10) > 12) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [add, const SizedBox(height: 8), mark],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The longer label gets a little more room.
          Expanded(flex: 9, child: add),
          const SizedBox(width: 10),
          Expanded(flex: 10, child: mark),
        ],
      ),
    );
  }
}

/// The "Choose name" card of one row, with "Skip" or "Select" under it.
class _RowCard extends ConsumerWidget {
  const _RowCard(this.index);

  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final l10n = context.l10n;
    ref.listen(resultSheetProvider, (_, next) {
      if (next == null) _removeRoute(context);
    });
    final view = ref
        .watch(resultSheetRowsProvider)
        .where((r) => r.index == index)
        .firstOrNull;
    if (view == null) return const SizedBox.shrink();
    final model = ref.read(resultSheetProvider.notifier);
    void decide(bool selected) {
      model.select(index, selected);
      Navigator.of(context).pop();
    }

    return KitDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.chooseName,
              textAlign: TextAlign.center,
              style: kit.dialogTitle,
            ),
          ),
          const SizedBox(height: 14),
          ProductChoice(view: view, isNew: _isNew(ref), model: model),
        ],
      ),
      sideAction: KitButton(
        label: l10n.skip,
        style: KitButtonStyle.quiet,
        onTap: () => decide(false),
      ),
      actions: [
        KitButton(
          label: l10n.selectProduct,
          style: KitButtonStyle.raised,
          onTap: () => decide(true),
        ),
      ],
    );
  }
}
