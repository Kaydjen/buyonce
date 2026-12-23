import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/amount.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_switches.dart';

/// The next size up or down: steps of 50 below 1000 (a 150 g cheese, a 450 ml yoghurt),
/// 100 up to 5000, then 500. 0 means not set.
int stepSize(int value, {required bool up}) {
  final step = up
      ? (value < 1000 ? 50 : (value < 5000 ? 100 : 500))
      : (value <= 1000 ? 50 : (value <= 5000 ? 100 : 500));
  return (up ? value + step : value - step).clamp(0, Amount.maxGrams);
}

/// The "Amount" card. Null when it was left without "Done".
Future<Amount?> showAmountCard(
  BuildContext context, {
  required Amount initial,
}) => showKitDialog<Amount>(context, builder: (_) => _AmountCard(initial));

String _size(AppLocalizations l10n, int value, {required bool litres}) {
  final number = NumberFormat.decimalPattern(l10n.localeName)
    ..maximumFractionDigits = 3;
  if (value < 1000) {
    return '${number.format(value)} ${litres ? l10n.unitMl : l10n.unitG}';
  }
  return '${number.format(value / 1000)} ${litres ? l10n.unitL : l10n.unitKg}';
}

/// An amount as a row shows it: "2 pcs", "500 g", "2 × 1.5 kg"; empty when nothing
/// is set.
String amountLabel(AppLocalizations l10n, Amount amount) {
  final size = [
    if (amount.grams case final g?) _size(l10n, g, litres: false),
    if (amount.millilitres case final ml?) _size(l10n, ml, litres: true),
  ].join(' ');
  if (amount.count > 1 && size.isNotEmpty) return '${amount.count} × $size';
  if (amount.count > 1) return l10n.piecesShort(amount.count);
  return size;
}

enum _Field { count, size }

class _AmountCard extends StatefulWidget {
  const _AmountCard(this.initial);

  final Amount initial;

  @override
  State<_AmountCard> createState() => _AmountCardState();
}

class _AmountCardState extends State<_AmountCard> {
  late int _count = widget.initial.count;

  /// In g or ml; 0 is not set.
  late int _value = widget.initial.grams ?? widget.initial.millilitres ?? 0;
  late bool _litres =
      widget.initial.millilitres != null && widget.initial.grams == null;

