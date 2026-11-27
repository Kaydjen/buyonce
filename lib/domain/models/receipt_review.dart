import 'amount.dart';
import 'money.dart';
import 'product.dart';
import 'product_names.dart';
import 'receipt.dart';
import 'receipt_matching.dart';
import 'receipt_reading.dart';

/// One row of the review screen: a product the receipt line(s) stand for. A row with a
/// [product] is a catalog product ("Found"); a row without one will be created ("New").
class ReviewRow {
  const ReviewRow({
    required this.id,
    this.product,
    required this.name,
    required this.proposed,
    required this.amount,
    this.price,
    this.discount,
    required this.raws,
    required this.checked,
    this.alreadyMine = false,
    this.partnerHas = false,
    this.doubtful = false,
    this.meaning,
    this.fromAlias = false,
  });

  /// Stable inside one review (`r0`, `r1`, ...).
  final String id;

  /// The catalog product, null for a new one.
  final Product? product;

  /// The shown name: the product's own, or the proposed new name (editable).
  final String name;

  /// The name the model proposed for a new product; [ReceiptReview.pick] returns here
  /// when the user chooses "New product".
  final String proposed;

  final Amount amount;

  /// What was paid for the row (null = unknown), after line discounts; kept as read.
  final Money? price;
  final Money? discount;

  /// The printed lines behind the row, in receipt order (shown under the name when they
  /// differ from it).
  final List<String> raws;

  final bool checked;

  /// I already marked this product in my open trip: the receipt only attaches amount
  /// and price to that mark.
  final bool alreadyMine;

  /// The partner marked it: their mark is read-only, so the row is hidden and never
  /// counted or written.
  final bool partnerHas;

  /// The match is only a candidate (`MatchTier.check`): not ticked until the user says
  /// so, the printed text beside it is what they check it against.
  final bool doubtful;

  /// The reader's short reading of the printed text ("jaja = яйця").
  final String? meaning;

  /// This printed text was confirmed by the user before.
  final bool fromAlias;

  bool get isNew => product == null;

  /// The partner's mark and not mine: the row is not shown, counted or written.
  bool get hidden => partnerHas && !alreadyMine;

  /// Already marked by me: ticked, and the user cannot change it; the receipt still
  /// attaches its amount and price to that mark.
  bool get locked => alreadyMine;

  /// Shown on screen 2: neither the partner's mark nor mine (mine is already bought,
  /// so it is not offered again; it is still written to take the receipt's price).
  bool get shown => !partnerHas && !alreadyMine;

  ReviewRow copyWith({
    Product? product,
    bool clearProduct = false,
    String? name,
    Amount? amount,
    Money? price,
    Money? discount,
    bool clearPrice = false,
    bool clearDiscount = false,
    List<String>? raws,
    bool? checked,
    bool? alreadyMine,
    bool? partnerHas,
    bool? doubtful,
  }) => ReviewRow(
    id: id,
    product: clearProduct ? null : product ?? this.product,
    name: name ?? this.name,
    proposed: proposed,
    amount: amount ?? this.amount,
    price: clearPrice ? null : price ?? this.price,
    discount: clearDiscount ? null : discount ?? this.discount,
    raws: raws ?? this.raws,
    checked: checked ?? this.checked,
    alreadyMine: alreadyMine ?? this.alreadyMine,
    partnerHas: partnerHas ?? this.partnerHas,
    doubtful: doubtful ?? this.doubtful,
    meaning: meaning,
    fromAlias: fromAlias,
  );
}

/// What the user said to one question of screen 1.
enum AnswerKind { none, yes, other, newName, notOnList }

/// The answer to a question: none yet, "yes, it is [ReviewQuestion.candidate]", "other"
/// (it is [product]), a new product the user named ([name]) or "not on the list".
class ReviewAnswer {
  const ReviewAnswer._(this.kind, this.product) : name = null;
  const ReviewAnswer.other(Product this.product)
    : kind = AnswerKind.other,
      name = null;
  const ReviewAnswer.newName(String this.name)
    : kind = AnswerKind.newName,
      product = null;

  static const none = ReviewAnswer._(AnswerKind.none, null);
  static const yes = ReviewAnswer._(AnswerKind.yes, null);
  static const notOnList = ReviewAnswer._(AnswerKind.notOnList, null);

  final AnswerKind kind;

  /// Only for [AnswerKind.other].
  final Product? product;

  /// Only for [AnswerKind.newName].
  final String? name;

