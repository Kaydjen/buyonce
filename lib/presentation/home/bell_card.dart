import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/product_say.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_switches.dart';

/// The longest own phrase the group can be told.
const maxOwnPhrase = 120;

typedef BellChoice = ({SayKind kind, String? text});

/// The card of the bell: one choice for all of [names]; [SayKind.told] is "don't tell".
/// Null when left (a tap beside the card or the system back): the bell stays.
Future<BellChoice?> showBellCard(
  BuildContext context, {
  required List<String> names,
}) =>
    showKitDialog<BellChoice>(context, builder: (_) => _BellCard(names: names));

class _BellCard extends StatefulWidget {
  const _BellCard({required this.names});

  final List<String> names;

  @override
  State<_BellCard> createState() => _BellCardState();
}

class _BellCardState extends State<_BellCard> {
  var _kind = SayKind.ask;
  String? _own;

  Future<void> _enterOwn() async {
    final l10n = context.l10n;
    final text = await showKitTextDialog(
      context,
      title: l10n.message,
      confirmLabel: l10n.dialogDone,
      cancelLabel: l10n.cancel,
      initial: _own ?? '',
      maxLength: maxOwnPhrase,
      check: (value) => value.isEmpty ? l10n.enterMessage : null,
    );
    if (text == null || !mounted) return;
    setState(() {
      _own = text;
      _kind = SayKind.text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return KitDialog(
      title: l10n.tellTheGroup,
      centerTitle: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Names(
            text: l10n.tellProducts(
              widget.names.length,
              widget.names.join(', '),
            ),
          ),
          KitTrackSwitch<SayKind>(
            axis: Axis.vertical,
            segments: [
              KitSegment(value: SayKind.ask, label: l10n.sayPleaseBuy),
              KitSegment(value: SayKind.buy, label: l10n.sayIWillBuy),
              KitSegment(value: SayKind.sale, label: l10n.sayBuyOnSale),
              if (_own case final own?)
                KitSegment(value: SayKind.text, label: own),
            ],
            selected: _kind,
            onChanged: (kind) => setState(() => _kind = kind),
            quietLabel: l10n.enterMyOwn,
            onQuiet: _enterOwn,
          ),
        ],
      ),
      sideAction: KitButton(
        key: const Key('bellQuiet'),
        label: l10n.dontTell,
        onTap: () =>
            Navigator.of(context)
                .pop<BellChoice>((kind: SayKind.told, text: null)),
      ),
      actions: [
        KitButton(
          label: l10n.tellSend,
          style: KitButtonStyle.raised,
          onTap: () => Navigator.of(context).pop<BellChoice>((
            kind: _kind,
            text: _kind == SayKind.text ? _own : null,
          )),
        ),
      ],
    );
  }
}

/// One quiet line whatever the number of products; a tap unfolds all the names.
/// The arrow shows only when the line is cut.
class _Names extends StatefulWidget {
  const _Names({required this.text});

  final String text;

  @override
  State<_Names> createState() => _NamesState();
}

class _NamesState extends State<_Names> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final style = context.kit.amount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            text: TextSpan(text: widget.text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout(maxWidth: box.maxWidth - 12);
          final cut = painter.didExceedMaxLines;
          painter.dispose();
          final line = Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: _open
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 96),
                  child: SingleChildScrollView(
                    child: Text(
                      widget.text,
                      style: style,
                      textAlign: TextAlign.center,
                      maxLines: _open ? null : 1,
                      overflow: _open ? null : TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              if (cut)
                Padding(
                  padding: EdgeInsets.only(left: 5, top: _open ? 3 : 0),
                  child: RotatedBox(
                    quarterTurns: _open ? 3 : 1,
                    child: KitIcon(
                      KitIcons.chevron,
                      size: 13,
                      color: style.color,
                    ),
                  ),
                ),
            ],
          );
          return Semantics(
            button: cut,
            expanded: cut ? _open : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: cut ? () => setState(() => _open = !_open) : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
                child: line,
              ),
            ),
          );
        },
      ),
    );
  }
}
