import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../core/utils/result.dart';
import '../../domain/models/account.dart';
import '../../domain/models/user_profile.dart';
import '../../l10n/l10n.dart';
import '../home/home_notice.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_rows.dart';
import '../menu/menu_dialogs.dart';
import '../view_models/account/account_view_model.dart';
import '../view_models/session/session.dart';
import '../view_models/users/user_names_view_model.dart';

/// The display name other members see, the Google sign-in, sign out and delete
/// account.
class AccountCard extends ConsumerWidget {
  const AccountCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountViewModelProvider);
    final me = ref.watch(currentUserIdProvider);
    if (!account.hasValue) return const SizedBox.shrink();
    final kit = context.kit;
    final l10n = context.l10n;
    final signedIn = account.requireValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (signedIn == null)
          KitButton(
            key: const Key('accountSignIn'),
            label: l10n.signInWithGoogle,
            style: KitButtonStyle.large,
            onTap: () => _signIn(context),
          )
        else
          KitCard(
            radius: KitRadius.menu,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _profile(context, ref, me, signedIn.email),
                ColoredBox(
                  color: kit.divider,
                  child: const SizedBox(height: 1),
                ),
                Padding(
                  padding: const EdgeInsets.all(3),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: KitButton(
                            key: const Key('deleteAccount'),
                            label: l10n.deleteAccount,
                            style: KitButtonStyle.quiet,
                            onTap: () => _delete(context, ref),
                          ),
                        ),
                        ColoredBox(
                          color: kit.divider,
                          child: const SizedBox(width: 1),
                        ),
                        Expanded(
                          child: KitButton(
                            key: const Key('signOut'),
                            label: l10n.signOut,
                            onTap: () => _signOut(context, ref),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        // The fake users of a debug run start signed in: this leads to the login.
        if (kDebugMode)
          KitButton(
            key: const Key('debugShowLogin'),
            label: 'Debug: show login screen',
            style: KitButtonStyle.quiet,
            onTap: () async {
              final navigator = Navigator.of(context);
              await ref
                  .read(accountViewModelProvider.notifier)
                  .debugShowLogin();
              navigator.popUntil((route) => route.isFirst);
            },
          ),
      ],
    );
  }

  Widget _profile(
    BuildContext context,
    WidgetRef ref,
    String me,
    String email,
  ) {
    final kit = context.kit;
    return KitPressable(
      key: const Key('accountName'),
      scale: 0.99,
      onTap: () => _editName(context, ref, me),
      builder: (context, pressed) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.userLabel(ref.watch(userNameProvider(me))),
                    style: kit.fieldValue,
                  ),
                  Text(email, style: kit.note),
                ],
              ),
            ),
            const SizedBox(width: 8),
            KitIcon(KitIcons.chevron, size: 16, color: kit.faint),
          ],
        ),
      ),
    );
  }

  Future<void> _editName(BuildContext context, WidgetRef ref, String me) async {
    final l10n = context.l10n;
    final names = ref.read(userNamesProvider.notifier);
    await showKitTextDialog(
      context,
      title: l10n.nameHint,
      hint: l10n.nameHint,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
      initial: l10n.userLabel(ref.read(userNameProvider(me))),
      check: (name) async => switch (await names.setName(me, name)) {
        Ok() => null,
        Failure() => l10n.enterNameLength(maxDisplayNameLength),
      },
    );
  }

  /// A new user lands on the name screen, others on the list with their groups.
  Future<void> _signIn(BuildContext context) async {
    final navigator = Navigator.of(context);
    if (await signInWithNotice(context)) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  /// Signed out, the app is a personal list; Settings closes to show it.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final notices = ref.read(homeNoticeProvider.notifier);
    final failed = context.l10n.failedSignOut;
    final result = await ref.read(accountViewModelProvider.notifier).signOut();
    if (result is Ok<void>) {
      navigator.popUntil((route) => route.isFirst);
    } else {
      notices.show(HomeNotice(failed));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final account = ref.read(accountViewModelProvider.notifier);
    final notices = ref.read(homeNoticeProvider.notifier);
    final sure = await showConfirm(
      context,
      title: l10n.deleteAccountTitle,
      body: l10n.deleteAccountBody,
      confirm: l10n.deleteAccount,
      keep: l10n.keepAccount,
    );
    if (!sure) return;
    switch (await account.deleteAccount()) {
      case Ok():
        navigator.popUntil((route) => route.isFirst);
      case Failure(error: AccountError.reauthFailed):
        notices.show(HomeNotice(l10n.couldntConfirm));
      case Failure():
        notices.show(HomeNotice(l10n.failedDeleteAccount));
    }
  }
}
