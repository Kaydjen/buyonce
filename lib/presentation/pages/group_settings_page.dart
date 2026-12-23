import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../core/utils/result.dart';
import '../../domain/models/group.dart';
import '../../l10n/l10n.dart';
import '../home/home_notice.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_switches.dart';
import '../menu/menu_dialogs.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/session/session.dart';
import '../view_models/users/user_names_view_model.dart';
import 'page_shell.dart';

/// One group: invite code, notifications, members, leave and (for the owner) rename,
/// remove members and delete.
class GroupSettingsPage extends ConsumerWidget {
  const GroupSettingsPage({super.key, required this.groupId});

  final String groupId;

  /// Under this height (at normal text size) the page scrolls as a whole.
  static const _minHeight = 460.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref
        .watch(groupsViewModelProvider)
        .value
        ?.where((g) => g.id == groupId)
        .firstOrNull;
    final userId = ref.watch(currentUserIdProvider);
    // The group is gone (left, deleted or removed elsewhere): close the page.
    if (group == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.of(context).pop();
        }
      });
      return Scaffold(backgroundColor: context.kit.ground);
    }
    final top = [
      _invite(context, ref, group),
      _notifications(context, ref, group, userId),
    ];
    final actions = _actions(context, ref, group, group.ownerId == userId);
    return PageShell(
      title: context.l10n.groupSettings,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final fits =
              constraints.maxHeight >=
              MediaQuery.textScalerOf(context).scale(_minHeight);
          final roster = _Roster(group: group, userId: userId);
          final column = Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                ...top,
                if (fits)
                  Expanded(child: roster)
                else
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(260),
                    child: roster,
                  ),
                actions,
              ],
            ),
          );
          return fits ? column : SingleChildScrollView(child: column);
        },
      ),
    );
  }

  Widget _invite(BuildContext context, WidgetRef ref, Group group) {
    final kit = context.kit;
    final l10n = context.l10n;
    return KitCard(
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.inviteCode, style: kit.fieldLabel),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    group.inviteCode,
                    key: const Key('inviteCode'),
                    style: kit.pageTitle.copyWith(letterSpacing: 2),
                  ),
                ),
              ],
            ),
          ),
          _SquareButton(
            label: l10n.copyCode,
            onTap: () async {
              final notices = ref.read(homeNoticeProvider.notifier);
              await Clipboard.setData(ClipboardData(text: group.inviteCode));
              notices.show(HomeNotice(l10n.codeCopied));
            },
            child: Icon(Icons.content_copy_outlined, size: 18, color: kit.ink),
          ),
        ],
      ),
    );
  }

  Widget _notifications(
    BuildContext context,
    WidgetRef ref,
    Group group,
    String userId,
  ) {
    final kit = context.kit;
    final label = context.l10n.notifications;
    return KitCard(
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
      child: Row(
        children: [
          Expanded(child: Text(label, style: kit.valueTitle)),
          const SizedBox(width: 10),
          KitToggle(
            key: const Key('groupNotifications'),
            label: label,
            value: !group.mutedUserIds.contains(userId),
            onChanged: (on) => ref
                .read(groupsViewModelProvider.notifier)
                .setMuted(group.id, !on),
          ),
        ],
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    WidgetRef ref,
    Group group,
    bool owner,
  ) {
    final l10n = context.l10n;
    final vm = ref.read(groupsViewModelProvider.notifier);
    Future<void> run(
      Future<Result<void>> Function() action, {
      required String title,
      required String body,
      required String confirm,
      required String keep,
    }) async {
      final notices = ref.read(homeNoticeProvider.notifier);
      final sure = await showConfirm(
        context,
        title: title,
        body: body,
        confirm: confirm,
        keep: keep,
      );
      if (!sure) return;
      // The page closes by itself once the group is gone.
      if (await action() case Failure(:final error)) {
        notices.show(HomeNotice(groupFailureText(l10n, error)));
      }
    }

    return KitCard(
      padding: const EdgeInsets.all(4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (owner) ...[
              Expanded(
                child: KitButton(
                  key: const Key('deleteGroup'),
                  label: l10n.deleteGroup,
                  style: KitButtonStyle.quiet,
                  onTap: () => run(
                    () => vm.delete(group.id),
                    title: l10n.deleteGroupTitle(group.name),
                    body: l10n.deleteGroupBody,
                    confirm: l10n.deleteGroup,
                    keep: l10n.keepGroup,
                  ),
                ),
              ),
              ColoredBox(
                color: context.kit.divider,
                child: const SizedBox(width: 1),
              ),
            ],
            Expanded(
              child: KitButton(
                key: const Key('leaveGroup'),
                label: l10n.leaveGroup,
                onTap: () => run(
                  () => vm.leave(group.id),
                  title: l10n.leaveGroupTitle(group.name),
                  body: l10n.leaveGroupBody,
                  confirm: l10n.leaveGroup,
                  keep: l10n.stay,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small grey square button with a full-size target.
class _SquareButton extends StatelessWidget {
  const _SquareButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      label: label,
      onTap: onTap,
      builder: (context, pressed) => SizedBox.square(
        dimension: KitSize.target,
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: pressed ? kit.pressed : kit.chip,
              borderRadius: BorderRadius.circular(KitRadius.row),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The members: the group's name stays on top, the rows scroll under it.
class _Roster extends ConsumerWidget {
  const _Roster({required this.group, required this.userId});

  final Group group;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final l10n = context.l10n;
    final owner = group.ownerId == userId;
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: kit.borderSoft)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: group.name,
                      style: kit.pageTitle,
                      children: [
                        TextSpan(
                          text: ' · ${group.memberIds.length}',
                          style: kit.note,
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (owner)
                  _SquareButton(
                    key: const Key('renameGroup'),
                    label: l10n.renameGroup,
                    onTap: () => showRenameGroup(context, ref, group),
                    child: KitIcon(KitIcons.pencil, size: 17, color: kit.ink),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: group.memberIds.length,
              separatorBuilder: (_, _) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: ColoredBox(
                  color: kit.divider,
                  child: const SizedBox(height: 1),
                ),
              ),
              itemBuilder: (context, index) =>
                  _member(context, ref, group.memberIds[index], owner),
            ),
          ),
        ],
      ),
    );
  }

  Widget _member(BuildContext context, WidgetRef ref, String id, bool owner) {
    final kit = context.kit;
    final l10n = context.l10n;
    final name = ref.watch(userNameProvider(id));
    final role = [
      if (id == group.ownerId) l10n.owner,
      if (id == userId) l10n.you,
    ].join(' · ');
    final remove = owner && id != group.ownerId
        ? KitButton(
            key: Key('remove-$id'),
            label: l10n.remove,
            style: KitButtonStyle.quiet,
            onTap: () => _remove(context, ref, id, name),
          )
        : null;
    // Large text leaves no room beside the name: the button goes under it.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 14;
    return Container(
      constraints: const BoxConstraints(minHeight: KitSize.fab),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kit.chip,
                shape: BoxShape.circle,
              ),
              child: Text(
                name.isEmpty ? '' : name.characters.first.toUpperCase(),
                style: kit.fieldValue,
                textScaler: TextScaler.noScaling,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: kit.rowTitle),
                if (role.isNotEmpty) Text(role, style: kit.note),
                if (stacked) ?remove,
              ],
            ),
          ),
          if (!stacked) ?remove,
        ],
      ),
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    String memberId,
    String name,
  ) async {
    final l10n = context.l10n;
    final vm = ref.read(groupsViewModelProvider.notifier);
    final notices = ref.read(homeNoticeProvider.notifier);
    final sure = await showConfirm(
      context,
      title: l10n.removeMemberTitle(name),
      body: l10n.removeMemberBody(name, group.name),
      confirm: l10n.removeMemberConfirm(name),
      keep: l10n.keepMember(name),
    );
    if (!sure) return;
    if (await vm.removeMember(group.id, memberId) case Failure(:final error)) {
      notices.show(HomeNotice(groupFailureText(l10n, error)));
    }
  }
}
