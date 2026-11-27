import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/result.dart';
import '../../../data/repositories/receipt_alias_repository.dart';
import '../../../data/repositories/receipt_parsing_repository.dart';
import '../../../data/services/photo_service.dart';
import '../../../domain/models/gemini_outcome.dart';
import '../../../domain/models/gemini_task.dart';
import '../groups/groups_view_model.dart';
import '../list/list_state.dart';
import '../list/list_view_model.dart';
import '../settings/gemini_models_view_model.dart';
import 'receipt_review_view_model.dart';

class ReceiptScanState {
  const ReceiptScanState({
    this.photos = 0,
    this.busy = false,
    this.slow = false,
    this.problem,
    this.pickFailed = false,
    this.reviewReady = false,
    this.retake,
  });

  /// Photos of the receipt taken so far (kept in memory only).
  final int photos;

  /// A photo is being read.
  final bool busy;

  /// The reading has taken longer than [readingSlowAfterProvider].
  final bool slow;

  /// Why the last reading gave nothing; the screen shows it once and calls
  /// [ReceiptScanViewModel.problemShown].
  final GeminiOutcome? problem;

  /// The gallery could not be opened or read; shown once like [problem].
  final bool pickFailed;

  /// The reading succeeded and [receiptReviewProvider] holds the review.
  final bool reviewReady;

  /// The place whose photo the next shot or gallery pick replaces, or null.
  final int? retake;

  bool get canAddPhoto =>
      !busy && (retake != null || photos < ReceiptParsingRepository.maxPhotos);
}

/// "Scan a receipt" in Shop: the camera (up to [ReceiptParsingRepository.maxPhotos]
/// shots of one receipt), Gemini, then the review. The photos live in memory only and
/// are dropped on [reset] (when the review is closed); nothing is stored anywhere.
class ReceiptScanViewModel extends Notifier<ReceiptScanState> {
  /// Long side of a receipt photo: small print needs more than an item photo.
  static const photoSide = 2048.0;
  static const photoQuality = 85;

  /// The fixed places of the photos; null = empty.
  final List<Uint8List?> _slots = List.filled(
    ReceiptParsingRepository.maxPhotos,
    null,
  );
  int? _retake;

  int get _photoCount => _slots.where((p) => p != null).length;
  int _readToken = 0;
  Timer? _slowTimer;

  @override
  ReceiptScanState build() {
    ref.onDispose(() => _slowTimer?.cancel());
    return const ReceiptScanState();
  }

  void _emit({
    bool busy = false,
    bool slow = false,
    GeminiOutcome? problem,
    bool pickFailed = false,
    bool reviewReady = false,
  }) {
    state = ReceiptScanState(
      photos: _photoCount,
      busy: busy,
      slow: slow,
      problem: problem,
      pickFailed: pickFailed,
      reviewReady: reviewReady,
      retake: _retake,
    );
  }

  /// The camera screen opened: the connection to Google is opened meanwhile, so it is
  /// ready when the first shot is.
  void warmUp() =>
      unawaited(ref.read(receiptParsingRepositoryProvider).warmUp());

  /// Keeps a shot of the camera screen: over the retake target when there is one,
  /// else in the first empty place. False when no place is free or a photo is being
  /// read.
  bool addShot(Uint8List jpeg) {
    if (!state.canAddPhoto) return false;
    _put([jpeg]);
    _emit();
    return true;
  }

  int? get _firstEmpty {
    final i = _slots.indexOf(null);
    return i < 0 ? null : i;
  }

  /// The empty places, [from] first, then the ones after it, then the ones before.
  List<int> _emptyFrom(int from) => [
    for (var k = 0; k < _slots.length; k++)
      if (_slots[(from + k) % _slots.length] == null)
        (from + k) % _slots.length,
  ];

  /// Puts photos in: over the retake target when there is one, else into the empty
  /// places starting at [from] (default: the first empty one).
  void _put(List<Uint8List> picked, {int? from}) {
    final target = _retake;
    if (target != null && _slots[target] != null) {
      _slots[target] = picked.first;
    } else {
      final free = _emptyFrom(from ?? _firstEmpty ?? 0);
      for (var k = 0; k < picked.length && k < free.length; k++) {
        _slots[free[k]] = picked[k];
      }
    }
    _retake = null;
  }

  /// Opens the gallery for as many photos as there are empty places (one while a
  /// retake is pending) and keeps what was chosen; the first goes into place [into]
  /// when it is empty, the rest into the next empty places. Returns how many were
  /// added.
  Future<int> addFromGallery({int? into}) async {
    if (!state.canAddPhoto) return 0;
    final count = _retake != null ? 1 : _slots.where((p) => p == null).length;
    if (count == 0) return 0;
    final picked = await ref
        .read(photoServiceProvider)
        .pickFromGallery(
          maxSide: photoSide,
          quality: photoQuality,
          limit: count,
        );
    if (!ref.mounted) return 0;
    switch (picked) {
      case Ok(:final value):
        final chosen = value.take(count).toList();
        if (chosen.isEmpty || !state.canAddPhoto) return 0;
        final from = into != null && _slots[into] == null ? into : null;
        final before = _photoCount;
        final retaking = _retake != null;
        _put(chosen, from: from);
        _emit();
        return retaking ? 1 : _photoCount - before;
      case Failure():
        _emit(pickFailed: true);
        return 0;
    }
  }