  bool get isOpen => kind == AnswerKind.none;

  @override
  bool operator ==(Object other) =>
      other is ReviewAnswer &&
      other.kind == kind &&
      other.product?.id == product?.id &&
      other.name == name;

  @override
  int get hashCode => Object.hash(kind, product?.id, name);
}

/// One doubtful line of screen 1: "Is this your [candidate]?". The list of questions is
/// fixed when the review starts; an answer never removes a question.
class ReviewQuestion {
  const ReviewQuestion({
    required this.id,
    required this.raws,
    required this.candidate,
    required this.answer,
    this.meaning,
  });

  /// The id of the row the question is about (stable inside one review).
  final String id;

  /// The printed line(s).
  final List<String> raws;

  /// The product the app guessed.
  final Product candidate;
  final ReviewAnswer answer;

  /// The reader's short reading of the printed text.
  final String? meaning;
}

/// The two groups of screen 2.
enum ReviewGroup {
  /// Found rows and all questions.
  fromList,

  /// New-product lines.
  notFromList,
}

/// The state of a group's checkbox over its toggleable rows.
enum GroupTick { none, some, all }

/// What an explicit answer teaches: printed key -> product id to remember, printed key
/// -> name of a product created by this receipt (its id is known only after the write),
/// and printed keys to forget.
class ReceiptLearning {
  const ReceiptLearning({
    this.learn = const {},
    this.learnNames = const {},
    this.forget = const [],
  });
  final Map<String, String> learn;
  final Map<String, String> learnNames;
  final List<String> forget;
}

/// What the user reviews before "Mark N": the items of a [ReceiptReading] matched with
/// the catalog, merged by product, with the user's choices (checked, amount, new name).
/// Immutable: every change returns a new review. Nothing here writes anything.
///
/// Rules: a confirmed match starts checked; a candidate ("check") and a line that is not
/// on the list start unchecked, because a wrong tick hides a need and nobody notices; a
/// product the partner marked is locked and unchecked; two lines of one product are one
/// row; a new name equal to a catalog product turns the row into that product.
class ReceiptReview {
  ReceiptReview._({
    required List<ReviewRow> base,
    this.questionIds = const [],
    this.answers = const {},
    required this.products,
    required this.myMarkIds,
    required this.partnerMarkIds,
    this.skipped = 0,
    this.store,
    this.date,
    this.total,
    this.discount,
    this.pricesMayBeWrong = false,
  }) : _base = base; // ignore: prefer_initializing_formals

  /// Builds the review. [products] are the ACTIVE products; [myMarkIds] and
  /// [partnerMarkIds] are the product ids marked in the open trips of the group.
  factory ReceiptReview.from(
    ReceiptReading reading, {
    required List<Product> products,
    required Set<String> myMarkIds,
    required Set<String> partnerMarkIds,
  }) {
    final byName = {
      for (final p in products) ProductNames.normalize(p.name).toLowerCase(): p,
    };
    var review = ReceiptReview._(
      base: const [],
      products: products,
      myMarkIds: myMarkIds,
      partnerMarkIds: partnerMarkIds,
      skipped: reading.lines
          .where((l) => l.kind != ReceiptLineKind.item)
          .length,
      store: reading.store,
      date: reading.date,
      total: reading.total,
      discount: reading.discount,
      pricesMayBeWrong: reading.linesMatchTotal == false,
    );
    var next = 0;
    for (final line in reading.items) {
      final product = line.match == null
          ? null
          : byName[ProductNames.normalize(line.match!).toLowerCase()];
      final name = product?.name ?? line.name ?? line.raw;
      final row = review._fresh(
        'r${next++}',
        product: product,
        name: name,
        proposed: line.name ?? line.raw,
        amount: line.amount,
        price: line.price,
        discount: line.discount,
        raws: [line.raw],
        doubtful: product != null && line.tier == MatchTier.check,
        meaning: line.meaning,
        fromAlias: line.fromAlias,
      );
      review = review._add(row);
    }
    // The questions are fixed here: the doubtful rows the partner has not marked.
    return review._copy(
      review._base,
      questionIds: [
        for (final r in review._base)
          if (r.doubtful && !r.hidden) r.id,
      ],
    );
  }

  /// The rows as the user changed them, before the answers are applied.
  final List<ReviewRow> _base;

  /// The ids of the rows that are questions, fixed at the start, in receipt order.
  final List<String> questionIds;

  /// The answers by question id; a question without an entry is open.
  final Map<String, ReviewAnswer> answers;

