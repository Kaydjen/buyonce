import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/result.dart';
import '../../../data/repositories/receipt_alias_repository.dart';
import '../../../data/repositories/receipt_parsing_repository.dart';
import '../../../data/services/photo_service.dart';
import '../../../domain/models/gemini_outcome.dart';
import '../groups/groups_view_model.dart';
import '../list/list_state.dart';
import '../list/list_view_model.dart';
import '../settings/settings_view_model.dart';
import 'receipt_review_view_model.dart';

class ReceiptScanState {
  const ReceiptScanState({
    this.photos = 0,
    this.maxPhotos = ReceiptParsingRepository.maxPhotos,
    this.busy = false,
    this.slow = false,
    this.problem,
    this.pickFailed = false,
    this.reviewReady = false,
    this.retake,
  });

  /// Photos of the receipt taken so far (kept in memory only).
  final int photos;

  /// Maximum photos allowed for the active provider.
  final int maxPhotos;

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

  /// The index of the photo the next shot or gallery pick replaces, or null.
  final int? retake;

  bool get canAddPhoto => !busy && (retake != null || photos < maxPhotos);
}

/// "Scan a receipt" in Shop: the camera (up to the active provider's
/// [ReceiptScanState.maxPhotos] shots of one receipt), AI, then the review. The photos
/// live in memory only and are dropped on [reset] (when the review is closed); nothing is
/// stored anywhere.
class ReceiptScanViewModel extends Notifier<ReceiptScanState> {
  /// Long side of a receipt photo: small print needs more than an item photo.
  static const photoSide = 2048.0;
  static const photoQuality = 85;

  /// The photos in the order they were taken; no holes.
  final List<Uint8List> _photos = [];
  int? _retake;

  int _readToken = 0;
  Timer? _slowTimer;

  int get _maxPhotos => ref.read(settingsProvider).aiProvider.maxReceiptPhotos;

  @override
  ReceiptScanState build() {
    ref.onDispose(() => _slowTimer?.cancel());
    final maxPhotos = ref.watch(
      settingsProvider.select((s) => s.aiProvider.maxReceiptPhotos),
    );
    return ReceiptScanState(
      photos: _photos.length,
      maxPhotos: maxPhotos,
      retake: _retake,
    );
  }

  void _emit({
    bool busy = false,
    bool slow = false,
    GeminiOutcome? problem,
    bool pickFailed = false,
    bool reviewReady = false,
  }) {
    state = ReceiptScanState(
      photos: _photos.length,
      maxPhotos: _maxPhotos,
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
  /// else at the end of the list. False when the list is full or a photo is being
  /// read.
  bool addShot(Uint8List jpeg) {
    if (!state.canAddPhoto) return false;
    _put([jpeg]);
    _emit();
    return true;
  }

  /// Puts photos in: over the retake target when there is one, else at the end.
  void _put(List<Uint8List> picked) {
    final target = _retake;
    if (target != null && _filled(target)) {
      _photos[target] = picked.first;
    } else {
      _photos.addAll(picked);
    }
    _retake = null;
  }

  /// Opens the gallery for as many photos as there is room for (one while a retake is
  /// pending) and keeps what was chosen. Returns how many were added (1 for a retake).
  Future<int> addFromGallery() async {
    if (!state.canAddPhoto) return 0;
    final retaking = _retake != null;
    final count = retaking ? 1 : _maxPhotos - _photos.length;
    if (count <= 0) return 0;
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
        _put(chosen);
        _emit();
        return retaking ? 1 : chosen.length;
      case Failure():
        _emit(pickFailed: true);
        return 0;
    }
  }

  /// Replaces the photo at [index] by one chosen from the gallery. True when it was
  /// replaced.
  Future<bool> replaceFromGallery(int index) async {
    if (state.busy || !_filled(index)) return false;
    final picked = await ref
        .read(photoServiceProvider)
        .pickFromGallery(maxSide: photoSide, quality: photoQuality, limit: 1);
    if (!ref.mounted || state.busy || !_filled(index)) return false;
    switch (picked) {
      case Ok(:final value):
        if (value.isEmpty) return false;
        _photos[index] = value.first;
        _retake = null;
        _emit();
        return true;
      case Failure():
        _emit(pickFailed: true);
        return false;
    }
  }

  bool _filled(int index) => index >= 0 && index < _photos.length;

  /// The user took a photo away; the ones after it move up.
  void removePhoto(int index) {
    if (state.busy || !_filled(index)) return;
    _photos.removeAt(index);
    final retake = _retake;
    if (retake == index) {
      _retake = null;
    } else if (retake != null && retake > index) {
      _retake = retake - 1;
    }
    _emit();
  }

  /// The next shot or gallery pick replaces the photo at [index].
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
    if (state.busy || _photos.isEmpty) return;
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
    final models = ref.read(settingsProvider).activeModels();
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
          maxPhotos: _maxPhotos,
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

  /// The photos of the receipt being read or reviewed, in the order taken (memory
  /// only).
  List<Uint8List> get photos => List.unmodifiable(_photos);

  /// Drops the photos (the user gave up, or the review is closed).
  void reset() {
    _readToken++;
    _slowTimer?.cancel();
    _photos.clear();
    _retake = null;
    state = ReceiptScanState(maxPhotos: _maxPhotos);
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
