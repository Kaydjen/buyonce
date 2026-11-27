import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/utils/clip.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_names.dart';
import '../../domain/models/receipt_review.dart';
import '../../l10n/l10n.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/receipt/receipt_review_view_model.dart';
import '../view_models/receipt/receipt_scan_view_model.dart';
import '../widgets/accent_button.dart';
import '../widgets/accent_dot.dart';
import '../widgets/amount_text.dart';
import '../widgets/card_dialog.dart';
import '../widgets/card_sheet.dart';
import '../widgets/card_title.dart';
import '../widgets/group_dialogs.dart';
import '../widgets/groove.dart';
import '../widgets/inset.dart';
import '../widgets/panel.dart';
import '../widgets/plain_button.dart';
import '../widgets/problem_dialog.dart';
import 'receipt_photo_viewer.dart';

/// What a scanned receipt says about the user's list, before anything is written, in two
/// pages of one route (so the answers live as long as the review does).
///
/// Page 1 asks about the lines the app is not sure of ("Is this your Milk?": Yes, or
/// "No, other" with a picker); it is skipped when there is nothing to ask, and left by
/// itself when the last open question gets its answer. Page 2,
/// "Found on the receipt", shows two groups ("Known products" and "New products")
/// whose rows are ticked or not, and one button that writes what is ticked. Nothing
/// appears, disappears or moves: a control that cannot act is disabled. Back from page 2
/// returns to page 1 with the answers; back from the first page asks before leaving.
class ReceiptReviewScreen extends ConsumerStatefulWidget {
  const ReceiptReviewScreen({super.key});

