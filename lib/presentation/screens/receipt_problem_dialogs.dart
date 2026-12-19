import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/gemini_outcome.dart';
import '../../l10n/l10n.dart';
import '../view_models/receipt/receipt_scan_view_model.dart';
import '../view_models/settings/gemini_key_view_model.dart';
import '../view_models/settings/settings_view_model.dart';
import '../widgets/api_key_dialog.dart';
import '../widgets/problem_dialog.dart';
import 'receipt_scan_format.dart';
import 'settings_screen.dart';

/// Reads the photos of the scan again; the camera route stays the one that is open.
Future<void> readReceiptAgain(BuildContext context, WidgetRef ref) {
  if (ref.read(receiptScanProvider).photos == 0) return Future.value();
  return ref
      .read(receiptScanProvider.notifier)
      .read(
        language: receiptLanguage(context),
        fallbackCurrency: receiptFallbackCurrency(context),
      );
}

/// The centre dialog for a reading that gave nothing; the photos are still there, so
/// "Try again" reads them again. The limit dialogs lead to Settings (the camera stays
/// under it with its photos), a rejected key to the key dialog.
Future<void> showReceiptProblem(
  BuildContext context,
  WidgetRef ref,
  GeminiOutcome problem,
) async {
  final l10n = context.l10n;
  final provider = ref.read(settingsProvider).aiProvider;
  Future<void> retry() async {
    if (context.mounted) await readReceiptAgain(context, ref);
  }

  if (problem is GeminiNoKey) {
    if (await ensureAiCredentials(context, ref) && context.mounted) {
      await retry();
    }
    return;
  }

  Future<void> changeKeyThenRetry() async {
    await showApiKeyDialog(context, ref, provider: provider);
    if (!context.mounted) return;
    final creds = await ref.read(aiCredentialsProvider(provider).future);
    if (context.mounted && creds.isConfigured(provider)) {
      await retry();
    }
  }

  final (
    IconData icon,
    String title,
    String action,
    Future<void> Function() go,
  ) = switch (problem) {
    GeminiLimited() || GeminiAllLimited() => (
      Icons.hourglass_empty,
      l10n.readingLimitReached,
      l10n.settings,
      () async {
        await Navigator.of(
          context,
        ).push<void>(MaterialPageRoute(builder: (_) => const SettingsScreen()));
      },
    ),
    GeminiOffline() => (
      Icons.wifi_off,
      l10n.noConnection,
      l10n.tryAgain,
      retry,
    ),
    GeminiBadKey() => (
      Icons.key,
      l10n.apiKeyRejected(provider.displayName),
      l10n.changeKey,
      changeKeyThenRetry,
    ),
    _ => (
      Icons.warning_amber_outlined,
      l10n.couldntReadReceipt,
      l10n.tryAgain,
      retry,
    ),
  };
  final pressed = await showProblemDialog(
    context,
    icon: icon,
    title: title,
    action: action,
  );
  if (pressed && context.mounted) await go();
}
