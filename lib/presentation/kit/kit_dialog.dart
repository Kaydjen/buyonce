import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_still.dart';

/// Shows a centred dialog. Dialogs stack: one may open another and get its
/// result. A tap on the scrim and the system back close the top one.
Future<T?> showKitDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final scrim = context.kit.dialogScrim;
  final dismissLabel = MaterialLocalizations.of(context)
      .modalBarrierDismissLabel;
  return showGeneralDialog<T>(
    context: context,
    barrierColor: scrim,
    barrierDismissible: dismissible,
    barrierLabel: dismissLabel,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, _) {
      final media = MediaQuery.of(context);
      return AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        padding:
            media.padding +
            media.viewInsets.copyWith(top: 0) +
            const EdgeInsets.all(24),
        child: Center(child: Builder(builder: builder)),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final move = animation.drive(
        CurveTween(curve: const Cubic(0.22, 1, 0.36, 1)),
      );
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 180 / 220),
        ),
        child: AnimatedBuilder(
          animation: move,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, 8 * (1 - move.value)),
            child: Transform.scale(
              scale: 0.95 + 0.05 * move.value,
              child: child,
            ),
          ),
          child: child,
        ),
      );
    },
  );
}

/// The dialog shape: title, content, actions at the right. [sideAction] stands
/// apart at the left (a destructive one).
class KitDialog extends StatelessWidget {
  const KitDialog({
    super.key,
    this.title,
    this.content,
    this.actions = const [],
    this.sideAction,
    this.centerTitle = false,
  });

  final String? title;
  final Widget? content;
  final List<Widget> actions;
  final Widget? sideAction;
  final bool centerTitle;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final buttons = Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: actions,
    );
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 304),
        child: KitStillPlate(
          color: kit.panel,
          radius: KitRadius.dialog,
          shadow: kit.dialogShadow,
          child: Container(
            width: double.infinity,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KitRadius.dialog),
              border: Border.all(color: kit.cardBorder),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (title case final title?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
                        child: ExcludeSemantics(
                          child: Text(
                            title,
                            style: kit.dialogTitle,
                            textAlign: centerTitle ? TextAlign.center : null,
                          ),
                        ),
                      ),
                    if (content case final content?)
                      Flexible(
                        child: SingleChildScrollView(
                          child: DefaultTextStyle(
                            style: kit.body,
                            child: content,
                          ),
                        ),
                      ),
                    if (actions.isNotEmpty || sideAction != null) ...[
                      const SizedBox(height: 16),
                      if (sideAction case final side?)
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          runSpacing: 8,
                          children: [side, buttons],
                        )
                      else
                        buttons,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dialog with one text field. Returns the trimmed text, or null when left.
///
/// [check] runs on confirm; a message it returns is shown under the field and the
/// dialog stays. It may be asynchronous (a request to a server).
Future<String?> showKitTextDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String cancelLabel,
  String initial = '',
  String? hint,
  FutureOr<String?> Function(String value)? check,
  int? maxLength,
  bool obscure = false,
  TextInputType? keyboardType,
  TextCapitalization capitalization = TextCapitalization.sentences,
}) => showKitDialog<String>(
  context,
  builder: (_) => _KitTextDialog(
    title: title,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    initial: initial,
    hint: hint,
    check: check,
    maxLength: maxLength,
    obscure: obscure,
    keyboardType: keyboardType,
    capitalization: capitalization,
  ),
);

class _KitTextDialog extends StatefulWidget {
  const _KitTextDialog({
    required this.title,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.initial,
    required this.hint,
    required this.check,
    required this.maxLength,
    required this.obscure,
    required this.keyboardType,
    required this.capitalization,
  });

  final String title;
  final String confirmLabel;
  final String cancelLabel;
  final String initial;
  final String? hint;
  final FutureOr<String?> Function(String value)? check;
  final int? maxLength;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextCapitalization capitalization;

  @override
  State<_KitTextDialog> createState() => _KitTextDialogState();
}

class _KitTextDialogState extends State<_KitTextDialog> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy) return;
    _busy = true;
    final value = _text.text.trim();
    String? error;
    try {
      error = await widget.check?.call(value);
    } finally {
      _busy = false;
    }
    // Left while the check ran.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (error == null) {
      Navigator.of(context).pop(value);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(KitRadius.input),
      borderSide: BorderSide(color: color),
    );
    return KitDialog(
      title: widget.title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _text,
            autofocus: true,
            // No counter: typing simply stops at the limit.
            inputFormatters: [
              if (widget.maxLength case final max?)
                LengthLimitingTextInputFormatter(max),
            ],
            obscureText: widget.obscure,
            keyboardType: widget.keyboardType,
            textCapitalization: widget.capitalization,
            textInputAction: TextInputAction.done,
            style: kit.input,
            cursorColor: kit.ink,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _confirm(),
            decoration: InputDecoration(
              filled: true,
              fillColor: kit.raised,
              isDense: true,
              hintText: widget.hint,
              hintStyle: kit.input.copyWith(color: kit.muted),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              border: border(kit.cardBorder),
              enabledBorder: border(kit.cardBorder),
              focusedBorder: border(kit.focusBorder),
            ),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(error, style: kit.error),
              ),
            ),
        ],
      ),
      actions: [
        KitButton(
          label: widget.cancelLabel,
          onTap: () => Navigator.of(context).pop(),
        ),
        KitButton(
          label: widget.confirmLabel,
          style: KitButtonStyle.raised,
          onTap: _confirm,
        ),
      ],
    );
  }
}
