import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_choice_row.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_panel.dart';
import '../view_models/account/account_view_model.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/session/session.dart';
import 'menu_dialogs.dart';

/// How the Groups card was left: to the menu, to the settings of the shown group, or
/// for good.
enum GroupsExit { back, settings, close }

Future<GroupsExit> showGroupsCard(BuildContext context) async =>
    await showKitPanel<GroupsExit>(
      context,
      side: KitPanelSide.centre,
      builder: (_) => const _GroupsCard(),
    ) ??
    GroupsExit.close;

class _GroupsCard extends ConsumerStatefulWidget {
  const _GroupsCard();

  @override
  ConsumerState<_GroupsCard> createState() => _GroupsCardState();
}

class _GroupsCardState extends ConsumerState<_GroupsCard> {
  late final _unread = ref
      .read(groupsViewModelProvider.notifier)
      .unreadGroupIds();

  void _leave(GroupsExit exit) => Navigator.of(context).pop(exit);

  /// New and Join: without an account they ask for the sign-in first.
  Future<void> _add(Future<bool> Function() dialog) async {
    if (ref.read(accountViewModelProvider).value == null) {
      return showSignInNeeded(context);
    }
    if (await dialog() && mounted) _leave(GroupsExit.close);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final groups = ref.watch(groupsViewModelProvider).value ?? const [];
    final activeId = ref.watch(activeGroupIdProvider);
    final active = groups.where((g) => g.id == activeId).firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitPanelHeader(
          title: l10n.groupsTitle,
          buttonLabel: l10n.backToMenu,
          onPressed: () => _leave(GroupsExit.back),
        ),
        FutureBuilder<Set<String>>(
          future: _unread,
          builder: (context, unread) => KitChoiceCard(
            children: [
              for (final group in groups)
                KitChoiceRow(
                  key: ValueKey(group.id),
                  label: l10n.groupLabel(group),
                  checked: group.id == activeId,
                  unread:
                      group.id != activeId &&
                          (unread.data?.contains(group.id) ?? false)
                      ? l10n.unread
                      : null,
                  onTap: () {
                    ref.read(selectedGroupIdProvider.notifier).select(group.id);
                    _leave(GroupsExit.close);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Expanded(
                child: KitButton(
                  label: l10n.newGroup,
                  style: KitButtonStyle.card,
                  onTap: () => _add(() => showNewGroup(context, ref)),
                ),
              ),
              Expanded(
                child: KitButton(
                  label: l10n.joinGroup,
                  style: KitButtonStyle.card,
                  onTap: () => _add(() => showJoinGroup(context, ref)),
                ),
              ),
            ],
          ),
        ),
        if (active != null && !active.personal) ...[
          const SizedBox(height: 8),
          KitButton(
            label: l10n.groupSettings,
            style: KitButtonStyle.card,
            icon: KitIcons.settings,
            onTap: () => _leave(GroupsExit.settings),
          ),
        ],
      ],
    );
  }
}