  @override
  ConsumerState<ReceiptReviewScreen> createState() =>
      _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends ConsumerState<ReceiptReviewScreen> {
  late bool _onQuestions;
  bool _marking = false;

  /// The groups the user opened or closed; the others follow [_openByDefault].
  final _open = <ReviewGroup, bool>{};

  ReceiptReviewViewModel get _vm => ref.read(receiptReviewProvider.notifier);

  @override
  void initState() {
    super.initState();
    // The question list is fixed when the review starts, so this is decided once.
    _onQuestions =
        ref.read(receiptReviewProvider)?.questionIds.isNotEmpty ?? false;
  }

  Future<void> _back() async {
    if (_marking) return;
    final review = ref.read(receiptReviewProvider);
    if (!_onQuestions && (review?.questionIds.isNotEmpty ?? false)) {
      setState(() => _onQuestions = true);
      return;
    }
    final l10n = context.l10n;
    final leave = await showProblemDialog(
      context,
      icon: Icons.delete_outline,
      title: l10n.receiptLeaveTitle,
      action: l10n.receiptLeave,
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  Future<void> _mark() async {
    final review = ref.read(receiptReviewProvider);
    if (_marking || review == null) return;
    setState(() => _marking = true);
    final n = await ref
        .read(listViewModelProvider.notifier)
        .applyReceipt(review);
    if (!mounted) return;
    if (n != null) {
      // The toast counts the new marks only, as the button did.
      Navigator.of(context).pop(review.checkedCount);
      return;
    }
    setState(() => _marking = false);
    final l10n = context.l10n;
    final again = await showProblemDialog(
      context,
      icon: Icons.warning_amber_outlined,
      title: l10n.couldntMark,
      action: l10n.tryAgain,
    );
    if (again && mounted) await _mark();
  }

  void _openPhotos() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ReceiptPhotoViewer(
        photos: ref.read(receiptScanProvider.notifier).photos,
      ),
    ),
  );

  /// A line of the receipt that is not on the list: a new name for it.
  Future<void> _rename(ReviewRow row) async {
    final l10n = context.l10n;
    await showCardDialog<void>(
      context,
      builder: (_) => PromptDialog(
        title: l10n.rename,
        hint: l10n.nameHint,
        confirm: l10n.save,
        initial: row.name,
        maxLength: maxProductNameLength,
        onSubmit: (text) async {
          if (ProductNames.normalize(text).isEmpty) return l10n.enterName;
          _vm.rename(row.id, text);
          return null;
        },
      ),
    );
  }

  /// "No, other": the products this line could be, or "None of these".
  Future<void> _pickAnswer(ReceiptReview review, ReviewQuestion q) =>
      showCardSheet<void>(
        context,
        builder: (_) => _ProductPicker(
          products: review.pickableFor(q.id),
          all: review.products,
          current: q.answer.kind == AnswerKind.other ? q.answer.product : null,
          onAdd: (name) => _vm.answerName(q.id, name),
          onPick: (p) => _vm.answer(
            q.id,
            p == null
                ? ReviewAnswer.notOnList
                : p.id == q.candidate.id
                ? ReviewAnswer.yes
                : ReviewAnswer.other(p),
          ),
        ),
      );

  /// A tap on a row of page 2. Ticking an open question says yes to it; a line answered
  /// "None of these" is a new line and only ticks.
  void _toggleRow(ReceiptReview review, ReviewRow row) {
    if (_marking) return;
    final asked = review.questionIds.contains(row.id);
    final kind = review.answerOf(row.id).kind;
    if (asked && !row.checked && kind == AnswerKind.none) {
      _vm.answer(row.id, ReviewAnswer.yes);
    } else {
      _vm.toggle(row.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The last open question answered (in any way): page 2 at once. Changing an answer
    // later, after coming back, does not move on again.
    ref.listen(receiptReviewProvider, (prev, next) {
      if (_onQuestions &&
          (prev?.openQuestions ?? 0) > 0 &&
          next != null &&
          next.openQuestions == 0) {
        setState(() => _onQuestions = false);
      }
    });
    final review = ref.watch(receiptReviewProvider);
    final l10n = context.l10n;
    if (review == null) {
      // The review was dropped (the screen is leaving): nothing to show.
      return const Scaffold(body: SizedBox.shrink());
    }
    final hasPhotos = ref.watch(
      receiptScanProvider.select((s) => s.photos > 0),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(review.store ?? l10n.receiptTitle),
          actions: [
            if (hasPhotos)
              IconButton(
                key: const Key('viewReceipt'),
                tooltip: l10n.receiptViewTooltip,
                onPressed: _openPhotos,
                icon: const Icon(Icons.receipt_long_outlined),
              ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: _onQuestions
                  ? _questionsPage(review)
                  : _summaryPage(review),
            ),
            _onQuestions ? _questionsBar(review) : _summaryBar(review),
          ],
        ),
      ),
    );
  }

  // ---- page 1: the questions ------------------------------------------------------

  Widget _questionsPage(ReceiptReview review) {
    final t = context.tokens;
    final questions = review.questions;
    return ListView(
      key: const Key('questionsPage'),
      padding: EdgeInsets.fromLTRB(t.gutter, 8, t.gutter, 16),
      children: [
        Panel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _DotTitle(context.l10n.receiptCheckItems(questions.length)),
              const _CardGroove(),
              for (var i = 0; i < questions.length; i++) ...[
                if (i > 0) const _CardGroove(),
                _QuestionTile(
                  key: ValueKey('question-${questions[i].id}'),
                  question: questions[i],
                  onYes: () => _vm.answer(questions[i].id, ReviewAnswer.yes),
                  onOther: () => _pickAnswer(review, questions[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _questionsBar(ReceiptReview review) {
    final l10n = context.l10n;
    return _BottomBar(
      child: Row(
        children: [
          Expanded(
            child: PlainButton(
              key: const Key('allYes'),
              label: l10n.receiptAllYes,
              onPressed: review.openQuestions < 2 ? null : _vm.answerAllYes,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: PlainButton(
              key: const Key('next'),
              raised: true,
              label: l10n.receiptNext,
              onPressed: () => setState(() => _onQuestions = false),
            ),
          ),
        ],
      ),
    );
  }

  // ---- page 2: found on the receipt -----------------------------------------------

  Widget _summaryPage(ReceiptReview review) {
    final t = context.tokens;
    final l10n = context.l10n;
    return ListView(
      key: const Key('summaryPage'),
      padding: EdgeInsets.fromLTRB(t.gutter, 8, t.gutter, 16),
      children: [
        Panel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CardTitle(
                review.allAlreadyMine
                    ? l10n.receiptAlreadyMarked
                    : l10n.receiptFoundTitle,
              ),
              // An empty group is not shown.
              for (final (group, name) in [
                (ReviewGroup.fromList, l10n.receiptFromList),
                (ReviewGroup.notFromList, l10n.receiptNotFromList),
              ])
                if (review.groupRows(group).isNotEmpty) ...[
                  const _CardGroove(),
                  ..._group(review, group, name, header: _needsHeader(review)),
                ],
            ],
          ),
        ),
      ],
    );
  }

  /// The known products are open; the new ones too when they are the only group.
  bool _openByDefault(ReceiptReview review, ReviewGroup group) =>
      group == ReviewGroup.fromList ||
      review.groupRows(ReviewGroup.fromList).isEmpty;

  /// "Known products" alone needs no header (it only confuses): its rows stand right
  /// under the title. "New products" keeps its header, which says the rows are new.
  bool _needsHeader(ReceiptReview review) =>
      review.groupRows(ReviewGroup.notFromList).isNotEmpty;

  List<Widget> _group(
    ReceiptReview review,
    ReviewGroup group,
    String name, {
    required bool header,
  }) {
    final rows = review.groupRows(group);
    final open = !header || (_open[group] ?? _openByDefault(review, group));
    final ticked = review.groupTicked(group);
    final total = review.groupTotal(group);
    final changeable = rows.any((r) => !r.locked);
    return [
      if (header)
        _GroupRow(
          key: ValueKey('group-${group.name}'),
          group: group,
          name: name,
          open: open,
          count: ticked == total
              ? '$total'
              : context.l10n.receiptOfCount(ticked, total),
          tick: review.groupTick(group),
          onOpen: () => setState(() => _open[group] = !open),
          onTick: changeable && !_marking ? () => _vm.toggleGroup(group) : null,
        ),
      if (open)
        for (final row in rows)
          _ItemRow(
            key: ValueKey('row-${row.id}'),
            row: row,
            onTap: row.locked ? null : () => _toggleRow(review, row),
            onLongPress: row.isNew && !row.locked && !_marking
                ? () => _rename(row)
                : null,
          ),
    ];
  }

  Widget _summaryBar(ReceiptReview review) {
    final l10n = context.l10n;
    final n = review.checkedCount;
    return _BottomBar(
      child: SizedBox(
        width: double.infinity,
        child: AccentButton(
          buttonKey: const Key('markReceipt'),
          label: n == 0 ? l10n.nothingToMark : l10n.markAsBought(n),
          dot: n > 0 && !_marking,
          // Ticked new lines also become products of the list.
          note: review.chosen.any((r) => r.isNew) ? l10n.receiptAddsNew : null,
          // Nothing new ticked: the button closes the review; products I already
          // marked still take the receipt's prices on the way.
          onPressed: _marking
              ? null
              : n == 0 && review.chosen.isEmpty
              ? () => Navigator.of(context).pop()
              : _mark,
        ),
      ),
    );
  }
}

/// The hairline under a card title and between its blocks.
class _CardGroove extends StatelessWidget {
  const _CardGroove();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 16),
    child: Groove(tight: true),
  );
}

/// The buttons at the foot of a page: fixed, above the system bar.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        context.tokens.gutter,
        8,
        context.tokens.gutter,
        16,
      ),
      child: child,
    ),
  );
}

