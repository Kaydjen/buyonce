import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/models/account.dart';
import '../../domain/models/group.dart';
import '../../l10n/l10n.dart';
import '../home/home_notice.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../view_models/account/account_view_model.dart';
import '../view_models/groups/groups_view_model.dart';

/// A confirmation whose buttons say what happens; true when the user confirms. What
/// cannot be undone ([destructive]) stays the quiet button on the left.
Future<bool> showConfirm(
  BuildContext context, {
  required String title,
  String? body,
  required String confirm,
  required String keep,
  bool destructive = true,
}) async =>
    await showKitDialog<bool>(
      context,
      builder: (context) => KitDialog(
        title: title,
        content: body == null ? null : Text(body),
        actions: [
          for (final yes in [destructive, !destructive])
            KitButton(
              label: yes ? confirm : keep,
              style: yes == destructive
                  ? KitButtonStyle.plain
                  : KitButtonStyle.raised,
              onTap: () => Navigator.of(context).pop(yes),
            ),
        ],
      ),
    ) ??
    false;

/// What the user reads when a group action fails.
String groupFailureText(AppLocalizations l10n, Object error) => switch (error) {
  GroupError.emptyName => l10n.enterName,
  GroupError.unknownCode => l10n.noGroupWithCode,
  GroupError.full => l10n.groupFull,
  GroupError.offline => l10n.noConnection,
  _ => l10n.somethingWrong,
};

/// True when a group was created (it is then the shown one).
Future<bool> showNewGroup(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final groups = ref.read(groupsViewModelProvider.notifier);
  return await showKitTextDialog(
        context,
        title: l10n.newGroup,
        hint: l10n.groupNameHint,
        confirmLabel: l10n.create,
        cancelLabel: l10n.cancel,
        check: (name) async => switch (await groups.create(name)) {
          Ok() => null,
          Failure(:final error) => groupFailureText(l10n, error),
        },
      ) !=
      null;
}

/// True when the user joined a group.
Future<bool> showJoinGroup(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final groups = ref.read(groupsViewModelProvider.notifier);
  return await showKitTextDialog(
        context,
        title: l10n.joinGroup,
        hint: l10n.codeHint,
        confirmLabel: l10n.join,
        cancelLabel: l10n.cancel,
        capitalization: TextCapitalization.characters,
        check: (code) async => switch (await groups.join(code)) {
          Ok() => null,
          Failure(:final error) => groupFailureText(l10n, error),
        },
      ) !=
      null;
}

Future<void> showRenameGroup(
  BuildContext context,
  WidgetRef ref,
  Group group,
) async {
  final l10n = context.l10n;
  final groups = ref.read(groupsViewModelProvider.notifier);
  await showKitTextDialog(
    context,
    title: l10n.renameGroup,
    hint: l10n.groupNameHint,
    confirmLabel: l10n.rename,
    cancelLabel: l10n.cancel,
    initial: group.name,
    check: (name) async => switch (await groups.rename(group.id, name)) {
      Ok() => null,
      Failure(:final error) => groupFailureText(l10n, error),
    },
  );
}

/// Starts the Google sign-in. A cancel is silent, any other failure says so with
/// Retry. True when the user is signed in.
Future<bool> signInWithNotice(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  Future<bool> attempt() async {
    final result = await container
        .read(accountViewModelProvider.notifier)
        .signIn();
    if (result is Ok<void>) return true;
    if (result case Failure(:final error)
        when error != AccountError.signInCancelled) {
      container
          .read(homeNoticeProvider.notifier)
          .show(
            HomeNotice(
              l10n.couldntSignIn,
              actionLabel: l10n.retry,
              onAction: attempt,
              duration: HomeNotice.offerDuration,
            ),
          );
    }
    return false;
  }

  return attempt();
}

/// Groups need an account: says so and offers the sign-in.
Future<void> showSignInNeeded(BuildContext context) async {
  final yes = await showConfirm(
    context,
    title: context.l10n.signInToUseGroups,
    confirm: context.l10n.signIn,
    keep: context.l10n.notNow,
    destructive: false,
  );
  if (yes && context.mounted) await signInWithNotice(context);
}