  /// The value being typed, if any.
  _Field? _typing;
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _typing != null) setState(_takeTyped);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  Amount get _amount => Amount.none.copyWith(
    count: _count,
    grams: _litres ? null : _value,
    millilitres: _litres ? _value : null,
  );

  /// An empty size clears it; an empty count keeps the one before.
  void _takeTyped() {
    final typed = int.tryParse(_text.text);
    switch (_typing) {
      case _Field.count:
        if (typed != null) _count = typed.clamp(1, Amount.maxCount);
      case _Field.size:
        _value = (typed ?? 0).clamp(0, Amount.maxGrams);
      case null:
        break;
    }
    _typing = null;
  }

  void _type(_Field field) {
    setState(() {
      _takeTyped();
      _typing = field;
      final value = field == _Field.count ? _count : _value;
      final shown = value == 0 ? '' : '$value';
      _text.value = TextEditingValue(
        text: shown,
        selection: TextSelection(baseOffset: 0, extentOffset: shown.length),
      );
    });
    _focus.requestFocus();
  }

  void _change(void Function() change) => setState(() {
    _takeTyped();
    change();
  });

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    return KitDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.howMany, textAlign: TextAlign.center, style: kit.note),
          _stepper(
            field: _Field.count,
            name: 'count',
            value: _count == 1 ? l10n.onePiece : l10n.piecesShort(_count),
            empty: false,
            less: () => _count = (_count - 1).clamp(1, Amount.maxCount),
            more: () => _count = (_count + 1).clamp(1, Amount.maxCount),
          ),
          const SizedBox(height: 14),
          _caption(context),
          _stepper(
            field: _Field.size,
            name: 'size',
            value: _value == 0
                ? l10n.notSet
                : _size(l10n, _value, litres: _litres),
            empty: _value == 0,
            less: () => _value = stepSize(_value, up: false),
            more: () => _value = stepSize(_value, up: true),
          ),
          const SizedBox(height: 10),
          // Two words side by side: larger text would break them apart.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: KitTrackSwitch<bool>(
              segments: [
                KitSegment(value: false, label: l10n.weight),
                KitSegment(value: true, label: l10n.volume),
              ],
              selected: _litres,
              onChanged: (litres) => _change(() => _litres = litres),
            ),
          ),
        ],
      ),
      sideAction: KitButton(
        label: l10n.reset,
        style: KitButtonStyle.quiet,
        onTap: () {
          setState(() {
            _typing = null;
            _count = 1;
            _value = 0;
          });
          _focus.unfocus();
        },
      ),
      actions: [
        KitButton(
          label: l10n.dialogDone,
          style: KitButtonStyle.raised,
          onTap: () {
            _takeTyped();
            Navigator.of(context).pop(_amount);
          },
        ),
      ],
    );
  }

  /// "Weight", or "Weight of one item" from two on. The first word keeps the width
  /// of the longer one, so that switching it does not move the rest.
  Widget _caption(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    final word = AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: Text(
        _litres ? l10n.volume : l10n.weight,
        key: ValueKey(_litres),
        style: kit.note,
      ),
    );
    if (_count == 1) return Center(child: word);
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        Stack(
          alignment: Alignment.centerRight,
          children: [
            for (final other in [l10n.weight, l10n.volume])
              Visibility.maintain(
                visible: false,
                child: Text(other, style: kit.note),
              ),
            word,
          ],
        ),
        Text(' ${l10n.ofOneItem}', style: kit.note),
      ],
    );
  }

  Widget _stepper({
    required _Field field,
    required String name,
    required String value,
    required bool empty,
    required VoidCallback less,
    required VoidCallback more,
  }) {
    final kit = context.kit;
    final style = empty
        ? kit.cardTitle.copyWith(color: kit.muted)
        : kit.cardTitle;
    return Row(
      children: [
        _StepButton(
          key: Key('${name}Less'),
          icon: KitIcons.minus,
          label: context.l10n.amountLess,
          onStep: () => _change(less),
        ),
        Expanded(
          child: _typing == field
              ? TextField(
                  key: Key('${name}Field'),
                  controller: _text,
                  focusNode: _focus,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(
                      field == _Field.count ? 2 : 5,
                    ),
                  ],
                  onSubmitted: (_) => _focus.unfocus(),
                  style: kit.cardTitle,
                  cursorColor: kit.ink,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                  ),
                )
              : KitPressable(
                  onTap: () => _type(field),
                  builder: (context, pressed) => Container(
                    key: Key('${name}Value'),
                    constraints: const BoxConstraints(minHeight: KitSize.fab),
                    alignment: Alignment.center,
                    child: Text(
                      value,
                      textAlign: TextAlign.center,
                      style: style,
                    ),
                  ),
                ),
        ),
        _StepButton(
          key: Key('${name}More'),
          icon: KitIcons.plus,
          label: context.l10n.amountMore,
          onStep: () => _change(more),
        ),
      ],
    );
  }
}

/// A tap steps once, holding it repeats.
class _StepButton extends StatefulWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onStep,
  });

  final KitIcons icon;
  final String label;
  final VoidCallback onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  Timer? _repeat;

  void _start() {
    widget.onStep();
    _repeat?.cancel();
    _repeat = Timer(const Duration(milliseconds: 400), () {
      _repeat = Timer.periodic(
        const Duration(milliseconds: 90),
        (_) => widget.onStep(),
      );
    });
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onStep,
      child: Listener(
        onPointerDown: (_) => _start(),
        onPointerUp: (_) => _stop(),
        onPointerCancel: (_) => _stop(),
        child: Container(
          width: KitSize.tile,
          height: KitSize.tile,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: kit.soft,
            borderRadius: BorderRadius.circular(KitRadius.tile),
            border: Border.all(color: kit.borderSoft),
          ),
          child: KitIcon(widget.icon, size: 20, color: kit.ink),
        ),
      ),
    );
  }
}