/// A card title that carries the screen's one accent dot.
class _DotTitle extends StatelessWidget {
  const _DotTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AccentDot(size: 9),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                t.capsTitles ? text.toUpperCase() : text,
                key: const Key('questionsTitle'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium!
                    .copyWith(color: t.muted, letterSpacing: t.captionSpacing),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One question: the printed line, "Is this your Milk?", and the two answers.
class _QuestionTile extends StatelessWidget {
  const _QuestionTile({
    super.key,
    required this.question,
    required this.onYes,
    required this.onOther,
  });

  final ReviewQuestion question;
  final VoidCallback onYes;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l10n = context.l10n;
    final theme = Theme.of(context).textTheme;
    final answer = question.answer;
    final id = question.id;
    final otherLabel = switch (answer.kind) {
      AnswerKind.other => l10n.receiptOtherAnswer(answer.product!.name),
      AnswerKind.newName => l10n.receiptOtherAnswer(answer.name!),
      AnswerKind.notOnList => l10n.receiptNotOnList,
      _ => l10n.receiptNoOther,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            question.raws.join(' · '),
            key: ValueKey('printed-$id'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.bodySmall!.copyWith(color: t.muted),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.receiptIsThisYour(question.candidate.name),
            key: ValueKey('ask-$id'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyLarge,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PlainButton(
                  key: ValueKey('other-$id'),
                  compact: true,
                  raised:
                      answer.kind == AnswerKind.other ||
                      answer.kind == AnswerKind.notOnList,
                  label: otherLabel,
                  onPressed: onOther,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PlainButton(
                  key: ValueKey('yes-$id'),
                  compact: true,
                  raised: answer.kind == AnswerKind.yes,
                  label: l10n.receiptYes,
                  onPressed: onYes,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The header of a group: chevron, name, how many are ticked, the group's checkbox.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    super.key,
    required this.group,
    required this.name,
    required this.open,
    required this.count,
    required this.tick,
    required this.onOpen,
    required this.onTick,
  });

  final ReviewGroup group;
  final String name;
  final bool open;
  final String count;
  final GroupTick tick;
  final VoidCallback onOpen;
  final VoidCallback? onTick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            key: ValueKey('groupOpen-${group.name}'),
            onTap: onOpen,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    Icon(
                      open ? Icons.expand_more : Icons.chevron_right,
                      color: t.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleMedium,
                      ),
                    ),
                    Text(
                      count,
                      key: ValueKey('count-${group.name}'),
                      style: theme.bodyMedium!.copyWith(color: t.muted),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
        _TickBox(
          key: ValueKey('groupTick-${group.name}'),
          tick: tick,
          onTap: onTick,
        ),
      ],
    );
  }
}

/// One line of the receipt: its name, the printed text, the amount, the checkbox. The
/// whole row toggles; a long press on a new line renames it.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.row,
    required this.onTap,
    required this.onLongPress,
  });

  final ReviewRow row;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context).textTheme;
    final amount = amountText(context, row.amount);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.only(left: 20),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            row.name,
                            key: ValueKey('name-${row.id}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      row.raws.join(' · '),
                      key: ValueKey('printed-${row.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall!.copyWith(color: t.muted),
                    ),
                  ],
                ),
              ),
            ),
            if (amount.isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(
                amount,
                key: ValueKey('amount-${row.id}'),
                style: theme.bodyMedium!.copyWith(color: t.muted),
              ),
            ],
            _TickBox(
              key: ValueKey('check-${row.id}'),
              tick: row.checked ? GroupTick.all : GroupTick.none,
              onTap: null,
            ),
          ],
        ),
      ),
    );
  }
}

