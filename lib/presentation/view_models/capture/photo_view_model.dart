import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/capture_repository.dart';
import '../../../domain/models/capture.dart';
import '../groups/groups_view_model.dart';
import '../session/session.dart';
import 'capture_context.dart';

class PhotoState {
  const PhotoState({this.photo, this.reading = false, this.problem, this.read});

  /// The one photo of this reading, kept in memory only; null while aiming.
  final Uint8List? photo;
  final bool reading;

  /// Why it gave nothing; the screen shows it once and the photo stays.
  final CaptureProblem? problem;

  /// What was found; the camera screen closes with it.
  final Capture? read;
}

/// The one photo the camera screen holds and its reading. A group switch or sign-out
/// drops both.
class PhotoViewModel extends Notifier<PhotoState> {
  int _token = 0;

  @override
  PhotoState build() {
    ref.watch(activeGroupIdProvider);
    ref.watch(currentUserIdProvider);
    ref.onDispose(() => _token++);
    return const PhotoState();
  }

  void warmUp() => unawaited(ref.read(captureRepositoryProvider).warmUp());

  void take(Uint8List photo) {
    if (state.reading) return;
    state = PhotoState(photo: photo);
  }

  void retake() {
    _token++;
    state = const PhotoState();
  }

  /// Back to the photo, whatever was on its way is dropped.
  void cancelReading() {
    if (!state.reading) return;
    _token++;
    state = PhotoState(photo: state.photo);
  }

  Future<void> recognize({
    required String language,
    required String fallbackCurrency,
  }) async {
    final photo = state.photo;
    if (photo == null || state.reading) return;
    final token = ++_token;
    state = PhotoState(photo: photo, reading: true);
    final aliases = await captureAliases(ref);
    if (token != _token) return;
    final result = await ref
        .read(captureRepositoryProvider)
        .readPhoto(
          photo,
          catalog: captureCatalog(ref),
          language: language,
          fallbackCurrency: fallbackCurrency,
          aliases: aliases,
        );
    if (token != _token) return;
    state = switch (result) {
      // A receipt on which no product could be named is no use here either.
      CaptureRead(:final capture) when capture.lines.isNotEmpty => PhotoState(
        photo: photo,
        read: capture,
      ),
      CaptureRead() => PhotoState(
        photo: photo,
        problem: const CaptureNothing(),
      ),
      CaptureProblem() => PhotoState(photo: photo, problem: result),
    };
  }

  void problemShown() => state = PhotoState(photo: state.photo);
}

final photoViewModelProvider =
    NotifierProvider.autoDispose<PhotoViewModel, PhotoState>(
      PhotoViewModel.new,
    );
