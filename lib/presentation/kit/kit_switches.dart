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
class KitTrackSwitch<T> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final kit = context.kit;
    final count = segments.length;
    final index = segments.indexWhere((s) => s.value == selected);
    final horizontal = axis == Axis.horizontal;
    final at = count < 2 ? 0.0 : -1 + 2 * index / (count - 1);

    // Equal shares of the largest choice, so the plate fits every one of them.
    final choices = Flex(
      direction: axis,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final segment in segments)
          Expanded(child: _choice(context, segment, segment.value == selected)),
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
              if (index >= 0)
                Positioned.fill(
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    alignment: horizontal ? Alignment(at, 0) : Alignment(0, at),
                    child: FractionallySizedBox(
                      widthFactor: horizontal ? 1 / count : 1,
                      heightFactor: horizontal ? 1 : 1 / count,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: kit.raised,
                            borderRadius: BorderRadius.circular(
                              KitRadius.plate,
                            ),
                            boxShadow: horizontal
                                ? kit.segmentShadow
                                : kit.plateShadow,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              IntrinsicHeight(child: choices),
            ],
          ),
          if (quietLabel case final label?) ...[
            const SizedBox(height: 4),
            _quiet(context, label),
          ],
        ],
      ),
    );
  }

  Widget _choice(BuildContext context, KitSegment<T> segment, bool checked) {
    final kit = context.kit;
    final style = switch (axis) {
      Axis.horizontal => checked ? kit.segmentChecked : kit.segment,
      Axis.vertical => checked ? kit.fieldValue : kit.choice,
    };
    return KitPressable(
      onTap: onChanged == null ? null : () => onChanged!(segment.value),
      selected: checked,
      scale: 1,
      builder: (context, pressed) => Container(
        constraints: BoxConstraints(
          minHeight: axis == Axis.horizontal ? KitSize.target : 46,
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
      onTap: onQuiet,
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
