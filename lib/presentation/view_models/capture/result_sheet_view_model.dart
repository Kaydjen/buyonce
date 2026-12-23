import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/receipt_alias_repository.dart';
import '../../../domain/models/amount.dart';
import '../../../domain/models/capture.dart';
import '../../../domain/models/product.dart';
import '../../../domain/models/product_names.dart';
import '../../../domain/models/receipt_matching.dart';
import '../../../domain/models/sheet.dart';
import '../groups/groups_view_model.dart';
import '../list/archive_view_model.dart';
import '../list/list_state.dart';
import '../list/list_view_model.dart';
import '../session/session.dart';

/// One found product and what the user has decided about it.
class SheetLine {
  const SheetLine({
    required this.source,
    required this.names,
    required this.name,
    required this.amount,
    required this.selected,
    this.asking = false,
    this.answer,
    this.picked = false,
  });

  final CaptureLine source;

  /// The names to choose from.
  final List<String> names;

  /// The chosen one.
  final String name;
  final Amount amount;
  final bool selected;

  /// "Is this your Milk?" is not answered yet.
  final bool asking;

  /// The answer given to that question.
  final bool? answer;

  /// The user chose or typed [name] himself.
  final bool picked;

  /// The catalog product the line is about now: the one asked about, else [name].
  String get subject => asking ? source.match! : name;

  SheetLine copyWith({
    List<String>? names,
    String? name,
    Amount? amount,
    bool? selected,
    bool? asking,
    bool? answer,
    bool? picked,
  }) => SheetLine(
    source: source,
    names: names ?? this.names,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    selected: selected ?? this.selected,
    asking: asking ?? this.asking,
    answer: answer ?? this.answer,
    picked: picked ?? this.picked,
  );
}

class ResultSheetState {
  const ResultSheetState({
    required this.groupId,
    required this.capture,
    required this.toCatalog,
    required this.lines,
    this.writing = false,
  });

  /// The group the reading belongs to.
  final String groupId;
  final Capture capture;

  /// Opened from "New product": what is taken goes to the catalog only.
  final bool toCatalog;
  final List<SheetLine> lines;
  final bool writing;

  ResultSheetState copyWith({List<SheetLine>? lines, bool? writing}) =>
      ResultSheetState(
        groupId: groupId,
        capture: capture,
        toCatalog: toCatalog,
        lines: lines ?? this.lines,
        writing: writing ?? this.writing,
      );
}

/// A [SheetLine] as it is shown, with what the list says about it now.
class SheetRowView {
  const SheetRowView({
    required this.index,
    required this.line,
    required this.isNew,
    required this.inList,
    this.lockedBy,
  });

  final int index;
  final SheetLine line;
  final bool isNew;

  /// Already a product of the list (not in the archive).
  final bool inList;

  /// The partner who has marked the product: the row is locked.
  final String? lockedBy;

  bool get selected => line.selected && lockedBy == null;
}

Product? _named(ListState? list, String name) =>
    list?.products.where((p) => ProductNames.same(p.name, name)).firstOrNull;

List<SheetRowView> _rows(
  ResultSheetState sheet,
  ListState? list,
  List<Product> archived,
) {
  return [
    for (final (index, line) in sheet.lines.indexed)
      () {
        final product = _named(list, line.subject);
        final partner = product == null || list!.myMarkIds.contains(product.id)
            ? null
            : list.partnerOf(product.id);
        return SheetRowView(
          index: index,
          line: line,
          isNew:
              product == null &&
              !archived.any((p) => ProductNames.same(p.name, line.subject)),
          inList: product != null,
          lockedBy: partner,
        );
      }(),
  ];
}

final resultSheetRowsProvider = Provider<List<SheetRowView>>((ref) {
  final sheet = ref.watch(resultSheetProvider);
  if (sheet == null) return const [];
  return _rows(
    sheet,
    ref.watch(listViewModelProvider).value,
    // A name from the archive comes back, so it is not new.
    ref.watch(archivedProductsProvider).value ?? const [],
  );
});

/// What a written sheet has to tell.
class SheetWritten {
  const SheetWritten(this.result, {required this.selected});
  final SheetResult result;

  /// How many different products were sent to be written.
  final int selected;
}

/// The result of one reading while the user goes through it. It belongs to the group
/// it was read in: a group switch or sign-out drops it.
class ResultSheetViewModel extends Notifier<ResultSheetState?> {
  @override
  ResultSheetState? build() {
    ref.watch(activeGroupIdProvider);
    ref.watch(currentUserIdProvider);
    return null;
  }

  /// False when there is no list to write to.
  bool open(Capture capture, {required bool toCatalog}) {
    final groupId = ref.read(activeGroupIdProvider);
    if (groupId == null || capture.lines.isEmpty) return false;
    final list = ref.read(listViewModelProvider).value;
    state = ResultSheetState(
      groupId: groupId,
      capture: capture,
      toCatalog: toCatalog,
      lines: [
        for (final line in capture.lines)
          _first(capture, line, list, toCatalog),
      ],
    );
    return true;
  }

  SheetLine _first(
    Capture capture,
    CaptureLine line,
    ListState? list,
    bool toCatalog,
  ) {
    final asking = line.trust == CaptureTrust.question && line.match != null;
    final name = asking ? line.names.first : line.label;
    final match = line.match;
    final names = [
      if (match != null && !asking) match,
      for (final n in line.names)
        if (match == null || !ProductNames.same(n, match)) n,
      if (match != null && asking) match,
    ];
    // A receipt takes by itself only what it is sure of; speech and a photo of
    // things take everything.
    var selected =
        !asking &&
        (capture.kind != CaptureKind.receipt ||
            line.trust == CaptureTrust.known);
    if (toCatalog) selected = !asking && _named(list, name) == null;
    return SheetLine(
      source: line,
      names: names,
      name: name,
      amount: line.amount,
      selected: selected,
      asking: asking,
    );
  }

