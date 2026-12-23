import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/models/account.dart';
import '../../l10n/l10n.dart';
import '../view_models/account/account_view_model.dart';
import 'toast.dart';

/// Starts the Google sign-in. A cancel is silent, any other failure says so with Retry.
/// True when the user is signed in.
Future<bool> signInWithFeedback(
  BuildContext context,
  WidgetRef ref, {
  Future<void> Function()? retry,
}) async {
  final result = await ref.read(accountViewModelProvider.notifier).signIn();
  if (result is Ok<void>) return true;
  if (context.mounted &&
      result is Failure<void> &&
      result.error != AccountError.signInCancelled) {
    showToast(
      context,
      context.l10n.couldntSignIn,
      actionLabel: context.l10n.retry,
      onAction: () =>
          retry != null ? retry() : signInWithFeedback(context, ref),
    );
  }
  return false;
}
