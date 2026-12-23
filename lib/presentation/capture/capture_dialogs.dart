import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/ai_provider.dart';
import '../../domain/models/capture.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../screens/settings_screen.dart';
import '../view_models/settings/gemini_key_view_model.dart';
import '../widgets/api_key_dialog.dart';
import 'capture_parts.dart';

/// A centre dialog with one way on; true when the user took it.
Future<bool> showCaptureDialog(
  BuildContext context, {
  required String title,
  required String action,
}) async {
  final cancel = context.l10n.cancel;
  final taken = await showKitDialog<bool>(
    context,
    builder: (dialog) => KitDialog(
      title: title,
      actions: [
        KitButton(label: cancel, onTap: () => Navigator.of(dialog).pop()),
        KitButton(
          label: action,
          style: KitButtonStyle.raised,
          onTap: () => Navigator.of(dialog).pop(true),
        ),
      ],
    ),
  );
  return taken ?? false;
}

/// The dialog for a reading that gave nothing. True when it should be tried again:
/// the recording or the photo is still there.
Future<bool> showCaptureProblem(
  BuildContext context,
  WidgetRef ref,
  CaptureProblem problem, {
  required bool voice,
}) async {
  final l10n = context.l10n;
  final unreadable = voice
      ? l10n.couldntRecognizeVoice
      : l10n.couldntRecognizePhoto;

  Future<bool> askKey(AiProvider provider) async {
    await showApiKeyDialog(context, ref, provider: provider);
    if (!context.mounted) return false;
    final creds = await ref.read(aiCredentialsProvider(provider).future);
    return creds.isConfigured(provider);
  }

  switch (problem) {
    case CaptureNoKey(:final provider):
      // Cloudflare also needs an account id, which only Settings asks for.
      if (provider.requiresAccountId) return _toSettings(context, unreadable);
      return askKey(provider);
    case CaptureBadKey(:final provider):
      final change = await showCaptureDialog(
        context,
        title: l10n.apiKeyRejected(provider.displayName),
        action: l10n.changeKey,
      );
      return change && context.mounted && await askKey(provider);
    case CaptureLimited(:final retryIn):
      return _toSettings(
        context,
        retryIn == null
            ? l10n.limitTryLater
            : l10n.limitTryIn(waitLabel(l10n, retryIn)),
      );
    case CaptureOffline():
      return showCaptureDialog(
        context,
        title: l10n.noConnection,
        action: l10n.tryAgain,
      );
    case CaptureNothing():
    case CaptureFailed():
      return showCaptureDialog(
        context,
        title: unreadable,
        action: l10n.tryAgain,
      );
  }
}

Future<bool> _toSettings(BuildContext context, String title) async {
  final open = await showCaptureDialog(
    context,
    title: title,
    action: context.l10n.settings,
  );
  if (open && context.mounted) {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const SettingsScreen()));
  }
  return false;
}
