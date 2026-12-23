import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/list_repository.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/domain/models/group.dart';
import 'package:buyonce/presentation/kit/kit_choice_row.dart';
import 'package:buyonce/presentation/view_models/list/list_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_rig.dart';

KitChoiceRow _row(WidgetTester tester, String name) =>
    tester.widget(find.widgetWithText(KitChoiceRow, name));

Future<void> _createGroup(WidgetTester tester, String name) async {
  await openGroups(tester);
  await tapText(tester, 'New group');
  await enterInDialog(tester, name);
  await tapDialog(tester, 'Create');
}

void main() {
  testWidgets('the personal list has no invite code and no group settings', (
    tester,
  ) async {
    await pumpApp(tester, seed: false, signedIn: true);
    expect(shownGroup(tester), 'Personal');
    await openGroups(tester);
    expect(find.text('New group'), findsOneWidget);
    expect(find.text('Join group'), findsOneWidget);
    expect(find.text('Group settings'), findsNothing);
  });

  testWidgets('a wrong code keeps the dialog and says so', (tester) async {
    await pumpApp(tester, seed: false, signedIn: true);
    await openGroups(tester);
    await tapText(tester, 'Join group');
    await enterInDialog(tester, 'nope00');
    await tapDialog(tester, 'Join');
    expect(find.text('No group with this code'), findsOneWidget);
    expect(dialogField, findsOneWidget);
  });

  testWidgets('a right code joins, any case, personal stays', (tester) async {
    final container = await pumpApp(tester, seed: false, signedIn: true);
    await container
        .read(inMemoryGroupServiceProvider)
        .putGroup(
          const Group(
            id: 'g1',
            name: 'Cabin',
            utcOffset: Duration.zero,
            ownerId: 'partner',
            memberIds: ['partner'],
            inviteCode: 'ABC234',
          ),
        );
    await openGroups(tester);
    await tapText(tester, 'Join group');
    await enterInDialog(tester, 'abc234');
    await tapDialog(tester, 'Join');
    expect(shownGroup(tester), 'Cabin');
    await openGroups(tester);
    expect(find.widgetWithText(KitChoiceRow, 'Personal'), findsOneWidget);
    expect(find.widgetWithText(KitChoiceRow, 'Cabin'), findsOneWidget);
  });

  testWidgets('a new group is shown, the personal one stays first', (
    tester,
  ) async {
    await pumpApp(tester, seed: false, signedIn: true);
    await _createGroup(tester, 'Cabin');
    expect(shownGroup(tester), 'Cabin');
    await openGroups(tester);
    expect(
      tester
          .widgetList<KitChoiceRow>(find.byType(KitChoiceRow))
          .map((row) => row.label)
          .take(2),
      ['Personal', 'Cabin'],
    );
    await tapText(tester, 'Personal');
    expect(shownGroup(tester), 'Personal');
  });

  testWidgets('a dot marks a group with an unread notice', (tester) async {
    final container = await pumpApp(tester);
    final repo = container.read(listRepositoryForProvider('mom'));
    await repo.toggleMark('mom-seed1', 'partner');
    await repo.sendTrip('partner');

    await openGroups(tester);
    expect(_row(tester, 'Mom').unread, isNotNull);
    expect(_row(tester, 'Home').unread, isNull);
    expect(_row(tester, 'Work').unread, isNull);
  });

  testWidgets('settings: members, code, notifications', (tester) async {
    final container = await pumpApp(tester);
    await openGroupSettings(tester);
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text('Owner · You'), findsOneWidget);
    expect(find.text('HOME0001'), findsOneWidget);

    await tapKey(tester, 'groupNotifications');
    final groups = container.read(inMemoryGroupServiceProvider);
    final home = (await groups.getGroup('home')) as Ok<Group>;
    expect(home.value.mutedUserIds, {'me'});
  });

  testWidgets('settings: rename', (tester) async {
    await pumpApp(tester);
    await openGroupSettings(tester);
    await tapKey(tester, 'renameGroup');
    await enterInDialog(tester, 'Lodge');
    await tapDialog(tester, 'Rename');
    expect(shownGroup(tester), 'Lodge');
  });

  testWidgets('settings: removing a member asks with outcome labels', (
    tester,
  ) async {
    await pumpApp(tester);
    await openGroupSettings(tester);
    await tapKey(tester, 'remove-partner');
    expect(find.text('Remove Anna?'), findsOneWidget);
    await tapDialog(tester, 'Keep Anna');
    expect(find.text('Anna'), findsOneWidget);

    await tapKey(tester, 'remove-partner');
    await tapDialog(tester, 'Remove Anna');
    expect(find.text('Anna'), findsNothing);
    expect(find.byKey(const Key('remove-partner')), findsNothing);
  });

  testWidgets(
    'settings: leaving moves to another group, Stay changes nothing',
    (tester) async {
      await pumpApp(tester);
      await openGroupSettings(tester);
      await tapKey(tester, 'leaveGroup');
      expect(find.text('Leave Home?'), findsOneWidget);
      await tapDialog(tester, 'Stay');
      expect(shownGroup(tester), 'Home');

      await tapKey(tester, 'leaveGroup');
      await tapDialog(tester, 'Leave group');
      expect(shownGroup(tester), 'Mom');
      await openGroups(tester);
      expect(find.widgetWithText(KitChoiceRow, 'Home'), findsNothing);
    },
  );

  testWidgets('settings: deleting asks and removes the group for good', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    await openGroupSettings(tester);
    await tapKey(tester, 'deleteGroup');
    expect(find.text('Delete Home?'), findsOneWidget);
    await tapDialog(tester, 'Keep group');
    expect(shownGroup(tester), 'Home');

    await tapKey(tester, 'deleteGroup');
    await tapDialog(tester, 'Delete group');
    expect(shownGroup(tester), 'Mom');
    final lists = container.read(listRepositoryForProvider('home'));
    expect(((await lists.getProducts()) as dynamic).value, isEmpty);
  });

  testWidgets('leaving the last group returns to the personal list', (
    tester,
  ) async {
    await pumpApp(tester, seed: false, signedIn: true);
    await _createGroup(tester, 'Cabin');
    await openGroupSettings(tester);
    await tapKey(tester, 'leaveGroup');
    await tapDialog(tester, 'Leave group');
    expect(shownGroup(tester), 'Personal');
  });

  testWidgets('a member who is not the owner cannot rename or delete', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    await container.read(listViewModelProvider.notifier).selectUser('partner');
    await tester.pumpAndSettle();
    await openGroupSettings(tester);
    expect(find.byKey(const Key('leaveGroup')), findsOneWidget);
    expect(find.byKey(const Key('renameGroup')), findsNothing);
    expect(find.byKey(const Key('deleteGroup')), findsNothing);
    expect(find.byKey(const Key('remove-me')), findsNothing);
  });
}
