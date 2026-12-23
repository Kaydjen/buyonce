import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_panel.dart';
import '../pages/archive_page.dart';
import '../pages/group_settings_page.dart';
import '../pages/history_page.dart';
import '../pages/settings_page.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/archive_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/update/update_view_model.dart';
import 'groups_card.dart';
import 'sort_card.dart';
import 'templates_sheet.dart';

enum _Entry { templates, groups, sort, settings, history, archive }

/// The menu of the main screen; everything it offers opens from here. A card opened
/// from it pops with true to come back to the menu.
Future<void> showMenuPanel(BuildContext context) async {
  while (true) {
    if (!context.mounted) return;
    final entry = await showKitPanel<_Entry>(
      context,
      builder: (_) => const _Menu(),
    );
    if (entry == null || !context.mounted) return;
    switch (entry) {
      case _Entry.templates:
        if (!await showTemplatesSheet(context)) return;
      case _Entry.sort:
        if (!await showSortCard(context)) return;
      case _Entry.groups:
        switch (await showGroupsCard(context)) {
          case GroupsExit.back:
            continue;
          case GroupsExit.settings when context.mounted:
            final id = ProviderScope.containerOf(
              context,
              listen: false,
            ).read(activeGroupIdProvider);
            if (id != null) _open(context, GroupSettingsPage(groupId: id));
            return;
          case _:
            return;
        }
      case _Entry.settings:
        _open(context, const SettingsPage());
        return;
      case _Entry.history:
        _open(context, const HistoryPage());
        return;
      case _Entry.archive:
        _open(context, const ArchivePage());
        return;
    }
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

class _Menu extends ConsumerStatefulWidget {
  const _Menu();

  @override
  ConsumerState<_Menu> createState() => _MenuState();
}

class _MenuState extends ConsumerState<_Menu> {
  late final _unread = ref
      .read(groupsViewModelProvider.notifier)
      .unreadGroupIds();

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final l10n = context.l10n;
    final activeId = ref.watch(activeGroupIdProvider);
    final group = ref
        .watch(groupsViewModelProvider)
        .value
        ?.where((g) => g.id == activeId)
        .firstOrNull;
    final update = ref.watch(
      updateViewModelProvider.select((s) => s.hasUpdate),
    );
    // The Archive is there only while something is deleted.
    final archive =
        ref.watch(archivedProductsProvider).value?.isNotEmpty ?? false;
    // Sorting and templates work on the list; it has to be loaded under the menu.
    ref.watch(listViewModelProvider);
    void go(_Entry entry) => Navigator.of(context).pop(entry);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _pair(context, [
          KitButton(
            label: l10n.history,
            style: KitButtonStyle.ghost,
            icon: KitIcons.history,
            onTap: () => go(_Entry.history),
          ),
          if (archive)
            KitButton(
              label: l10n.archive,
              style: KitButtonStyle.ghost,
              icon: KitIcons.archive,
              onTap: () => go(_Entry.archive),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
          child: ColoredBox(
            color: kit.divider,
            child: const SizedBox(height: 1),
          ),
        ),
        _pair(context, [
          KitButton(
            label: l10n.sort,
            style: KitButtonStyle.card,
            icon: KitIcons.sort,
            onTap: () => go(_Entry.sort),
          ),
          KitButton(
            label: l10n.settings,
            style: KitButtonStyle.card,
            icon: KitIcons.settings,
            dot: update,
            onTap: () => go(_Entry.settings),
          ),
        ]),
        const SizedBox(height: 8),
        FutureBuilder<Set<String>>(
          future: _unread,
          builder: (context, unread) => KitButton(
            label: group == null ? l10n.groupsTitle : l10n.groupLabel(group),
            style: KitButtonStyle.card,
            icon: KitIcons.users,
            dot: unread.data?.any((id) => id != activeId) ?? false,
            onTap: () => go(_Entry.groups),
          ),
        ),
        const SizedBox(height: 10),
        KitButton(
          label: l10n.templates,
          style: KitButtonStyle.large,
          icon: KitIcons.bookmark,
          onTap: () => go(_Entry.templates),
        ),
      ],
    );
  }

  /// Two equal buttons side by side; large text puts them one under the other, so a
  /// word is never broken.
  Widget _pair(BuildContext context, List<Widget> buttons) {
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: buttons,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [for (final button in buttons) Expanded(child: button)],
      ),
    );
  }
}
