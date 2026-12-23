import 'package:flutter_riverpod/flutter_riverpod.dart';

export '../../../data/services/identity.dart'
    show currentUserIdProvider, realUserIdProvider, userSlotProvider;

/// The group the user picked; null until the first pick. `activeGroupIdProvider` turns
/// it into a group the user actually belongs to.
class SelectedGroupId extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? groupId) => state = groupId;
}

final selectedGroupIdProvider = NotifierProvider<SelectedGroupId, String?>(
  SelectedGroupId.new,
);