/// A round checkbox: empty, a minus (some) or a check (all). With [onTap] it takes the
/// tap itself (a group's box); without, the row around it does.
class _TickBox extends StatelessWidget {
  const _TickBox({super.key, required this.tick, required this.onTap});

  final GroupTick tick;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = tick != GroupTick.none;
    final box = Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? t.tint : null,
        border: Border.all(color: on ? t.text : t.muted, width: 1.5),
      ),
      child: on
          ? Icon(
              tick == GroupTick.all ? Icons.check : Icons.remove,
              size: 16,
              color: t.text,
            )
          : null,
    );
    return Semantics(
      checked: tick == GroupTick.all,
      mixed: tick == GroupTick.some,
      child: SizedBox(
        width: 56,
        height: 56,
        child: onTap == null
            ? Center(child: box)
            : InkResponse(
                onTap: onTap,
                radius: 28,
                child: Center(child: box),
              ),
      ),
    );
  }
}

/// The list to point a question at: search (it is also the name of a new product, as in
/// Plan: "Add «text»" comes first when no product has that name), the products offered
/// (planned first), and last "None of these".
class _ProductPicker extends StatefulWidget {
  const _ProductPicker({
    required this.products,
    required this.all,
    required this.current,
    required this.onPick,
    required this.onAdd,
  });

  final List<Product> products;

  /// Every product of the list: a typed name equal to one of them is not offered as new.
  final List<Product> all;
  final Product? current;

  /// The chosen product, or null for "None of these".
  final ValueChanged<Product?> onPick;

  /// A new product named by the user.
  final ValueChanged<String> onAdd;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _query = '';

  void _pick(Product? product) {
    Navigator.of(context).pop();
    widget.onPick(product);
  }

  void _add(String name) {
    Navigator.of(context).pop();
    widget.onAdd(name);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final typed = ProductNames.normalize(_query);
    final q = typed.toLowerCase();
    final shown = [
      for (final p in widget.products)
        if (q.isEmpty || p.name.toLowerCase().contains(q)) p,
    ];
    final canAdd =
        typed.isNotEmpty &&
        !widget.all.any((p) => ProductNames.same(p.name, typed));
    final media = MediaQuery.of(context);
    final height = (media.size.height - media.viewInsets.bottom) * 0.4;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SheetCard(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SoftField(
              child: TextField(
                key: const Key('pickerSearch'),
                autofocus: true,
                decoration: InputDecoration(hintText: context.l10n.search),
                maxLength: maxProductNameLength,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                textInputAction: TextInputAction.done,
                onChanged: (v) => setState(() => _query = v),
                onSubmitted: (_) {
                  if (canAdd) _add(typed);
                },
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height),
            child: ListView(
              shrinkWrap: true,
              children: [
                if (canAdd)
                  ListTile(
                    key: const Key('pickAdd'),
                    leading: Icon(Icons.add, color: t.text),
                    title: Text(context.l10n.addQuery(typed)),
                    onTap: () => _add(typed),
                  ),
                for (final p in shown)
                  ListTile(
                    key: ValueKey('pick-${p.id}'),
                    title: Text(p.name),
                    trailing: p.id == widget.current?.id
                        ? Icon(Icons.check, color: t.text)
                        : null,
                    onTap: () => _pick(p),
                  ),
              ],
            ),
          ),
          ListTile(
            key: const Key('pickNone'),
            title: Text(context.l10n.receiptNoneOfThese),
            onTap: () => _pick(null),
          ),
        ],
      ),
    );
  }
}