  /// The rows as they stand now: a question row carries its answer (an "other" answer
  /// points it at that product). Rows of one product are NOT merged here after the
  /// start, so a question never disappears; [chosen] merges what is written.
  late final List<ReviewRow> rows = [for (final b in _base) _applied(b)];
  final List<Product> products;
  final Set<String> myMarkIds;
  final Set<String> partnerMarkIds;

  /// Lines that are not items (discounts, totals, VAT): shown only as a count.
  final int skipped;
  final String? store;
  final DateTime? date;

  /// The printed total and the receipt-wide discount, kept for the trip's record.
  final Money? total;
  final Money? discount;

  /// The lines do not add up to the printed total: the screen says so without amounts.
  final bool pricesMayBeWrong;

  /// The shown rows of catalog products (marked ones, mine or the partner's, are not).
  List<ReviewRow> get found => [
    for (final r in rows)
      if (!r.isNew && r.shown) r,
  ];

  /// The shown rows of new products.
  List<ReviewRow> get fresh => [
    for (final r in rows)
      if (r.isNew && r.shown) r,
  ];

  /// Every product of the receipt is already marked by me and nothing else is left:
  /// screen 2 says so instead of showing an empty card.
  bool get allAlreadyMine =>
      found.isEmpty && fresh.isEmpty && rows.any((r) => r.alreadyMine);

  /// Matches both readers (or the user's earlier confirmation) stand behind.
  List<ReviewRow> get confirmed => [
    for (final r in found)
      if (!r.doubtful) r,
  ];

  /// Exactly what "Mark N" writes: the checked rows that are not the partner's, rows of
  /// one product merged into one (so the count is the number of marks written).
  List<ReviewRow> get chosen {
    final out = <ReviewRow>[];
    for (final r in rows) {
      if (!r.checked || r.hidden) continue;
      final id = r.product?.id;
      final at = id == null ? -1 : out.indexWhere((o) => o.product?.id == id);
      if (at < 0) {
        out.add(r);
      } else {
        out[at] = _mergeRows(out[at], r);
      }
    }
    return out;
  }

  /// N of "Mark as bought: N": the new marks (a product I already marked only takes
  /// the receipt's price, it is not counted).
  int get checkedCount => chosen.where((r) => !r.alreadyMine).length;

  // ---- screen 1: the questions ----------------------------------------------------

  /// The questions in receipt order, each with its answer; the list never shrinks.
  List<ReviewQuestion> get questions => [
    for (final id in questionIds)
      if (_baseRow(id) case final b?)
        ReviewQuestion(
          id: id,
          raws: b.raws,
          candidate: b.product!,
          answer: answerOf(id),
          meaning: b.meaning,
        ),
  ];

  ReviewAnswer answerOf(String id) => answers[id] ?? ReviewAnswer.none;

  /// How many questions have no answer yet.
  int get openQuestions => [
    for (final id in questionIds)
      if (answerOf(id).isOpen) id,
  ].length;

  /// Sets the answer of a question (replacing an earlier one). "yes", "other" and a new
  /// name tick the row, "not on the list" and "none" untick it. Not a question: nothing
  /// changes.
  ReceiptReview answer(String id, ReviewAnswer answer) {
    if (!questionIds.contains(id)) return this;
    final tick =
        answer.kind == AnswerKind.yes ||
        answer.kind == AnswerKind.other ||
        answer.kind == AnswerKind.newName;
    return _copy(
      [for (final r in _base) r.id == id ? r.copyWith(checked: tick) : r],
      answers: {...answers, id: answer},
    );
  }

  /// "No, other" with a typed name: a catalog product of that name is the answer
  /// "other" (or "yes" for the candidate itself), any other name is a new product that
  /// "Mark" creates. Empty text changes nothing.
  ReceiptReview answerName(String id, String raw) {
    final name = ProductNames.normalize(raw);
    if (name.isEmpty) return this;
    final product = _productNamed(name);
    if (product == null) return answer(id, ReviewAnswer.newName(name));
    final candidate = _baseRow(id)?.product;
    return answer(
      id,
      product.id == candidate?.id
          ? ReviewAnswer.yes
          : ReviewAnswer.other(product),
    );
  }

  /// "All yes": every open question is answered yes.
  ReceiptReview answerAllYes() {
    var review = this;
    for (final id in questionIds) {
      if (answerOf(id).isOpen) review = review.answer(id, ReviewAnswer.yes);
    }
    return review;
  }

