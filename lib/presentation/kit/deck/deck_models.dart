import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The two cards of the deck.
enum DeckSide {
  left,
  right;

  DeckSide get other => this == left ? right : left;
}

/// Something in a card's list, known by an [id] that is unique in its card.
@immutable
sealed class DeckEntry {
  const DeckEntry({required this.id, required this.builder});

  final String id;
  final WidgetBuilder builder;
}

/// A row the deck's gestures act on.
class DeckRow extends DeckEntry {
  const DeckRow({
    required super.id,
    required super.builder,
    this.group,
    this.canSwipe = true,
    this.canTap = true,
    this.canLift = true,
  });

  /// Rows are reordered only among neighbours of the same group.
  final Object? group;

  /// A drag in the dead zone moves the row to the other card.
  final bool canSwipe;
  final bool canTap;

  /// Holding the row lifts it: reorder, or the menu.
  final bool canLift;
}

/// A heading between rows; not a target of any gesture.
class DeckHeading extends DeckEntry {
  const DeckHeading({required super.id, required super.builder});
}

/// What one card shows.
@immutable
class DeckCardData {
  const DeckCardData({
    required this.title,
    required this.entries,
    this.signs,
    this.action,
    this.empty,
    this.grouped = false,
  });

  final String title;
  final List<DeckEntry> entries;

  /// Small state marks right of the title.
  final Widget? signs;

  /// A button at the far right of the header, shown while the card is in front.
  final Widget? action;

  /// Shown in place of an empty list.
  final Widget? empty;

  /// Rows stand in white blocks on a grey bed, headings between them.
  final bool grouped;
}

/// Spoken names of what the gestures do, for screen readers.
@immutable
class DeckActionLabels {
  const DeckActionLabels({
    required this.moveToRight,
    required this.moveToLeft,
    required this.moveUp,
    required this.moveDown,
    required this.menu,
    required this.showLeft,
    required this.showRight,
  });

  /// Moves a row of the left card to the right one.
  final String moveToRight;

  /// Moves a row of the right card to the left one.
  final String moveToLeft;
  final String moveUp;
  final String moveDown;
  final String menu;

  /// Bring the left card to the front.
  final String showLeft;
  final String showRight;
}

/// Where a row's menu belongs, in global coordinates.
@immutable
class RowMenuAnchor {
  const RowMenuAnchor({required this.x, required this.rowTop});

  /// The finger.
  final double x;

  /// The highest point of the row's top edge near the finger.
  final double rowTop;
}

/// Moves the deck from outside and tells what the fingers are doing.
///
/// It notifies when the front card changes and when a list is touched or let go,
/// so a list change held back because of [isTouched] can be applied then.
class DeckController extends ChangeNotifier {
  DeckController({DeckSide initialSide = DeckSide.left})
    : _side = initialSide,
      _progress = ValueNotifier(initialSide == DeckSide.left ? 0 : 1);

  DeckSide _side;
  final ValueNotifier<double> _progress;
  final _touches = <DeckSide, int>{};
  void Function(DeckSide side)? _mover;

  /// The card in front, or the one the deck is moving to.
  DeckSide get side => _side;

  /// 0 with the left card in front, 1 with the right one.
  ValueListenable<double> get progress => _progress;

  /// Whether a finger is on the list of [side].
  bool isTouched(DeckSide side) => (_touches[side] ?? 0) > 0;

  void animateTo(DeckSide side) {
    final mover = _mover;
    if (mover == null) {
      _progress.value = side == DeckSide.left ? 0 : 1;
      sideChosen(side);
    } else {
      mover(side);
    }
  }

  /// For the deck: connects and disconnects it.
  void attach(void Function(DeckSide side)? mover) => _mover = mover;

  void moved(double progress) => _progress.value = progress;

  bool sideChosen(DeckSide side) {
    if (_side == side) return false;
    _side = side;
    notifyListeners();
    return true;
  }

  void touch(DeckSide side, bool down) {
    final count = (_touches[side] ?? 0) + (down ? 1 : -1);
    _touches[side] = count < 0 ? 0 : count;
    if (count == (down ? 1 : 0)) notifyListeners();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }
}
