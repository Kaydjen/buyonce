import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/capture.dart';
import '../view_models/capture/capture_context.dart';
import '../view_models/capture/result_sheet_view_model.dart';
import '../view_models/groups/groups_view_model.dart';
import 'camera_capture_screen.dart';
import 'new_product_card.dart';
import 'result_sheet.dart';

/// The one-shot camera and then the result sheet. [draft]: opened from "New
/// product", which comes back when nothing was taken.
Future<void> openCameraCapture(
  BuildContext context, {
  NewProductDraft? draft,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final group = container.read(activeGroupIdProvider);
  final capture = await Navigator.of(context, rootNavigator: true)
      .push<Capture>(
        MaterialPageRoute(builder: (_) => const CameraCaptureScreen()),
      );
  if (!context.mounted || container.read(activeGroupIdProvider) != group) {
    return;
  }
  if (capture != null) {
    await showCaptureResult(context, capture, draft: draft);
  } else if (draft != null) {
    await showNewProductCard(context, draft: draft);
  }
}

/// The result sheet of a reading; X or the backdrop discards it.
Future<void> showCaptureResult(
  BuildContext context,
  Capture capture, {
  NewProductDraft? draft,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final group = container.read(activeGroupIdProvider);
  final sheet = container.read(resultSheetProvider.notifier);
  if (!sheet.open(capture, toCatalog: draft != null)) return;
  final written = await showResultSheet(context);
  sheet.close();
  if (!written &&
      draft != null &&
      context.mounted &&
      container.read(activeGroupIdProvider) == group) {
    await showNewProductCard(context, draft: draft);
  }
}