  /// The products the picker of question [id] offers: planned first, then the rest, in
  /// catalog order; without products the partner marked (unless I marked them too) and
  /// products another row already stands for.
  List<Product> pickableFor(String id) {
    final taken = {
      for (final r in rows)
        if (r.id != id &&
            r.product != null &&
            answerOf(r.id).kind != AnswerKind.notOnList)
          r.product!.id,
    };
    final free = [
      for (final p in products)
        if (!taken.contains(p.id) &&
            (!partnerMarkIds.contains(p.id) || myMarkIds.contains(p.id)))
          p,
    ];
    return [
      for (final p in free)
        if (p.planned) p,
      for (final p in free)
        if (!p.planned) p,
    ];
  }

  /// What the answers teach, to be remembered after a successful write: "yes" and
  /// "other" teach the printed lines -> that product, a new name teaches them -> the
  /// product created under it (only when its row is ticked, so it is created), "not on
  /// the list" forgets them. An open question, an untouched row and a group untick teach
  /// and forget nothing.
  ReceiptLearning get learning {
    final learn = <String, String>{};
    final learnNames = <String, String>{};
    final forget = <String>[];
    for (final id in questionIds) {
      final answer = answerOf(id);
      final current = row(id);
      if (answer.isOpen || current == null || current.hidden) continue;
      final keys = [
        for (final raw in current.raws)
          if (printedKey(raw).isNotEmpty) printedKey(raw),
      ];
      if (answer.kind == AnswerKind.notOnList) {
        forget.addAll(keys);
      } else if (answer.kind == AnswerKind.newName) {
        if (!current.checked) continue;
        for (final key in keys) {
          learnNames[key] = current.name;
        }
      } else if (current.product != null) {
        for (final key in keys) {
          learn[key] = current.product!.id;
        }
      }
    }
    return ReceiptLearning(
      learn: learn,
      learnNames: learnNames,
      forget: [
        for (final k in forget)
          if (!learn.containsKey(k) && !learnNames.containsKey(k)) k,
      ],
    );
  }

  // ---- screen 2: the groups -------------------------------------------------------

  /// The shown rows of a group.
  List<ReviewRow> groupRows(ReviewGroup group) =>
      group == ReviewGroup.fromList ? found : fresh;

  /// How many rows the group shows (hidden rows are not counted).
  int groupTotal(ReviewGroup group) => groupRows(group).length;

  /// How many of them are ticked (rows I already marked count).
  int groupTicked(ReviewGroup group) =>
      groupRows(group).where((r) => r.checked).length;

  /// The group's checkbox: over the rows the user can change; a group of locked rows
  /// only is all ticked.
  GroupTick groupTick(ReviewGroup group) {
    final all = groupRows(group);
    final open = [
      for (final r in all)
        if (!r.locked) r,
    ];
    if (open.isEmpty) return all.isEmpty ? GroupTick.none : GroupTick.all;
    final ticked = open.where((r) => r.checked).length;
    if (ticked == 0) return GroupTick.none;
    return ticked == open.length ? GroupTick.all : GroupTick.some;
  }

  /// Ticks or unticks every changeable row of the group; locked and hidden rows stay.
  /// Answers are not touched.
  ReceiptReview setGroup(ReviewGroup group, bool checked) {
    final ids = {
      for (final r in groupRows(group))
        if (!r.locked) r.id,
    };
    return _copy([
      for (final r in _base)
        if (ids.contains(r.id)) r.copyWith(checked: checked) else r,
    ]);
  }

  /// A tap on the group's checkbox: all ticked -> untick all, otherwise tick all.
  ReceiptReview toggleGroup(ReviewGroup group) =>
      setGroup(group, groupTick(group) != GroupTick.all);

  /// What the trip keeps about this receipt; null when the receipt told nothing.
  Receipt? get receipt {
    final r = Receipt(
      store: store,
      date: date,
      total: total,
      discount: discount,
    );
    return r == const Receipt() ? null : r;
  }

  ReviewRow? row(String id) {
    for (final r in rows) {
      if (r.id == id) return r;
    }
    return null;
  }

  // ---- changes --------------------------------------------------------------------

  /// Check or uncheck a row; a locked or hidden row does not change. Ticking a
  /// question row is not an answer: nothing is learned from it.
  ReceiptReview toggle(String id) {
    final current = row(id);
    if (current == null || current.locked || current.hidden) return this;
    return _replace(id, (r) => r.copyWith(checked: !current.checked));
  }

