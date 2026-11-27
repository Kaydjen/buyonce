import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/gemini_outcome.dart';
import '../../domain/models/gemini_task.dart';
import '../../l10n/l10n.dart';
import '../view_models/receipt/receipt_scan_view_model.dart';
import '../view_models/settings/gemini_key_view_model.dart';
import '../widgets/api_key_dialog.dart';
import '../widgets/problem_dialog.dart';
import 'models_screen.dart';
import 'receipt_scan_format.dart';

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
/// "Try again" reads them again. The limit dialogs lead to the models screen (the
/// camera stays under it with its photos), a rejected key to the key dialog.
Future<void> showReceiptProblem(
  BuildContext context,
  WidgetRef ref,
  GeminiOutcome problem,
) async {
  final l10n = context.l10n;
  Future<void> retry() async {
    if (context.mounted) await readReceiptAgain(context, ref);
  }

  Future<void> keyThenRetry() async {
    await showApiKeyDialog(context, ref);
    if (context.mounted && await ref.read(geminiKeyProvider.future) != null) {
      await retry();
    }
  }

  if (problem is GeminiNoKey) return keyThenRetry();

  final (
    IconData icon,
    String title,
    String action,
    Future<void> Function() go,
  ) = switch (problem) {
    GeminiLimited() || GeminiAllLimited() => (
      Icons.hourglass_empty,
      l10n.readingLimitReached,
      l10n.addModels,
      () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => const ModelsScreen(task: GeminiTask.receipts),
          ),
        );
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
      l10n.apiKeyRejected,
      l10n.changeKey,
      keyThenRetry,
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
