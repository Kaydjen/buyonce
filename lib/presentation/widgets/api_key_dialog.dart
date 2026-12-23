import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../data/repositories/gemini_key_repository.dart';
import '../../domain/models/ai_provider.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_dialog.dart';
import '../view_models/settings/gemini_key_view_model.dart';

/// The paste dialog for the API key of [provider]; saved when closed with Save.
Future<void> showApiKeyDialog(
  BuildContext context,
  WidgetRef ref, {
  required AiProvider provider,
}) async {
  final l10n = context.l10n;
  await showKitTextDialog(
    context,
    title: l10n.apiKey,
    hint: l10n.apiKey,
    confirmLabel: l10n.save,
    cancelLabel: l10n.cancel,
    keyboardType: TextInputType.visiblePassword,
    capitalization: TextCapitalization.none,
    check: (text) async => switch (await ref
        .read(aiCredentialsProvider(provider).notifier)
        .saveKey(text)) {
      Ok() => null,
      Failure(error: GeminiKeyError.invalid) => l10n.invalidApiKey,
      Failure() => l10n.somethingWrong,
    },
  );
}