  /// Check or uncheck every unlocked New row.
  ReceiptReview setAllNew(bool checked) =>
      setGroup(ReviewGroup.notFromList, checked);

  ReceiptReview setAmount(String id, Amount amount) =>
      _replace(id, (r) => r.copyWith(amount: amount));

  /// Renames a NEW row. Empty text changes nothing. A name equal to a catalog product
  /// turns the row into that product (it moves to Found, checked); a name equal to
  /// another new row merges the two.
  ReceiptReview rename(String id, String raw) {
    final current = row(id);
    if (current == null || !current.isNew) return this;
    // A question that became a new line keeps its name in the answer.
    if (questionIds.contains(id)) {
      final named = answerName(id, raw);
      // Renaming does not tick the row; only the name changes.
      return named.answerOf(id).kind == AnswerKind.newName
          ? named._replace(id, (r) => r.copyWith(checked: current.checked))
          : named;
    }
    final name = ProductNames.normalize(raw);
    if (name.isEmpty) return this;
    final product = _productNamed(name);
    if (product != null) return pick(id, product);
    final twin = rows
        .where(
          (r) =>
              r.id != id &&
              r.isNew &&
              !questionIds.contains(r.id) &&
              ProductNames.same(r.name, name),
        )
        .firstOrNull;
    final renamed = current.copyWith(name: name);
    if (twin == null) return _replace(id, (_) => renamed);
    return _merge(twin, renamed);
  }

  /// Points a row at another catalog product, or at no product ([product] null: "New
  /// product", the row returns to its proposed name). When another row already holds
  /// that product the two merge. On a question this is the answer "other" / "not on the
  /// list" and nothing merges.
  ReceiptReview pick(String id, Product? product) {
    final current = row(id);
    if (current == null) return this;
    if (questionIds.contains(id)) {
      return answer(
        id,
        product == null ? ReviewAnswer.notOnList : ReviewAnswer.other(product),
      );
    }
    if (product == null) {
      if (current.isNew) return this;
      final back = _stateFor(
        current.copyWith(
          clearProduct: true,
          name: current.proposed,
          doubtful: false,
        ),
        checked: false,
      );
      final twin = rows
          .where(
            (r) =>
                r.id != id &&
                r.isNew &&
                !questionIds.contains(r.id) &&
                ProductNames.same(r.name, back.name),
          )
          .firstOrNull;
      return twin == null ? _replace(id, (_) => back) : _merge(twin, back);
    }
    final moved = _stateFor(
      current.copyWith(product: product, name: product.name, doubtful: false),
      checked: true,
    );
    final twin = rows
        .where(
          (r) =>
              r.id != id &&
              r.product?.id == product.id &&
              !questionIds.contains(r.id),
        )
        .firstOrNull;
    return twin == null ? _replace(id, (_) => moved) : _merge(twin, moved);
  }

  // ---- internals ------------------------------------------------------------------

  Product? _productNamed(String name) {
    for (final p in products) {
      if (ProductNames.same(p.name, name)) return p;
    }
    return null;
  }