  /// Replaces the photo in place [index] by one chosen from the gallery.
  Future<void> replaceFromGallery(int index) async {
    if (state.busy || !_filled(index)) return;
    final picked = await ref
        .read(photoServiceProvider)
        .pickFromGallery(maxSide: photoSide, quality: photoQuality, limit: 1);
    if (!ref.mounted || state.busy || !_filled(index)) return;
    switch (picked) {
      case Ok(:final value):
        if (value.isEmpty) return;
        _slots[index] = value.first;
        _retake = null;
        _emit();
      case Failure():
        _emit(pickFailed: true);
    }
  }

  bool _filled(int index) =>
      index >= 0 && index < _slots.length && _slots[index] != null;

  /// The user took a photo away; its place stays empty (nothing moves).
  void removePhoto(int index) {
    if (state.busy || !_filled(index)) return;
    _slots[index] = null;
    if (_retake == index) _retake = null;
    _emit();
  }

  /// The next shot or gallery pick replaces the photo in place [index].
  void startRetake(int index) {
    if (state.busy || !_filled(index)) return;
    _retake = index;
    _emit();
  }

  void cancelRetake() {
    if (_retake == null) return;
    _retake = null;
    _emit(busy: state.busy, slow: state.slow);
  }

  /// Reads the photos taken so far and opens the review. [language] is the English name
  /// of the app language; [fallbackCurrency] an ISO code for a receipt that shows none.
  /// On success the review opens and the photos stay for it; on a problem they stay for
  /// a retry. A pending retake is dropped: reading means the photos are as they are.
  Future<void> read({
    required String language,
    required String fallbackCurrency,
  }) async {
    if (state.busy || _photoCount == 0) return;
    final list = ref.read(listViewModelProvider).value;
    if (list == null) return;
    _retake = null;
    final token = ++_readToken;
    _emit(busy: true);
    _slowTimer?.cancel();
    _slowTimer = Timer(ref.read(readingSlowAfterProvider), () {
      if (ref.mounted && token == _readToken && state.busy) {
        _emit(busy: true, slow: true);
      }
    });
    bool stale() => !ref.mounted || token != _readToken;
    final models = await ref.read(
      geminiModelsProvider(GeminiTask.receipts).future,
    );
    final aliases = await _aliasNames(list);
    if (stale()) return;
    final result = await ref
        .read(receiptParsingRepositoryProvider)
        .read(
          photos,
          language: language,
          models: models,
          knownNames: namesByImportance(list),
          fallbackCurrency: fallbackCurrency,
          aliases: aliases,
        );
    if (stale()) return;
    _slowTimer?.cancel();
    switch (result) {
      case ParsedReceipt(:final reading):
        final started = ref.read(receiptReviewProvider.notifier).begin(reading);
        if (started) {
          // The photos stay in memory while the review is open: they are what the
          // user checks the matches against. `reset` drops them when it closes.
          _emit(reviewReady: true);
        } else {
          _emit(problem: const GeminiFailed());
        }
      case NoReceipt(:final outcome):
        _emit(problem: outcome);
    }
  }

  /// The user gave up waiting: the answer, when it comes, is ignored; the photos stay.
  void cancelRead() {
    if (!state.busy) return;
    _readToken++;
    _slowTimer?.cancel();
    _emit();
  }

  /// What the user confirmed before, as printed key -> product name of the list now (a
  /// pair whose product is gone is left out).
  Future<Map<String, String>> _aliasNames(ListState list) async {
    final listId = ref.read(activeGroupIdProvider);
    if (listId == null) return const {};
    final stored = await ref.read(receiptAliasRepositoryProvider).load(listId);
    final names = {for (final p in list.products) p.id: p.name};
    return {
      for (final e in stored.entries)
        if (names[e.value] != null) e.key: names[e.value]!,
    };
  }

  /// The names the model is told, the ones that matter most first, because a long list
  /// is cut: what is wanted now (a wrong tick hides exactly these), then what is bought
  /// most often, then the rest in list order.
  static List<String> namesByImportance(ListState list) {
    final planned = [
      for (final p in list.products)
        if (p.planned) p,
    ];
    final rest = [
      for (final p in list.products)
        if (!p.planned) p,
    ]..sort((a, b) => b.usage.compareTo(a.usage));
    return [
      for (final p in [...planned, ...rest]) p.name,
    ];
  }

  /// The review screen took over; the next scan starts clean.
  void reviewShown() {
    if (!state.reviewReady) return;
    _emit();
  }

  void problemShown() {
    if (state.problem == null && !state.pickFailed) return;
    _emit(busy: state.busy, slow: state.slow);
  }

  /// The photos of the receipt being read or reviewed, in the order of their places
  /// (memory only).
  List<Uint8List> get photos => List.unmodifiable([for (final p in _slots) ?p]);

  /// The places as the camera shows them (null = empty).
  List<Uint8List?> get slots => List.unmodifiable(_slots);

  /// Drops the photos (the user gave up, or the review is closed).
  void reset() {
    _readToken++;
    _slowTimer?.cancel();
    _slots.fillRange(0, _slots.length, null);
    _retake = null;
    state = const ReceiptScanState();
  }
}

/// How long a reading may take before the screen says it is still going.
final readingSlowAfterProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 20),
);

final receiptScanProvider =
    NotifierProvider<ReceiptScanViewModel, ReceiptScanState>(
      ReceiptScanViewModel.new,
    );
