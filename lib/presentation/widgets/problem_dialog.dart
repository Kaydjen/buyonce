import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../../l10n/l10n.dart';
import 'accent_button.dart';
import 'card_dialog.dart';
import 'panel.dart';
import 'plain_button.dart';
import 'raised_icon.dart';

/// A centre dialog for one thing that went wrong (or one question) with one way on: a
/// round icon, a title, "Cancel" and the action with the accent dot. Resolves to true
/// when the action was pressed; Cancel, a tap outside and the system back give false.
/// There is no body text: the title says it.
Future<bool> showProblemDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String action,
}) async {
  final pressed = await showCardDialog<bool>(
    context,
    builder: (_) => ProblemDialog(icon: icon, title: title, action: action),
  );
  return pressed ?? false;
}

class ProblemDialog extends StatelessWidget {
  const ProblemDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String action;

  static const double _gap = 12;

  /// Side padding and the dot of [AccentButton]; side padding of [PlainButton].
  static const double _accentChrome = 2 * 28 + 9 + 10;
  static const double _plainChrome = 2 * 24;

  static double _labelWidth(BuildContext context, String label) {
    final t = context.tokens;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: t.controlStyle(Theme.of(context).textTheme.titleMedium!),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Dialog(
      backgroundColor: const Color(0x00000000),
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: t.gutter, vertical: 24),
      child: Panel(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: RaisedIcon(
                  key: const Key('problemIcon'),
                  label: title,
                  size: 52,
                  child: Icon(icon),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                key: const Key('problemTitle'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium!
                    .copyWith(color: t.text),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, box) {
                  final cancel = PlainButton(
                    label: context.l10n.cancel,
                    onPressed: () => Navigator.of(context).pop(false),
                  );
                  final go = AccentButton(
                    buttonKey: const Key('problemAction'),
                    label: action,
                    onPressed: () => Navigator.of(context).pop(true),
                  );
                  // Side by side when both labels fit at full size, else stacked
                  // (the action on top): a long label is never shrunk.
                  final half = (box.maxWidth - _gap) / 2;
                  final fits =
                      _labelWidth(context, action) + _accentChrome <= half &&
                      _labelWidth(context, context.l10n.cancel) +
                              _plainChrome <=
                          half;
                  if (fits) {
                    return Row(
                      children: [
                        Expanded(child: cancel),
                        const SizedBox(width: _gap),
                        Expanded(child: go),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      go,
                      const SizedBox(height: _gap),
                      cancel,
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