  ReviewRow? _baseRow(String id) {
    for (final r in _base) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// A question row with its answer applied: "other" stands for that product, a new
  /// name and "not on the list" make it a new line (the rejected guess is never shown
  /// for it again), an open question is doubtful, an answered one is not.
  ReviewRow _applied(ReviewRow b) {
    if (!questionIds.contains(b.id)) return b;
    final answer = answerOf(b.id);
    if (answer.kind == AnswerKind.newName ||
        answer.kind == AnswerKind.notOnList) {
      final guess = b.product!.name;
      final name =
          answer.name ??
          (ProductNames.same(b.proposed, guess) ? b.raws.first : b.proposed);
      return _stateFor(
        b.copyWith(clearProduct: true, name: name, doubtful: false),
        checked: b.checked,
      );
    }
    final product = answer.kind == AnswerKind.other
        ? answer.product!
        : b.product!;
    return _stateFor(
      b.copyWith(product: product, name: product.name, doubtful: answer.isOpen),
      checked: b.checked,
    );
  }

  ReceiptReview _copy(
    List<ReviewRow> base, {
    List<String>? questionIds,
    Map<String, ReviewAnswer>? answers,
  }) => ReceiptReview._(
    base: base,
    questionIds: questionIds ?? this.questionIds,
    answers: answers ?? this.answers,
    products: products,
    myMarkIds: myMarkIds,
    partnerMarkIds: partnerMarkIds,
    skipped: skipped,
    store: store,
    date: date,
    total: total,
    discount: discount,
    pricesMayBeWrong: pricesMayBeWrong,
  );

  ReceiptReview _replace(String id, ReviewRow Function(ReviewRow) change) =>
      _copy([for (final r in _base) r.id == id ? change(r) : r]);

  /// A row in its starting state: a confirmed match starts checked, a candidate and a
  /// line that is not on the list do not; marks decide the rest.
  ReviewRow _fresh(
    String id, {
    Product? product,
    required String name,
    required String proposed,
    required Amount amount,
    Money? price,
    Money? discount,
    required List<String> raws,
    bool doubtful = false,
    String? meaning,
    bool fromAlias = false,
  }) => _stateFor(
    ReviewRow(
      id: id,
      product: product,
      name: name,
      proposed: proposed,
      amount: amount,
      price: price,
      discount: discount,
      raws: raws,
      checked: product != null && !doubtful,
      doubtful: doubtful,
      meaning: meaning,
      fromAlias: fromAlias,
    ),
    checked: product != null && !doubtful,
  );

  /// Sets the mark flags and the checked state of a row that now stands for its
  /// product (or for a new one): mine = checked, the partner's = locked and unchecked.
  ReviewRow _stateFor(ReviewRow r, {required bool checked}) {
    final id = r.product?.id;
    final mine = id != null && myMarkIds.contains(id);
    final partner = id != null && partnerMarkIds.contains(id);
    return r.copyWith(
      alreadyMine: mine,
      partnerHas: partner,
      checked: mine ? true : (partner ? false : checked),
    );
  }

  /// Adds a row, merging it into a row of the same product (or the same new name).
  ReceiptReview _add(ReviewRow row) {
    final twin = _base
        .where(
          (r) => row.product != null
              ? r.product?.id == row.product!.id
              : r.isNew && ProductNames.same(r.name, row.name),
        )
        .firstOrNull;
    if (twin == null) return _copy([..._base, row]);
    return _merge(twin, row);
  }

  /// Merges [other] into [into] (which stays in the list in its place; [other] is
  /// removed, whether or not it is already in the list).
  ReceiptReview _merge(ReviewRow into, ReviewRow other) {
    final merged = _mergeRows(into, other);
    return _copy([
      for (final r in _base)
        if (r.id == other.id)
          ...const <ReviewRow>[]
        else if (r.id == into.id)
          merged
        else
          r,
    ]);
  }

  static ReviewRow _mergeRows(ReviewRow into, ReviewRow other) {
    final price = _sumPrice(into.price, other.price);
    final discount = _sumDiscount(into.discount, other.discount);
    return into.copyWith(
      amount: mergeAmounts(into.amount, other.amount),
      price: price,
      clearPrice: price == null,
      discount: discount,
      clearDiscount: discount == null,
      raws: [...into.raws, ...other.raws],
      checked: into.checked || other.checked,
      doubtful: into.doubtful && other.doubtful,
    );
  }

  /// Two lines of one product: the same size of one unit adds the counts (2 x 500 ml
  /// and 1 x 500 ml are 3 x 500 ml); two weighed lines (count 1, one measure) add the
  /// weights; anything else keeps the first size and adds the counts (assumption: a
  /// receipt rarely shows one product in two different sizes).
  static Amount mergeAmounts(Amount a, Amount b) {
    if (a.grams == b.grams && a.millilitres == b.millilitres) {
      return a.copyWith(count: a.count + b.count);
    }
    final weighed =
        a.count == 1 &&
        b.count == 1 &&
        ((a.grams != null &&
                b.grams != null &&
                a.millilitres == null &&
                b.millilitres == null) ||
            (a.millilitres != null &&
                b.millilitres != null &&
                a.grams == null &&
                b.grams == null));
    if (weighed) {
      return a.grams != null
          ? a.copyWith(grams: a.grams! + b.grams!)
          : a.copyWith(millilitres: a.millilitres! + b.millilitres!);
    }
    return a.copyWith(count: a.count + b.count);
  }

  /// An unknown price stays unknown: nothing is added as 0.
  static Money? _sumPrice(Money? a, Money? b) =>
      a == null || b == null ? null : a.copyWith(minor: a.minor + b.minor);

  /// No discount printed is no discount: only what is known is added.
  static Money? _sumDiscount(Money? a, Money? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.copyWith(minor: a.minor + b.minor);
  }
}
