import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../data/repositories/gemini_key_repository.dart';
import '../../domain/models/ai_provider.dart';
import '../../l10n/l10n.dart';
import '../view_models/settings/gemini_key_view_model.dart';
import '../view_models/settings/settings_view_model.dart';
import 'card_dialog.dart';
import 'group_dialogs.dart';

/// The paste dialog for an AI provider's API key; saved when closed with Save.
Future<void> showApiKeyDialog(
  BuildContext context,
  WidgetRef ref, {
  AiProvider? provider,
}) {
  final l10n = context.l10n;
  final target = provider ?? ref.read(settingsProvider).aiProvider;
  return showCardDialog<void>(
    context,
    builder: (_) => PromptDialog(
      title: l10n.apiKey,
      hint: l10n.apiKey,
      confirm: l10n.save,
      plain: true,
      onSubmit: (text) async => switch (await ref
          .read(aiCredentialsProvider(target).notifier)
          .saveKey(text)) {
        Ok() => null,
        Failure(error: GeminiKeyError.invalid) => l10n.invalidApiKey,
        Failure() => l10n.somethingWrong,
      },
    ),
  );
}

/// The paste dialog for Cloudflare Account ID; saved when closed with Save.
Future<void> showAccountIdDialog(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  return showCardDialog<void>(
    context,
    builder: (_) => PromptDialog(
      title: l10n.accountId,
      hint: l10n.accountId,
      confirm: l10n.save,
      plain: true,
      onSubmit: (text) async => switch (await ref
          .read(aiCredentialsProvider(AiProvider.cloudflare).notifier)
          .saveAccountId(text)) {
        Ok() => null,
        Failure(error: GeminiKeyError.invalid) => l10n.invalidAccountId,
        Failure() => l10n.somethingWrong,
      },
    ),
  );
}

/// Prompts for any missing credential required by the active [AiProvider] and
/// returns whether the provider is ready to call.
Future<bool> ensureAiCredentials(BuildContext context, WidgetRef ref) async {
  final provider = ref.read(settingsProvider).aiProvider;
  var creds = await ref.read(aiCredentialsProvider(provider).future);
  if (creds.apiKey == null || creds.apiKey!.isEmpty) {
    if (!context.mounted) return false;
    await showApiKeyDialog(context, ref, provider: provider);
    if (!context.mounted) return false;
    creds = await ref.read(aiCredentialsProvider(provider).future);
    if (creds.apiKey == null || creds.apiKey!.isEmpty) return false;
  }
  if (provider.requiresAccountId &&
      (creds.accountId == null || creds.accountId!.isEmpty)) {
    if (!context.mounted) return false;
    await showAccountIdDialog(context, ref);
    if (!context.mounted) return false;
    creds = await ref.read(aiCredentialsProvider(provider).future);
  }
  return creds.isConfigured(provider);
}