  void _change(int index, SheetLine Function(SheetLine line) change) {
    final sheet = state;
    if (sheet == null || index < 0 || index >= sheet.lines.length) return;
    final lines = [...sheet.lines];
    lines[index] = change(lines[index]);
    state = sheet.copyWith(lines: lines);
  }

  void select(int index, bool selected) =>
      _change(index, (l) => l.copyWith(selected: selected));

  /// "Select all": every line, but one with an open question stays where it is.
  void selectAll() {
    final sheet = state;
    if (sheet == null) return;
    state = sheet.copyWith(
      lines: [
        for (final l in sheet.lines) l.asking ? l : l.copyWith(selected: true),
      ],
    );
  }

  /// A name from the offered ones; it also answers an open question.
  void choose(int index, String name) => _change(
    index,
    (l) => l.copyWith(name: name, asking: false, picked: true),
  );

  /// A name typed by the user. False when another line already has it.
  bool enterName(int index, String raw) {
    final sheet = state;
    final name = ProductNames.normalize(raw);
    if (sheet == null || name.isEmpty) return false;
    final taken = sheet.lines.indexed.any(
      (e) => e.$1 != index && ProductNames.same(e.$2.subject, name),
    );
    if (taken) return false;
    _change(index, (l) {
      final known = l.names
          .where((n) => ProductNames.same(n, name))
          .firstOrNull;
      return l.copyWith(
        names: known == null ? [...l.names, name] : null,
        name: known ?? name,
        asking: false,
        picked: true,
      );
    });
    return true;
  }

  void setAmount(int index, Amount amount) =>
      _change(index, (l) => l.copyWith(amount: amount));

  /// The answer to "Is this your Milk?".
  void answer(int index, bool yes) {
    final toCatalog = state?.toCatalog ?? false;
    _change(
      index,
      (l) => l.copyWith(
        asking: false,
        answer: yes,
        name: yes ? l.source.match : null,
        // To the plan "Yes" takes the product; to the catalog it is there already,
        // and a "No" makes it a new one.
        selected: toCatalog ? !yes : yes,
      ),
    );
  }

  void close() => state = null;

  /// Writes the selected lines and drops the sheet. Null when nothing was written:
  /// the write failed (the sheet stays) or the sheet no longer belongs here.
  Future<SheetWritten?> apply(SheetTarget target) async {
    final sheet = state;
    if (sheet == null || sheet.writing) return null;
    if (sheet.groupId != ref.read(activeGroupIdProvider)) return null;
    final list = ref.read(listViewModelProvider).value;
    // Built here: the rows' provider depends on this one. Which names are new does
    // not matter to the write.
    final views = _rows(sheet, list, const []);
    final rows = [
      for (final v in views)
        if (v.selected)
          SheetRow(
            productId: _named(list, v.line.name)?.id,
            name: v.line.name,
            amount: v.line.amount,
            price: v.line.source.price,
            discount: v.line.source.discount,
            printed: v.line.source.printed,
          ),
    ];
    if (rows.isEmpty) return null;
    state = sheet.copyWith(writing: true);
    final vm = ref.read(listViewModelProvider.notifier);
    final result = await vm.applySheet(
      rows,
      target: target,
      receipt: sheet.capture.receipt,
    );
    if (!ref.mounted) return null;
    if (result == null) {
      if (state != null) state = state!.copyWith(writing: false);
      return null;
    }
    await _learn(sheet, views, result);
    if (ref.mounted) state = null;
    return SheetWritten(
      result,
      selected: {for (final r in rows) r.name.toLowerCase()}.length,
    );
  }

  /// Receipt lines: what the user confirmed or named is remembered for the group, a
  /// refused pair is forgotten.
  Future<void> _learn(
    ResultSheetState sheet,
    List<SheetRowView> views,
    SheetResult result,
  ) async {
    final products = [
      ...?ref.read(listViewModelProvider).value?.products,
      // The list may not have heard of the write yet.
      ...result.undo.created,
    ];
    final learned = <String, String>{};
    final forgotten = <String>[];
    for (final view in views) {
      final line = view.line;
      final printed = line.source.printed;
      if (printed == null) continue;
      final key = printedKey(printed);
      if (key.isEmpty) continue;
      final confirmed = line.answer == true || line.picked;
      final product = products
          .where((p) => ProductNames.same(p.name, line.name))
          .firstOrNull;
      if (confirmed && product != null) {
        learned[key] = product.id;
      } else if (line.answer == false) {
        if (view.selected && product != null) {
          learned[key] = product.id;
        } else {
          forgotten.add(key);
        }
      }
    }
    final aliases = ref.read(receiptAliasRepositoryProvider);
    if (learned.isNotEmpty) await aliases.learn(sheet.groupId, learned);
    if (forgotten.isNotEmpty) await aliases.forget(sheet.groupId, forgotten);
  }

  /// Takes back what a sheet added; kept here so the notice can call it after the
  /// sheet is gone.
  Future<void> undo(SheetUndo undo) =>
      ref.read(listViewModelProvider.notifier).undoSheet(undo);
}

final resultSheetProvider =
    NotifierProvider<ResultSheetViewModel, ResultSheetState?>(
      ResultSheetViewModel.new,
    );
