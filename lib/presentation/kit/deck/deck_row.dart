import 'package:flutter/material.dart';

import '../../../core/theme/kit_tokens.dart';
import '../kit_icons.dart';

/// How the deck wants a row or heading drawn where it stands.
class DeckRowScope extends InheritedWidget {
  const DeckRowScope({
    super.key,
    required this.grouped,
    required this.farSide,
    required super.child,
  });

  /// Inside a white block on the grey bed.
  final bool grouped;

  /// On the right card, whose turn shrinks the text and grows the right edge.
  final bool farSide;

  double get padding => grouped ? 14 : 22;

  /// Evens out the sizes the right card loses to perspective.
  double get textFactor => farSide ? 18.05 / 17 : 1;

  static DeckRowScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeckRowScope>();

  @override
  bool updateShouldNotify(DeckRowScope old) =>
      old.grouped != grouped || old.farSide != farSide;
}

/// The standard row of a deck list.
class KitDeckRow extends StatelessWidget {
  const KitDeckRow({
    super.key,
    required this.title,
    this.amount,
    this.onAmountTap,
    this.hasPhoto = false,
    this.photoLabel,
    this.onPhotoTap,
    this.checked = false,
    this.checkedLabel,
    this.locked = false,
  });

  final String title;
  final String? amount;
  final VoidCallback? onAmountTap;
  final bool hasPhoto;
  final String? photoLabel;
  final VoidCallback? onPhotoTap;

  /// Greyed with a check mark.
  final bool checked;
  final String? checkedLabel;

  /// Greyed with a faint check: waiting on something, not to be touched.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final scope = DeckRowScope.maybeOf(context);
    final factor = scope?.textFactor ?? 1;
    final padding = scope?.padding ?? 22.0;
    var style = kit.rowTitleScaled(factor);
    if (locked) {
      style = style.copyWith(color: kit.lockedText);
    } else if (checked) {
      style = style.copyWith(color: kit.boughtText);
    }
    final side = scope?.farSide ?? false ? 18.4 : 20.0;
    final marked = checked || locked;

    return Container(
      color: marked ? kit.soft : null,
      constraints: const BoxConstraints(minHeight: KitSize.row),
      padding: EdgeInsets.symmetric(horizontal: padding, vertical: 15),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(child: Text(title, style: style)),
            if (amount case final amount?)
              _tappable(
                onAmountTap,
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  // A long amount in a large font wraps: the name keeps its half.
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                    child: Text(
                      amount,
                      style: kit.amount,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ),
              ),
            if (hasPhoto)
              _tappable(
                onPhotoTap,
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: KitIcon(
                    KitIcons.camera,
                    size: 18,
                    color: kit.muted,
                    semanticLabel: photoLabel,
                  ),
                ),
              ),
            // The mark keeps its width only while there is one.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 140),
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: marked
                  ? Padding(
                      key: ValueKey(locked),
                      padding: const EdgeInsets.only(left: 12),
                      child: Semantics(
                        label: checkedLabel,
                        child: KitIcon(
                          KitIcons.check,
                          size: side,
                          color: kit.ink.withValues(alpha: locked ? 0.3 : 0.72),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  /// A small mark gets a larger target that reaches into the row's padding.
  Widget _tappable(VoidCallback? onTap, Widget child) => onTap == null
      ? child
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              heightFactor: 1,
              child: child,
            ),
          ),
        );
}

/// The heading over a group of rows: a strong [name] followed by the [title],
/// a greyer [body] under them or alone, and a quiet action on the right.
class KitGroupHeading extends StatelessWidget {
  const KitGroupHeading({
    super.key,
    this.name,
    this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.first = false,
  });

  final String? name;
  final String? title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// The top heading of a list stands closer to the title.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(24, first ? 16 : 24, 24, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (name != null || title != null)
            Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  style: kit.heading,
                  children: [
                    if (name != null)
                      TextSpan(text: name, style: kit.headingName),
                    if (name != null && title != null)
                      const TextSpan(text: ' '),
                    if (title != null) TextSpan(text: title),
                  ],
                ),
              ),
            ),
          if (body case final body?) Text(body, style: kit.headingBody),
        ],
      ),
    );
    final action = actionLabel;
    if (action == null) return heading;
    return Stack(
      children: [
        Padding(padding: const EdgeInsets.only(right: 56), child: heading),
        Positioned(
          top: 0,
          right: 6,
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: KitSize.target,
                  minWidth: KitSize.target,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                child: Text(action, style: kit.headingAction),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The marks right of a card title: an automatic timer and "no connection".
class KitCardSigns extends StatelessWidget {
  const KitCardSigns({
    super.key,
    this.timer,
    this.timerLabel,
    this.offline = false,
    this.offlineLabel,
  });

  final String? timer;
  final String? timerLabel;
  final bool offline;
  final String? offlineLabel;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final dim = kit.rowText.withValues(alpha: 0.5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (timer case final timer?)
          MergeSemantics(
            child: Semantics(
              label: timerLabel,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KitIcon(KitIcons.clock, size: 18, color: dim),
                  const SizedBox(width: 5),
                  Text(timer, style: kit.sign, maxLines: 1),
                ],
              ),
            ),
          ),
        if (offline) ...[
          if (timer != null) const SizedBox(width: 9),
          KitIcon(
            KitIcons.offline,
            size: 18,
            color: dim,
            semanticLabel: offlineLabel,
          ),
        ],
      ],
    );
  }
}
