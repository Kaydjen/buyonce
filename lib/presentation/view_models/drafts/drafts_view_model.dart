import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Names typed on the "Add products" screen but not added yet, newest first. One list
/// per group; they live in memory, so back and reopen keep them and a restart drops them.
class DraftsViewModel extends Notifier<List<String>> {
  DraftsViewModel(this.groupId);
  final String groupId;

  @override
  List<String> build() => const [];

  static String clean(String raw) => raw.trim();

  /// Same name (any case) is one draft.
  bool has(String raw) {
    final name = clean(raw).toLowerCase();
    return state.any((d) => d.toLowerCase() == name);
  }

  void add(String raw) {
    final name = clean(raw);
    if (name.isEmpty || has(name)) return;
    state = [name, ...state];
  }

  void remove(String name) => state = [
    for (final d in state)
      if (d != name) d,
  ];

  void clear() => state = const [];
}

final draftsViewModelProvider =
    NotifierProvider.family<DraftsViewModel, List<String>, String>(
      DraftsViewModel.new,
    );

/// The photos of the drafts, by name (any case): a draft made from a photo keeps it
/// until the products are added. In memory, like the drafts.
class DraftPhotos extends Notifier<Map<String, Uint8List>> {
  DraftPhotos(this.groupId);
  final String groupId;

  @override
  Map<String, Uint8List> build() => const {};

  static String _key(String name) => DraftsViewModel.clean(name).toLowerCase();

  void put(String name, Uint8List bytes) =>
      state = {...state, _key(name): bytes};

  void remove(String name) {
    if (!state.containsKey(_key(name))) return;
    state = {...state}..remove(_key(name));
  }

  void clear() => state = const {};
}

final draftPhotosProvider =
    NotifierProvider.family<DraftPhotos, Map<String, Uint8List>, String>(
      DraftPhotos.new,
    );
