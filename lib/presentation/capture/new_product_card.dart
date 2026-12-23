import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../core/utils/clip.dart';
import '../../domain/models/amount.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_rows.dart';
import '../view_models/capture/capture_context.dart';
import '../view_models/capture/new_product.dart';
import '../view_models/capture/voice_view_model.dart';
import 'amount_card.dart';
import 'capture_flow.dart';

enum _Way { camera, voice }

/// The "New product" card. [draft] brings back what was typed before the camera or
/// the microphone was opened from it.
Future<void> showNewProductCard(
  BuildContext context, {
  NewProductDraft draft = const NewProductDraft(),
}) async {
  // The card is gone when a reading starts, so the rest hangs on the navigator.
  final host = Navigator.of(context, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final left = await showKitDialog<(_Way, NewProductDraft)>(
    context,
    builder: (_) => _NewProductCard(draft),
  );
  if (left == null || !host.mounted) return;
  final (way, kept) = left;
  switch (way) {
    case _Way.camera:
      await openCameraCapture(host, draft: kept);
    case _Way.voice:
      await container.read(voiceViewModelProvider.notifier).start(draft: kept);
  }
}

class _NewProductCard extends ConsumerStatefulWidget {
  const _NewProductCard(this.draft);

  final NewProductDraft draft;

  @override
  ConsumerState<_NewProductCard> createState() => _NewProductCardState();
}

class _NewProductCardState extends ConsumerState<_NewProductCard> {
  late final _name = TextEditingController(text: widget.draft.name);
  late Amount _amount = widget.draft.amount;
  String? _error;
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_saving) return;
    _saving = true;
    final l10n = context.l10n;
    final error = await ref.read(addNewProductProvider)(_name.text, _amount);
    _saving = false;
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(
      () => _error = switch (error) {
        NewProductError.noName => l10n.enterName,
        NewProductError.taken => l10n.nameTaken,
        NewProductError.inPlan => l10n.alreadyInPlan,
        NewProductError.notSaved => l10n.couldntSave,
      },
    );
  }

  Future<void> _editAmount() async {
    FocusScope.of(context).unfocus();
    final amount = await showAmountCard(context, initial: _amount);
    if (amount != null && mounted) setState(() => _amount = amount);
  }

  void _leaveFor(_Way way) =>
      Navigator.of(context)
          .pop((way, NewProductDraft(name: _name.text, amount: _amount)));

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(KitRadius.input),
      borderSide: BorderSide(color: color),
    );
    final amount = amountLabel(l10n, _amount);
    return KitDialog(
      title: l10n.newProduct,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            maxLength: maxProductNameLength,
            style: kit.input,
            cursorColor: kit.ink,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: kit.raised,
              isDense: true,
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
          const SizedBox(height: 10),
          KitValueRow(
            title: l10n.amount,
            value: amount.isEmpty ? l10n.notSet : amount,
            empty: amount.isEmpty,
            stacked: MediaQuery.textScalerOf(context).scale(10) > 13,
            onTap: _editAmount,
          ),
          const SizedBox(height: 16),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 4,
            overflowSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KitTile(
                    label: l10n.camera,
                    raised: true,
                    onTap: () => _leaveFor(_Way.camera),
                    child: const KitIcon(KitIcons.camera, size: 21),
                  ),
                  const SizedBox(width: 6),
                  KitTile(
                    label: l10n.microphone,
                    raised: true,
                    onTap: () => _leaveFor(_Way.voice),
                    child: const KitIcon(KitIcons.microphone, size: 21),
                  ),
                ],
              ),
              Wrap(
                spacing: 4,
                children: [
                  KitButton(
                    label: l10n.cancel,
                    tight: true,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  KitButton(
                    label: l10n.add,
                    style: KitButtonStyle.raised,
                    tight: true,
                    onTap: _add,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
