import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

class KitSegment<T> {
  const KitSegment({required this.value, required this.label, this.note});

  final T value;
  final String label;

  /// A small grey word after the label.
  final String? note;
}

/// One choice out of a few on a grey track, a white plate sliding to it. A quiet
/// last row with a pencil ([quietLabel]) may follow a vertical track.
class KitTrackSwitch<T> extends StatefulWidget {
  const KitTrackSwitch({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.axis = Axis.horizontal,
    this.quietLabel,
    this.onQuiet,
  });

  final List<KitSegment<T>> segments;

  /// The chosen value; null or unknown shows no plate.
  final T? selected;

  final ValueChanged<T>? onChanged;
  final Axis axis;
  final String? quietLabel;
  final VoidCallback? onQuiet;

  @override
  State<KitTrackSwitch<T>> createState() => _KitTrackSwitchState<T>();
}

class _KitTrackSwitchState<T> extends State<KitTrackSwitch<T>>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    // With the system animations off the plate would jump, which reads as a flicker.
    animationBehavior: AnimationBehavior.preserve,
    value: 1,
  );
  late final _eased = CurvedAnimation(
    parent: _move,
    curve: Curves.easeOutCubic,
  );

  /// Where the plate goes, in its own sizes from the first choice. A new choice in the
  /// middle of a move goes on from where the plate is.
  late Animation<Offset> _slide;

  int get _index =>
      widget.segments.indexWhere((s) => s.value == widget.selected);

  void _slideFrom(Offset? from) {
    final end = widget.axis == Axis.horizontal
        ? Offset(_index.toDouble(), 0)
        : Offset(0, _index.toDouble());
    _slide = Tween(begin: from ?? end, end: end).animate(_eased);
  }

  @override
  void initState() {
    super.initState();
    _slideFrom(null);
  }

  @override
  void didUpdateWidget(KitTrackSwitch<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final shown = old.segments.any((s) => s.value == old.selected);
      _slideFrom(shown ? _slide.value : null);
      _move.forward(from: 0);
    } else if (old.segments.length != widget.segments.length ||
        old.axis != widget.axis) {
      // The same choice may stand in another place now.
      _slideFrom(null);
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    _move.dispose();
    super.dispose();
  }

  /// Only the plate moves, as a picture: the labels switch at once, and nothing is
  /// built, laid out or drawn again on the way. Otherwise a phone drops frames.
  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final segments = widget.segments;
    final count = segments.length;
    final horizontal = widget.axis == Axis.horizontal;

    // Equal shares of the largest choice, so the plate fits every one of them.
    final choices = Flex(
      direction: widget.axis,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final segment in segments)
          Expanded(child: _choice(context, segment)),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: kit.track,
        borderRadius: BorderRadius.circular(KitRadius.track),
        border: Border.all(color: kit.borderSoft),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              if (_index >= 0)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: FractionallySizedBox(
                      alignment: Alignment.topLeft,
                      widthFactor: horizontal ? 1 / count : 1,
                      heightFactor: horizontal ? 1 : 1 / count,
                      child: SlideTransition(
                        position: _slide,
                        child: RepaintBoundary(child: _plate(kit, horizontal)),
                      ),
                    ),
                  ),
                ),
              RepaintBoundary(child: IntrinsicHeight(child: choices)),
            ],
          ),
          if (widget.quietLabel case final label?) ...[
            const SizedBox(height: 4),
            _quiet(context, label),
          ],
        ],
      ),
    );
  }

  Widget _plate(KitTokens kit, bool horizontal) => Padding(
    padding: const EdgeInsets.all(2),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: kit.raised,
        borderRadius: BorderRadius.circular(KitRadius.plate),
        boxShadow: horizontal ? kit.segmentShadow : kit.plateShadow,
      ),
      child: const SizedBox.expand(),
    ),
  );

  Widget _choice(BuildContext context, KitSegment<T> segment) {
    final kit = context.kit;
    final onChanged = widget.onChanged;
    final checked = segment.value == widget.selected;
    final style = switch (widget.axis) {
      Axis.horizontal => checked ? kit.segmentChecked : kit.segment,
      Axis.vertical => checked ? kit.fieldValue : kit.choice,
    };
    return KitPressable(
      onTap: onChanged == null ? null : () => onChanged(segment.value),
      selected: checked,
      scale: 1,
      builder: (context, pressed) => Container(
        constraints: BoxConstraints(
          minHeight: widget.axis == Axis.horizontal ? KitSize.target : 46,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        alignment: Alignment.center,
        child: Text.rich(
          TextSpan(
            text: segment.label,
            children: [
              if (segment.note case final note?) ...[
                const WidgetSpan(child: SizedBox(width: 8)),
                TextSpan(text: note, style: kit.note),
              ],
            ],
          ),
          style: style,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _quiet(BuildContext context, String label) {
    final kit = context.kit;
    return KitPressable(
      onTap: widget.onQuiet,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: kit.cardBorder)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(child: Text(label, style: kit.quietRow)),
            const SizedBox(width: 8),
            KitIcon(KitIcons.pencil, size: 17, color: kit.inkSoft),
          ],
        ),
      ),
    );
  }
}

/// The black on/off switch.
class KitToggle extends StatelessWidget {
  const KitToggle({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final change = onChanged;
    return Semantics(
      container: true,
      toggled: value,
      enabled: change != null,
      label: label,
      onTap: change == null ? null : () => change(!value),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: change == null ? null : () => change(!value),
        child: SizedBox(
          width: 46,
          height: KitSize.target,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 46,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: value ? kit.toggleOn : kit.toggleOff,
                borderRadius: BorderRadius.circular(KitRadius.pill),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: kit.knob,
                    shape: BoxShape.circle,
                    boxShadow: kit.thumbShadow,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
