import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What `Plan` has shown of the others on this phone, per user and group. A list
/// that is not loaded yet has no entry: nothing counts as news until it is.
class PlanSeen extends Notifier<Map<String, Set<String>>> {
  static String _key(String list) => 'planSeen.$list';

  @override
  Map<String, Set<String>> build() => const {};

  Future<void> load(String list) async {
    if (state.containsKey(list)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted || state.containsKey(list)) return;
    state = {
      ...state,
      list: {...?prefs.getStringList(_key(list))},
    };
  }

  /// Replaces what was seen: events that are gone need no memory.
  Future<void> see(String list, Set<String> events) async {
    final old = state[list];
    if (old != null && old.length == events.length && old.containsAll(events)) {
      return;
    }
    state = {...state, list: events};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(list), [...events]);
  }
}

final planSeenProvider = NotifierProvider<PlanSeen, Map<String, Set<String>>>(
  PlanSeen.new,
);
